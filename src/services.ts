import * as Query from "@effect/ui/Query"
import * as Router from "@effect/ui/Router"
import { Cause, Context, Effect, Layer, Queue, Result, Stream } from "effect"
import * as Base64 from "effect/encoding/Base64"
import * as KeyValueStore from "effect/persistence/KeyValueStore"
import { makeHttpClientLayer } from "./http-client.js"

export * from "./mac-services.js"

interface ServiceBridge {
  __akServiceCall(name: string, method: string, input: string): string
  __akServiceListen(name: string, method: string, input: string, callback: (kind: "value" | "end" | "failure", data: string) => void): number
  __akServiceStop(id: number): void
}
const bridge = () => {
  const native = globalThis as typeof globalThis & Partial<ServiceBridge>
  if (!native.__akServiceCall) throw new Error("This surface has no native services installed")
  return native as ServiceBridge
}
const call = <A>(name: string, method: string, input: unknown): A =>
  JSON.parse(bridge().__akServiceCall(name, method, JSON.stringify(input)))
const listen = (name: string, method: string, input: unknown, callback: Parameters<ServiceBridge["__akServiceListen"]>[3]) => {
  const native = bridge()
  const id = native.__akServiceListen(name, method, JSON.stringify(input), callback)
  return () => native.__akServiceStop(id)
}

export class NativeServiceError extends Error {
  readonly _tag = "NativeServiceError"
  constructor(readonly service: string, readonly method: string, cause: unknown) {
    super(`${service}.${method}: ${String(cause)}`, { cause })
  }
}

/** Native replies are untrusted data; use a Schema before consuming an app-defined payload. */
export const nativeCall = (name: string, method: string, input: unknown = null) => Effect.try({
  try: () => call<unknown>(name, method, input), catch: cause => new NativeServiceError(name, method, cause)
})

/** A cold stream. Interruption detaches the JS callback and cancels the Swift operation. */
export const nativeStream = (name: string, method: string, input: unknown = null) =>
  Stream.callback<unknown, NativeServiceError>(queue => Effect.acquireRelease(Effect.try({
    try: () => listen(name, method, input, (kind, data) => {
      const fail = (cause: unknown) => Queue.failCauseUnsafe(queue, Cause.fail(new NativeServiceError(name, method, cause)))
      if (kind === "end") Queue.endUnsafe(queue)
      else if (kind === "failure") fail(data)
      else if (!Queue.offerUnsafe(queue, JSON.parse(data))) fail("consumer exceeded native stream buffer")
    }), catch: cause => new NativeServiceError(name, method, cause)
  }), stop => Effect.sync(stop)), { bufferSize: 64 })

export const keyValueStoreLayer = Layer.sync(KeyValueStore.KeyValueStore)(() => {
  const kv = <A>(method: string, input: unknown = null) => Effect.try({
    try: () => call<A>("kvs", method, input),
    catch: cause => new KeyValueStore.KeyValueStoreError({ message: String(cause), method, cause })
  })
  const keys = kv<ReadonlyArray<string>>("keys")
  return KeyValueStore.makeStringOnly({
    get: key => Effect.map(kv<string | null>("get", { key }), value => value ?? undefined),
    set: (key, value) => Effect.asVoid(kv("set", { key, value })), remove: key => Effect.asVoid(kv("remove", { key })),
    clear: Effect.asVoid(kv("clear")), keys, size: Effect.map(keys, keys => keys.length)
  })
})

const signal = (name: "visibility" | "connectivity") => Effect.gen(function*() {
  let value = false
  const listeners = new Set<(value: boolean) => void>()
  yield* Effect.acquireRelease(Effect.try({
    try: () => listen(name, "changes", null, (kind, data) => {
      if (kind !== "value") return
      const next = JSON.parse(data) === true
      if (value === next) return
      value = next
      for (const listener of listeners) listener(value)
    }),
    catch: cause => new NativeServiceError(name, "changes", cause)
  }), stop => Effect.sync(stop))
  return {
    get: () => value,
    subscribe: listener => { listeners.add(listener); return () => listeners.delete(listener) }
  } satisfies Query.Signal
})
export const visibilityLayer = Layer.effect(Query.Visibility)(signal("visibility"))
export const connectivityLayer = Layer.effect(Query.Connectivity)(signal("connectivity"))

export interface HTTPRequest {
  readonly url: string
  readonly method?: "GET" | "HEAD" | "POST" | "PUT" | "PATCH" | "DELETE" | "OPTIONS"
  readonly headers?: Readonly<Record<string, string>>
  readonly body?: Uint8Array | string
}
export type HTTPEvent =
  | { readonly kind: "response"; readonly status: number; readonly headers: Readonly<Record<string, string>> }
  | { readonly kind: "data"; readonly bytes: Uint8Array }
export class HTTPTransport extends Context.Service<HTTPTransport, {
  readonly request: (request: HTTPRequest) => Stream.Stream<HTTPEvent, NativeServiceError>
}>()("effect-appkit/HTTPTransport") {}

const requestHTTP = ({ body, ...request }: HTTPRequest) => nativeStream("http", "request", {
  ...request, ...(body === undefined ? {} : { body: Base64.encode(body) })
}).pipe(Stream.mapEffect(value => Effect.try({
  try: (): HTTPEvent => {
    if (typeof value === "object" && value !== null && "kind" in value) {
      if (value.kind === "data" && "base64" in value && typeof value.base64 === "string") {
        return { kind: "data", bytes: Result.getOrThrow(Base64.decode(value.base64)) }
      }
      if (value.kind === "response" && "status" in value && typeof value.status === "number" && Number.isInteger(value.status) &&
        "headers" in value && typeof value.headers === "object" && value.headers !== null && !Array.isArray(value.headers) &&
        Object.values(value.headers).every(header => typeof header === "string")) {
        return { kind: "response", status: value.status, headers: value.headers as Record<string, string> }
      }
    }
    throw new Error("Malformed native HTTP event")
  },
  catch: cause => new NativeServiceError("http", "request", cause)
})))

/** Headers arrive first, then zero or more binary chunks. A 4xx/5xx is still an HTTP response. */
export const httpLayer = Layer.succeed(HTTPTransport)({ request: requestHTTP })

/** Standard Effect HttpClient over the same per-surface URLSession origin grant. */
export const httpClientLayer = makeHttpClientLayer(requestHTTP)

interface Entry { readonly url: string; readonly state: unknown }
type Navigation = { kind: "open"; url: string } | { kind: "pop"; entry: Entry }

/** The native window owns entries (including Router's opaque snapshots), not a parallel JS history. */
export const routerLayer = (routes: Router.Options["routes"]) => Layer.unwrap(Effect.sync(() => {
  let router: Router.Router | undefined
  const history: Router.History = {
    current: () => call<Entry>("history", "current", null),
    push: (url, state) => call("history", "push", { url, state }),
    replace: (url, state) => call("history", "replace", { url, state }),
    go: delta => call("history", "go", delta),
    load: href => call("history", "load", href),
    listen: popped => listen("history", "changes", null, (kind, data) => {
      if (kind !== "value") return
      const event: Navigation = JSON.parse(data)
      if (event.kind === "pop") popped(event.entry.url, event.entry.state)
      else if (router) Effect.runSync(router.navigate(event.url))
    })
  }
  return Router.make({ routes, history }).pipe(Layer.tap(context => Effect.sync(() => { router = Context.get(context, Router.Router) })))
}))
