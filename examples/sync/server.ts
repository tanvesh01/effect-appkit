import { Database } from "bun:sqlite"
import { mkdirSync, readFileSync } from "node:fs"
import { dirname, resolve } from "node:path"
import { Effect, Option, Schema, Stream, SubscriptionRef } from "effect"
import { HttpRouter, HttpServerRequest, HttpServerResponse as Response } from "effect/http"
import { itinerary } from "../pocket/itinerary"
import { TripSnapshot, TripTask } from "./snapshot"

type Snapshot = typeof TripSnapshot.Type
const Seed = Schema.Struct({ ...TripSnapshot.fields, revision: Schema.optionalKey(TripSnapshot.fields.revision) })
const TaskID = Schema.Struct({ id: TripTask.fields.id })
const Add = Schema.Struct({ id: TripTask.fields.id, title: TripTask.fields.title })
const SetDone = Schema.Struct({ done: Schema.Boolean })
const noStore = { "cache-control": "no-store" }
type Stored = { readonly trip: Snapshot; readonly json: string }
const encode = (trip: Snapshot): Stored => ({ trip, json: JSON.stringify(trip) })

function initialize(db: Database, seedPath: string | undefined): Stored {
  // One serving process owns the database and its live subscription stream.
  db.run("PRAGMA locking_mode = EXCLUSIVE")
  return db.transaction(() => {
    db.run("CREATE TABLE IF NOT EXISTS trip (id INTEGER PRIMARY KEY CHECK(id = 1), snapshot TEXT NOT NULL)")
    const row = db.query<{ snapshot: string }, []>("SELECT snapshot FROM trip WHERE id = 1").get()
    if (row) return encode(Schema.decodeUnknownSync(TripSnapshot)(JSON.parse(row.snapshot)))
    const seed = seedPath === undefined
      ? { title: itinerary.title, tasks: itinerary.tasks, revision: 0 }
      : Schema.decodeUnknownSync(Seed)(JSON.parse(readFileSync(seedPath, "utf8")))
    if (new Set(seed.tasks.map(task => task.id)).size !== seed.tasks.length) throw new Error("Duplicate task ID in trip seed")
    const initial = encode({ title: seed.title, tasks: seed.tasks, revision: seed.revision ?? 0 })
    db.run("INSERT INTO trip (id, snapshot) VALUES (1, ?)", [initial.json])
    return initial
  }).exclusive()
}

const snapshotResponse = (value: Stored, status = 200) =>
  Response.text(value.json, { status, contentType: "application/json", headers: noStore })

function tripRoutes(db: Database, state: SubscriptionRef.SubscriptionRef<Stored>) {
  const save = db.query("UPDATE trip SET snapshot = ? WHERE id = 1")
  const change = (command: typeof Add.Type | { id: string; done: boolean }) =>
    SubscriptionRef.modifySome(state, (current): [Response.HttpServerResponse, Option.Option<Stored>] => {
      const { trip } = current
      const old = trip.tasks.find(task => task.id === command.id)
      let tasks: Snapshot["tasks"]
      if ("done" in command) {
        if (!old) return [Response.text("Unknown task", { status: 404 }), Option.none()]
        if (old.done === command.done) return [snapshotResponse(current), Option.none()]
        tasks = trip.tasks.map(task => task === old ? { ...task, done: command.done } : task)
      } else {
        if (old) return [old.title === command.title ? snapshotResponse(current) : Response.text("Task ID already in use", { status: 409 }), Option.none()]
        tasks = [...trip.tasks, { ...command, done: false }]
      }
      if (trip.revision === Number.MAX_SAFE_INTEGER) throw new Error("Trip revision exhausted")
      const next = encode({ ...trip, revision: trip.revision + 1, tasks })
      // SQLite commits before modifySome publishes, in the same synchronous critical section.
      save.run(next.json)
      return [snapshotResponse(next, "done" in command ? 200 : 201), Option.some(next)]
    })

  const encoder = new TextEncoder()
  const stream = SubscriptionRef.changes(state).pipe(Stream.map(value => encoder.encode(value.json + "\n")))
  const routes = [
    HttpRouter.route("GET", "/trip", Effect.map(SubscriptionRef.get(state), value => snapshotResponse(value))),
    HttpRouter.route("GET", "/trip/stream", Response.stream(stream, { contentType: "application/x-ndjson", headers: noStore })),
    HttpRouter.route("PUT", "/trip/tasks/:id", Effect.gen(function*() {
      const { id } = yield* HttpRouter.schemaPathParams(TaskID)
      const { done } = yield* HttpServerRequest.schemaBodyJson(SetDone, { onExcessProperty: "error" })
      return yield* change({ id, done })
    })),
    HttpRouter.route("POST", "/trip/tasks", Effect.flatMap(HttpServerRequest.schemaBodyJson(Add, { onExcessProperty: "error" }), change))
  ] as const
  return HttpRouter.addAll(routes)
}

export function serveTrip(options: { dbPath: string; port: number; seedPath?: string | undefined }) {
  return Effect.gen(function*() {
    const db = yield* Effect.acquireRelease(Effect.sync(() => {
      mkdirSync(dirname(options.dbPath), { recursive: true })
      return new Database(options.dbPath, { create: true, strict: true })
    }), db => Effect.sync(() => db.close()))
    const state = yield* SubscriptionRef.make(initialize(db, options.seedPath))
    const web = yield* Effect.acquireRelease(Effect.sync(() => HttpRouter.toWebHandler(tripRoutes(db, state), { disableLogger: true })),
      web => Effect.promise(web.dispose))
    const server = yield* Effect.acquireRelease(Effect.sync(() => Bun.serve({
      hostname: "127.0.0.1", port: options.port, idleTimeout: 0, maxRequestBodySize: 64 * 1024,
      fetch(request) {
        const host = new URL(request.url).hostname
        if (host !== "127.0.0.1" && host !== "localhost") return new globalThis.Response(null, { status: 403 })
        if ((request.method === "PUT" || request.method === "POST") && !/^application\/json\s*(?:;|$)/i.test(request.headers.get("content-type") ?? "")) {
          return new globalThis.Response("Expected application/json", { status: 415 })
        }
        return web.handler(request)
      }
    })), server => Effect.promise(() => server.stop(true)))
    return `http://127.0.0.1:${server.port}`
  })
}

if (import.meta.main) {
  const port = Number(process.env.TRIP_PORT ?? "47831")
  if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error("TRIP_PORT must be an integer between 0 and 65535")
  await Effect.runPromise(Effect.scoped(Effect.gen(function*() {
    const url = yield* serveTrip({
      dbPath: process.env.TRIP_DB ?? resolve(import.meta.dir, "../../.build/trip-sync/trip.sqlite"),
      seedPath: process.env.TRIP_SEED,
      port
    })
    console.log(url)
    yield* Effect.callback<void>(resume => {
      const stop = () => resume(Effect.void)
      process.once("SIGINT", stop)
      process.once("SIGTERM", stop)
      return Effect.sync(() => { process.off("SIGINT", stop); process.off("SIGTERM", stop) })
    })
  })))
}
