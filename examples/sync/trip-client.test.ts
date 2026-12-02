import { expect, test } from "bun:test"
import { Effect, Fiber, Stream } from "effect"
import { initialTripState, makeTripClient } from "./trip-client"

async function until(predicate: () => boolean) {
  const deadline = Date.now() + 2500
  while (!predicate() && Date.now() < deadline) await Bun.sleep(5)
  expect(predicate()).toBe(true)
}

test("the subscription owns the connection; writes serialize and only newer validated commits are projected", async () => {
  type Call = { method: string; path: string; body: string; stream: boolean; reply: (event: string, value: string) => void }
  const calls: Call[] = [], stops: number[] = [], revisions: number[] = []
  const snapshot = (revision: number) => JSON.stringify({ revision, title: "Hut", tasks: [] })
  let projectionFailure: string | null = null
  Object.assign(globalThis, {
    __suHTTPStart(method: string, path: string, body: string, stream: boolean, reply: Call["reply"]) {
      return calls.push({ method, path, body, stream, reply })
    },
    __suHTTPStop(id: number) { stops.push(id) },
    __suHTTPCommit(json: string) {
      if (!projectionFailure) revisions.push(JSON.parse(json).revision)
      return projectionFailure
    }
  })
  const trip = makeTripClient()
  let latest = initialTripState
  const listener = Effect.runFork(Stream.runForEach(trip.subscription(state => state).stream, state =>
    Effect.sync(() => { latest = state })))
  try {
    await until(() => calls.length === 1)
    expect(calls[0]).toMatchObject({ method: "GET", path: "trip/stream", stream: true })
    await Effect.runPromise(trip.addTask("Offline"))
    await until(() => !!latest.error?.includes("wasn’t sent"))
    expect(calls).toHaveLength(1)

    calls[0].reply("line", snapshot(4))
    await until(() => latest.connected)
    const first = Effect.runPromise(trip.setDone("hut", true))
    const second = Effect.runPromise(trip.addTask("Pack"))
    await until(() => calls.length === 2)
    expect(calls[1]).toMatchObject({ method: "PUT", path: "trip/tasks/hut", body: '{"done":true}' })
    calls[0].reply("line", snapshot(6))
    await until(() => latest.snapshot?.revision === 6)
    calls[1].reply("end", snapshot(5))
    await first
    await until(() => calls.length === 3)
    expect(calls[2]).toMatchObject({ method: "POST", path: "trip/tasks" })
    expect(JSON.parse(calls[2].body)).toMatchObject({ id: expect.any(String), title: "Pack" })
    calls[2].reply("end", snapshot(7))
    await second
    calls[0].reply("line", snapshot(7))
    expect(revisions).toEqual([4, 6, 7])

    const pending = Effect.runPromise(trip.setDone("hut", false))
    const queued = Effect.runPromise(trip.addTask("Don't replay"))
    await until(() => calls.length === 4)
    calls[0].reply("line", '{"revision":999}')
    await until(() => !latest.connected)
    expect(latest.snapshot?.revision).toBe(7)
    await until(() => calls.length === 5)
    expect(calls[4].stream).toBe(true)
    calls[4].reply("line", snapshot(8))
    await until(() => latest.connected)
    calls[3].reply("end", snapshot(7))
    await Promise.all([pending, queued])
    await until(() => !!latest.error?.includes("wasn’t sent"))
    expect(calls).toHaveLength(5)
    expect(revisions).toEqual([4, 6, 7, 8])

    const last = Effect.runPromise(trip.setDone("hut", true))
    await until(() => calls.length === 6)
    projectionFailure = "Shared folder unavailable"
    calls[4].reply("line", snapshot(9))
    await until(() => latest.snapshot?.revision === 9)
    expect(latest.connected).toBe(true)
    expect(latest.error).toContain(projectionFailure)
    calls[4].reply("end", "")
    await until(() => !latest.connected)
    await Effect.runPromise(trip.addTask("Still offline"))
    await until(() => !!latest.error?.includes("wasn’t sent"))
    projectionFailure = null
    calls[5].reply("end", snapshot(9)) // The already-sent write confirms the same revision.
    await last
    await until(() => !latest.error?.includes("Shared folder"))
    expect(latest.error).toContain("wasn’t sent")
    expect(latest.error).toContain("Notebook disconnected")
    expect(latest.connected).toBe(false)
  } finally {
    await Effect.runPromise(Fiber.interrupt(listener))
    for (const name of ["__suHTTPStart", "__suHTTPStop", "__suHTTPCommit"]) Reflect.deleteProperty(globalThis, name)
  }
  expect(stops).toContain(1)
  expect(stops).toContain(5)
  calls[4].reply("line", snapshot(99))
  expect(revisions).toEqual([4, 6, 7, 8, 9])
})
