import { Cause, Effect, Queue, Stream } from "effect"

type Event = (event: "line" | "end" | "error", text: string) => void
type HTTPBridge = {
  __suHTTPStart(method: string, path: string, body: string, stream: boolean, receive: Event): number
  __suHTTPStop(id: number): void
  __suHTTPCommit?(json: string): string | null
}
const host = globalThis as typeof globalThis & Partial<HTTPBridge>

/** Relative paths only, resolved by the native host. No fetch, headers, redirects or ambient credentials. */
export const surfaceHTTP = {
  request(method: "GET" | "POST" | "PUT", path: string, body?: unknown): Effect.Effect<string, Error> {
    return Effect.callback(resume => {
      if (!host.__suHTTPStart) return resume(Effect.fail(new Error("HTTP transport is not enabled")))
      const id = host.__suHTTPStart(method, path, JSON.stringify(body) ?? "", false, (event, text) => {
        resume(event === "end" ? Effect.succeed(text) : Effect.fail(new Error(text)))
      })
      return Effect.sync(() => host.__suHTTPStop?.(id))
    })
  },
  lines(path: string): Stream.Stream<string, Error> {
    return Stream.callback(queue => Effect.acquireRelease(Effect.sync(() => {
      if (!host.__suHTTPStart) {
        Queue.failCauseUnsafe(queue, Cause.fail(new Error("HTTP transport is not enabled")))
        return 0
      }
      return host.__suHTTPStart("GET", path, "", true, (event, text) => {
        if (event === "line") Queue.offerUnsafe(queue, text)
        else if (event === "error") Queue.failCauseUnsafe(queue, Cause.fail(new Error(text)))
        else Queue.endUnsafe(queue)
      })
    }), id => Effect.sync(() => host.__suHTTPStop?.(id))))
  },
  /** Optional host projection. The trusted app decides which validated records are committed. */
  commit(json: string): Effect.Effect<void, Error> {
    return Effect.suspend(() => {
      const error = host.__suHTTPCommit?.(json)
      return error == null ? Effect.void : Effect.fail(new Error(error))
    })
  }
}
