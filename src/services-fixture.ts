import "effect-appkit/runtime"
import { Command, Query, QueryPersistence, Route, Router, UiSchema } from "@effect/ui"
import { Cause, Effect, Exit, Layer, Option, Schema, Scope, Stream } from "effect"
import * as AsyncResult from "effect/reactivity/AsyncResult"
import { type Bridge, component, mount } from "effect-appkit"
import { connectivityLayer, HTTPTransport, httpLayer, keyValueStoreLayer, nativeCall, routerLayer, visibilityLayer } from "effect-appkit/services"

const routes = Route.union({ Inbox: Route.make("/"), Note: Route.make("/note/:id", { params: { id: Schema.Number } }) })
class Summary extends Query.Service<Summary>()("notes/Summary", {
  success: Schema.String, error: Schema.String, staleTime: 0, persist: true
}) {
  static readonly layer = this.toLayer(Effect.gen(function*() {
    const http = yield* HTTPTransport
    return () => Effect.gen(function*() {
      const url = yield* nativeCall("catalog", "summaryURL").pipe(Effect.flatMap(Schema.decodeUnknownEffect(Schema.String)))
      const bytes = http.request({ url }).pipe(Stream.mapEffect(event => {
        if (event.kind === "response") return event.status === 200 ? Effect.succeed(new Uint8Array(0)) : Effect.fail(`HTTP ${event.status}`)
        return nativeCall("catalog", "receivedChunk", event.bytes.length).pipe(Effect.mapError(String), Effect.as(event.bytes))
      }))
      return (yield* bytes.pipe(Stream.decodeText(), Stream.mkString)).trim()
    }).pipe(Effect.mapError(String))
  }))
}
const Message = UiSchema.TaggedEnum({ ChangedRoute: { route: routes }, OpenNote: {}, ToggleWatch: {}, ToggledDirty: {} })
const Inbox = component({
  name: "Inbox", props: Schema.Struct({ route: routes }), model: Schema.Struct({ route: routes, watching: Schema.Boolean, dirty: Schema.Boolean }), message: Message,
  queries: { summary: { query: Summary, args: ({ model }) => model.watching ? {} : undefined } }
}).make({
  init: ({ props }) => ({ ...props, watching: true, dirty: false }),
  update: {
    ChangedRoute: ({ model }, { route }) => ({ ...model, route }),
    ToggleWatch: ({ model }) => ({ ...model, watching: !model.watching }),
    ToggledDirty: ({ model }) => ({ ...model, dirty: !model.dirty }),
    OpenNote: $ => $.run(Router.push(routes, routes.Note({ params: { id: 1 } })).pipe(Command.asNoop))
  },
  subscriptions: ({ model }) => [Router.subscription(routes, model.route, route => Message.ChangedRoute({ route })), model.dirty && Router.blocked("note")],
  view: (h, model) => h.stack.children(
    h.label.prop("value", `Route: ${routes.print(model.route)}`),
    h.label.prop("value", `${h.queries.summary._tag}: ${Option.getOrElse(AsyncResult.value(h.queries.summary), () => "no summary")}`),
    h.button.prop("title", model.dirty ? "Discard edits" : "Edit note").on("press", Message.ToggledDirty()),
    h.button.prop("title", model.watching ? "Stop watching" : "Watch summary").on("press", Message.ToggleWatch()),
    h.button.prop("title", "Open first note").on("press", Message.OpenNote()),
    h.queries.summary._tag === "Failure" && h.label.prop("value", Cause.pretty(h.queries.summary.cause))
  )
})

const services = Layer.mergeAll(
  Summary.layer.pipe(Layer.provide(httpLayer)), visibilityLayer, connectivityLayer, routerLayer(routes),
  QueryPersistence.layerKvs({ prefix: "notes/demo", maxAge: "7 days" }).pipe(Layer.provide(keyValueStoreLayer))
)
const bridge = globalThis as typeof globalThis & Bridge & { __akUnmount: () => void }
const scope = Scope.makeUnsafe()
bridge.__akUnmount = () => Effect.runSync(Scope.close(scope, Exit.void))
Effect.runSync(Effect.gen(function*() {
  const context = yield* Layer.buildWithScope(services, scope)
  yield* Effect.gen(function*() {
    yield* mount(bridge, Inbox, yield* Router.props(routes))
  }).pipe(Effect.provideContext(context))
}).pipe(Scope.provide(scope)))
