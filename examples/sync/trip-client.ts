import * as Subscription from "@effect/ui/Subscription"
import { Effect, Queue, Schema, Semaphore, Stream } from "effect"
import { surfaceHTTP } from "effect-swiftui/http"
import { TripSnapshot } from "./snapshot"

export const TripState = Schema.Struct({
  snapshot: Schema.NullOr(TripSnapshot), connected: Schema.Boolean, error: Schema.NullOr(Schema.String)
})
export type TripState = typeof TripState.Type
export const initialTripState: TripState = { snapshot: null, connected: false, error: null }
const decode = Schema.decodeUnknownSync(TripSnapshot)
const notSent = "This change wasn’t sent. Try again when the notebook reconnects."

/** One client per app root. The keyed subscription owns its stream and reconnect delay;
 * return setDone/addTask from Commands. Writes never optimistically modify the snapshot. */
export function makeTripClient(http: typeof surfaceHTTP = surfaceHTTP) {
  let snapshot: TripState["snapshot"] = null
  let connected = false
  let connectionError = "", editError = "", projectionError = ""
  let emit: ((state: TripState) => void) | undefined
  let generation = 0
  const writes = Semaphore.makeUnsafe(1)
  const publish = () => emit?.({ snapshot, connected, error: [connectionError, editError, projectionError].filter(Boolean).join("\n") || null })
  const receive = Effect.fnUntraced(function*(json: string, stream: boolean) {
    const next = yield* Effect.try(() => decode(JSON.parse(json)))
    const newer = !snapshot || next.revision > snapshot.revision
    const project = newer || (!!projectionError && next.revision === snapshot?.revision)
    if (!project && !(stream && !connected)) return
    if (newer) snapshot = next
    if (stream) { connected = true; connectionError = "" }
    if (project) projectionError = yield* http.commit(json).pipe(Effect.match({
      onSuccess: () => "", onFailure: error => `Couldn’t update the widget: ${error.message}`
    }))
    publish()
  })
  const states = Stream.callback<TripState>(Effect.fnUntraced(function*(queue) {
    emit = value => { Queue.offerUnsafe(queue, value) }
    publish()
    yield* Effect.addFinalizer(() => Effect.sync(() => {
      generation++; emit = undefined; snapshot = null; connected = false
      connectionError = editError = projectionError = ""
    }))
    const listen = Stream.runForEach(http.lines("trip/stream"), line => receive(line, true)).pipe(
      Effect.andThen(Effect.fail(new Error("Stream ended"))),
      Effect.catch(error => Effect.sync(() => {
        generation++; connected = false
        connectionError = `Notebook disconnected. Reconnecting… ${error.message}`
        publish()
      })),
      Effect.andThen(Effect.sleep("1 second")), Effect.forever
    )
    yield* Effect.forkScoped(listen)
  }))
  const send = (method: "PUT" | "POST", path: string, body: unknown) => Effect.suspend(() => {
    const current = generation, owner = emit
    const reject = () => { editError = notSent; publish() }
    if (!connected) return Effect.sync(reject)
    return writes.withPermit(Effect.suspend(() => {
      if (owner !== emit) return Effect.void
      if (!connected || current !== generation) return Effect.sync(reject)
      if (editError) { editError = ""; publish() }
      return http.request(method, path, body).pipe(
        // A sent write can be acknowledged after its stream disconnected; the revision still counts.
        Effect.flatMap(json => owner === emit ? receive(json, false) : Effect.void),
        Effect.catch(error => Effect.sync(() => {
          if (owner === emit) { editError = `Couldn’t confirm the change: ${error.message}`; publish() }
        }))
      )
    }))
  })
  return {
    subscription: <M>(message: (state: TripState) => M) => Subscription.make("trip", Stream.map(states, message)),
    setDone: (id: string, done: boolean) => send("PUT", `trip/tasks/${id}`, { done }),
    addTask: (title: string) => Effect.suspend(() => send("POST", "trip/tasks", {
      id: globalThis.crypto?.randomUUID?.() ?? `task-${Date.now().toString(36)}-${Math.random().toString(36).slice(2)}`, title
    }))
  }
}
