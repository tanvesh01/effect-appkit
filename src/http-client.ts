import { Bytes, Cause, Deferred, Effect, Exit, Fiber, Inspectable, Layer, Option, Pipeable, Queue, Redacted, Scope, Stream } from "effect"
import { Cookies, Headers, HttpClient, HttpClientError, type HttpClientRequest, HttpClientResponse, HttpIncomingMessage, HttpMethod, UrlParams } from "effect/http"
import type { HTTPEvent, HTTPRequest, NativeServiceError } from "./services.js"

type Request = HttpClientRequest.HttpClientRequest
type Head = Extract<HTTPEvent, { kind: "response" }>
type Send = (request: HTTPRequest) => Stream.Stream<HTTPEvent, NativeServiceError>
const failure = (reason: HttpClientError.HttpClientErrorReason) => new HttpClientError.HttpClientError({ reason })

// JavaScriptCore has no location, URL or URLSearchParams. Foundation parses and authorizes the
// absolute URL; only structured Effect query fields need encoding here. Fragments never travel.
const formEncode = (s: string) => encodeURIComponent(s).replace(/[!'()~]/g, c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`).replace(/%20/g, "+")
const requestUrl = (request: Request) => Effect.try({
  try: () => {
    const url = request.url.split("#", 1)[0]
    if (!/^https?:\/\/[^/?#\s]+/i.test(url)) throw new Error("An absolute http(s) URL is required")
    const params = request.urlParams.params
    if (!params.length) return url
    return url + (url.includes("?") ? (url.endsWith("?") || url.endsWith("&") ? "" : "&") : "?") +
      params.map(([k, v]) => `${formEncode(k)}=${formEncode(typeof v === "string" ? v : Redacted.value(v))}`).join("&")
  },
  catch: cause => failure(new HttpClientError.InvalidUrlError({ request, cause }))
})

class NativeResponse extends Inspectable.Class implements HttpClientResponse.HttpClientResponse {
  readonly [HttpClientResponse.TypeId]: typeof HttpClientResponse.TypeId = HttpClientResponse.TypeId
  readonly [HttpIncomingMessage.TypeId]: typeof HttpIncomingMessage.TypeId = HttpIncomingMessage.TypeId
  readonly remoteAddress = Option.none()
  readonly headers: Headers.Headers
  readonly stream: Stream.Stream<Uint8Array, HttpClientError.HttpClientError>
  private buffered?: Effect.Effect<ArrayBuffer, HttpClientError.HttpClientError>

  constructor(readonly request: Request, readonly url: string, readonly status: number, headers: Head["headers"],
    body: Stream.Stream<Uint8Array, Error>, stop: Effect.Effect<void>) {
    super()
    this.headers = Headers.fromInput(headers)
    let claimed = false
    this.stream = Stream.suspend(() => {
      if (claimed) return Stream.fail(this.decodeError("Response body has already been read"))
      claimed = true
      return body.pipe(Stream.mapError(cause => this.decodeError(cause)), Stream.ensuring(stop))
    })
  }
  private decodeError(cause: unknown): HttpClientError.HttpClientError { return failure(new HttpClientError.DecodeError({ request: this.request, response: this, cause })) }
  get cookies() { return Cookies.fromSetCookie(this.headers["set-cookie"] ?? []) }
  get arrayBuffer() {
    return this.buffered ??= Stream.runCollect(this.stream).pipe(Effect.map(chunks => Bytes.concat(chunks).buffer), Effect.cached, Effect.runSync)
  }
  get text() { return Effect.map(this.arrayBuffer, bytes => new TextDecoder().decode(bytes)) }
  get json() { return Effect.flatMap(this.text, text => Effect.try({ try: () => text === "" ? null : JSON.parse(text), catch: cause => this.decodeError(cause) })) }
  get urlParamsBody() {
    return Effect.flatMap(this.arrayBuffer, bytes => Effect.try({
      try: () => {
        const fields: Array<[string, string]> = []
        const text = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes)
        for (const field of text.replace(/\+/g, " ").split("&")) {
          if (!field) continue
          const i = field.indexOf("=")
          fields.push([decodeURIComponent(i < 0 ? field : field.slice(0, i)), i < 0 ? "" : decodeURIComponent(field.slice(i + 1))])
        }
        return UrlParams.make(fields)
      },
      catch: cause => this.decodeError(cause)
    }))
  }
  get formData() { return Effect.fail(this.decodeError("FormData is not available in JavaScriptCore")) }
  get upgrade(): Effect.Effect<never, HttpClientError.HttpClientError> { return Effect.fail(failure(new HttpClientError.StatusCodeError({ request: this.request, response: this, description: "URLSession cannot hand over the connection" }))) }
  toJSON() { return HttpIncomingMessage.inspect(this, { _id: "HttpClientResponse", request: this.request.toJSON(), status: this.status }) }
  pipe() { return Pipeable.pipeArguments(this, arguments) }
}

// HttpClient.make allocates a Web AbortController and constructs a Web URL before calling its
// runner. makeWith provides the same standard request API without installing pretend Web globals.
export const makeHttpClientLayer = (send: Send) => Layer.effect(HttpClient.HttpClient)(Effect.gen(function*() {
  const layerScope = yield* Effect.scope
  const execute = (request: Request) => Effect.gen(function*() {
    const url = yield* requestUrl(request)
    const { method, body } = request
    if (!HttpMethod.isHttpMethod(method) || method === "TRACE" || method === "QUERY" || request.headers.upgrade !== undefined) {
      return yield* Effect.fail(failure(new HttpClientError.TransportError({ request, description: "Unsupported native HTTP method or upgrade" })))
    }
    if (body._tag !== "Empty" && (body._tag !== "Uint8Array" || !HttpMethod.hasBody(method))) {
      return yield* Effect.fail(failure(new HttpClientError.EncodeError({ request, description: `Unsupported ${body._tag} body for ${method}` })))
    }
    const bytes = body._tag === "Uint8Array" ? body.body : undefined
    // Effect sets Content-Length for its byte bodies. Remove only the matching derived header:
    // URLSession owns framing. Copy own fields, not Headers.toJSON(), which redacts credentials.
    const headers = { ...request.headers }
    if (bytes && headers["content-length"] === String(bytes.byteLength)) delete headers["content-length"]
    const events = send({ url, method, headers, ...(bytes === undefined ? {} : { body: bytes }) })
    const owner = Option.getOrElse(yield* Effect.serviceOption(Scope.Scope), () => layerScope)
    const head = Deferred.makeUnsafe<Head, Error>()
    const chunks = yield* Queue.make<Uint8Array, Error | Cause.Done>({ capacity: 64 })
    const receive = Stream.runForEach(events, event => {
      if (event.kind === "response") return Deferred.doneUnsafe(head, Effect.succeed(event)) ? Effect.void : Effect.fail(new Error("Duplicate HTTP response head"))
      if (!Deferred.isDoneUnsafe(head)) return Effect.fail(new Error("HTTP data before response head"))
      return Queue.offerUnsafe(chunks, event.bytes) ? Effect.void : Effect.fail(new Error("Consumer exceeded native HTTP body buffer"))
    })
    return yield* Effect.uninterruptibleMask(restore => Effect.gen(function*() {
      const reader = yield* Effect.forkIn(receive, owner)
      // Even if the owner was already closed (so receive never started), wake both consumers.
      reader.addObserver(exit => {
        if (Exit.isFailure(exit)) {
          Deferred.doneUnsafe(head, Effect.failCause(exit.cause))
          Queue.failCauseUnsafe(chunks, exit.cause)
        } else {
          Deferred.doneUnsafe(head, Effect.fail(new Error("HTTP stream ended without response headers")))
          Queue.endUnsafe(chunks)
        }
      })
      const stop = Fiber.interrupt(reader)
      const meta = yield* restore(Deferred.await(head)).pipe(Effect.onInterrupt(() => stop),
        Effect.mapError(cause => failure(new HttpClientError.TransportError({ request, cause }))))
      return new NativeResponse(request, url, meta.status, meta.headers, Stream.fromQueue(chunks), stop)
    }))
  })
  return HttpClient.makeWith<never, never, HttpClientError.HttpClientError, never>(req => Effect.flatMap(req, execute), Effect.succeed)
}))
