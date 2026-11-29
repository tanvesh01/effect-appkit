import "effect-appkit/runtime"
import { Cause, Deferred, Effect, Fiber, Schema, Stream } from "effect"
import { HttpBody, HttpClient, HttpClientRequest, HttpClientResponse } from "effect/http"
import { httpClientLayer, nativeCall } from "effect-appkit/services"

const Note = Schema.Struct({ title: Schema.String })
const readNote = HttpClientResponse.schemaBodyJson(Note)
const report = (message: string) => nativeCall("fixture", "report", message)
const run = Effect.gen(function*() {
  const http = yield* HttpClient.HttpClient
  const { base, other } = yield* nativeCall("fixture", "config").pipe(Effect.flatMap(Schema.decodeUnknownEffect(Schema.Struct({ base: Schema.String, other: Schema.String }))))
  yield* report(`globals:${typeof fetch}:${typeof document}:${typeof Response}`)
  const get = yield* http.get(`${base}/note?rev=1#ignored`, { urlParams: [["tag", "a & b"], ["tag", "é"]], acceptJson: true })
  yield* report(`get:${(yield* readNote(get)).title}:${get.headers["x-version"]}`)
  const request = yield* HttpClientRequest.bodyJson(HttpClientRequest.put(`${base}/note`, { headers: { Authorization: "Bearer test-only" } }), { title: "Café 📝" })
  const saved = yield* http.execute(request)
  yield* report(`put:${saved.status}:${(yield* readNote(saved)).title}`)
  const conflict = yield* http.get(`${base}/conflict`)
  yield* report(`conflict:${conflict.status}:${yield* conflict.text}:${(yield* Effect.flip(HttpClientResponse.filterStatusOk(conflict))).reason._tag}`)
  const broken = yield* http.get(`${base}/invalid-json`)
  yield* report(`bad-json:${(yield* Effect.flip(broken.json)).reason._tag}`)
  const binary = yield* http.get(`${base}/binary`)
  yield* report(`bytes:${[...new Uint8Array(yield* binary.arrayBuffer)]}`)
  const form = yield* http.get(`${base}/form`)
  yield* report(`form:${JSON.stringify((yield* form.urlParamsBody).params)}`)
  const badForm = yield* http.get(`${base}/invalid-form`)
  yield* report(`bad-form:${(yield* Effect.flip(badForm.urlParamsBody)).reason._tag}`)
  const redirect = yield* http.get(`${base}/redirect`)
  yield* report(`redirect:${redirect.status}:${redirect.headers.location === other + "/forbidden"}`)
  yield* report(`denied:${(yield* Effect.flip(http.get(`${other}/forbidden`))).reason._tag}`)
  yield* report(`reserved:${(yield* Effect.flip(http.get(`${base}/forbidden`, { headers: { Host: "bad.invalid" } }))).reason._tag}`)
  yield* report(`relative:${(yield* Effect.flip(http.get("/note"))).reason._tag}`)
  yield* report(`unsupported:${(yield* Effect.flip(http.put(`${base}/forbidden`, { body: HttpBody.raw({ nope: true }) }))).reason._tag}`)

  const seen = Deferred.makeUnsafe<number>()
  const reader = yield* http.get(`${base}/stream`).pipe(Effect.flatMap(response => Stream.runForEach(response.stream, chunk => Deferred.succeed(seen, chunk.length))), Effect.forkChild)
  yield* report(`stream:${(yield* Deferred.await(seen)) > 0}`)
  yield* Fiber.interrupt(reader)
  // The response head, not the end of its held-open body, must complete this scoped request.
  yield* Effect.scoped(HttpClient.withScope(http).get(`${base}/abandon`))
  yield* report("done")
})
Effect.runFork(run.pipe(Effect.provide(httpClientLayer), Effect.catchCause(cause => report(`failed:${Cause.pretty(cause)}`))))
