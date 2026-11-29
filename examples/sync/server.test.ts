import { expect, test } from "bun:test"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { Effect, Schema } from "effect"
import { serveTrip } from "./server"
import { TripSnapshot } from "./snapshot"

const decode = Schema.decodeUnknownSync(TripSnapshot)
const withServer = <A>(dbPath: string, seedPath: string | undefined, run: (url: string) => Promise<A>) =>
  Effect.runPromise(Effect.scoped(Effect.flatMap(serveTrip({ dbPath, seedPath, port: 0 }), url => Effect.promise(() => run(url)))))

async function* snapshots(url: string): AsyncGenerator<typeof TripSnapshot.Type, void, void> {
  const controller = new AbortController()
  try {
    const res = await fetch(`${url}/trip/stream`, { signal: AbortSignal.any([controller.signal, AbortSignal.timeout(3000)]) })
    expect(res.status).toBe(200)
    expect(res.headers.get("content-type")).toContain("application/x-ndjson")
    const reader = res.body!.getReader()
    const text = new TextDecoder()
    let pending = ""
    while (true) {
      const chunk = await reader.read()
      if (chunk.done) throw new Error("Stream ended before the client disconnected")
      pending += text.decode(chunk.value, { stream: true })
      let newline: number
      while ((newline = pending.indexOf("\n")) !== -1) {
        const line = pending.slice(0, newline)
        pending = pending.slice(newline + 1)
        yield decode(JSON.parse(line))
      }
    }
  } finally {
    controller.abort()
  }
}

function send(url: string, method: string, path: string, body: unknown) {
  return fetch(`${url}${path}`, { method, headers: { "content-type": "application/json" }, body: JSON.stringify(body) })
}

test("two clients observe committed revisions, reconnect to the latest, and retain their changes across restart", async () => {
  const dir = mkdtempSync(join(tmpdir(), "trip-sync-"))
  const db = join(dir, "trip.sqlite")
  const seed = join(dir, "trip.json")
  const initial = { title: "Shared itinerary", tasks: [{ id: "hut", title: "Reserve a bunk", done: false }] }
  writeFileSync(seed, JSON.stringify(initial))
  try {
    const latest = await withServer(db, seed, async url => {
      const mac = snapshots(url), phone = snapshots(url)
      try {
        for (const result of await Promise.all([mac.next(), phone.next()])) {
          expect(result.value).toEqual({ ...initial, revision: 0 })
        }
        const newTask = { id: "pack", title: "Pack the map" }
        const writes = await Promise.all([
          send(url, "PUT", "/trip/tasks/hut", { done: true }),
          send(url, "POST", "/trip/tasks", newTask)
        ])
        const committed = await Promise.all(writes.map(async res => {
          expect(res.ok).toBe(true)
          return decode(await res.json())
        }))
        committed.sort((a, b) => a.revision - b.revision)
        expect(committed.map(trip => trip.revision)).toEqual([1, 2])
        for (const snapshot of committed) {
          const [a, b] = await Promise.all([mac.next(), phone.next()])
          expect(a.value).toEqual(snapshot)
          expect(b.value).toEqual(snapshot)
        }
        expect(committed[1].tasks).toEqual([{ ...initial.tasks[0], done: true }, { ...newTask, done: false }])
        await phone.return()
        const retries = await Promise.all([
          send(url, "POST", "/trip/tasks", newTask), send(url, "PUT", "/trip/tasks/hut", { done: true })
        ])
        for (const res of retries) {
          expect(res.status).toBe(200)
          expect(await res.json()).toEqual(committed[1])
        }
        expect((await send(url, "POST", "/trip/tasks", { ...newTask, title: "Other" })).status).toBe(409)
        expect((await send(url, "PUT", "/trip/tasks/missing", { done: true })).status).toBe(404)
        expect((await send(url, "PUT", "/trip/tasks/hut", { done: "true" })).status).toBe(400)
        const final = decode(await (await send(url, "PUT", "/trip/tasks/pack", { done: true })).json())
        expect(final.revision).toBe(3)
        expect((await mac.next()).value).toEqual(final)
        const reconnected = snapshots(url)
        try {
          expect((await reconnected.next()).value).toEqual(final)
        } finally {
          await reconnected.return()
        }
        return final
      } finally {
        await Promise.all([mac.return(), phone.return()])
      }
    })
    rmSync(seed)
    await withServer(db, seed, async url => {
      expect(await (await fetch(`${url}/trip`)).json()).toEqual(latest)
    })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test("cold start rejects duplicate seed IDs and simultaneous add retries commit just once", async () => {
  const dir = mkdtempSync(join(tmpdir(), "trip-seed-"))
  const db = join(dir, "trip.sqlite"), seed = join(dir, "seed.json")
  try {
    const task = { id: "hut", title: "Reserve", done: true }
    writeFileSync(seed, JSON.stringify({ title: "Trip", tasks: [task, task] }))
    await expect(withServer(db, seed, async () => {})).rejects.toThrow("Duplicate task ID")
    writeFileSync(seed, JSON.stringify({ title: "Trip", revision: 17, tasks: [task] }))
    await withServer(db, seed, async url => {
      const add = () => send(url, "POST", "/trip/tasks", { id: "map", title: "Map" })
      const results = await Promise.all([add(), add()])
      expect(results.map(r => r.status).sort()).toEqual([200, 201])
      for (const r of results) {
        expect(await r.json()).toEqual({ title: "Trip", revision: 18, tasks: [task, { id: "map", title: "Map", done: false }] })
      }
    })
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
