import "effect-swiftui/runtime"
import * as Command from "@effect/ui/Command"
import { type Bridge, component, mount, start } from "effect-swiftui"
import * as Effect from "effect/Effect"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

const bridge = globalThis as typeof globalThis & Bridge & { callerOwnedScope?: boolean }
// Outside the rendered subtree so Swift can observe release even after unmount.
const trace = bridge.__suCreate("label", "")
bridge.__suInsert(bridge.__suRoot, trace, null)
const events: string[] = []
function record(event: string) {
  events.push(event)
  bridge.__suSet(trace, "value", events.join(", "))
}

let acquisitions = 0
const Hold = Command.make("Hold", {}, () => Effect.scoped(Effect.gen(function*() {
  yield* Effect.acquireRelease(Effect.sync(() => {
    const id = ++acquisitions
    record(`acquire ${id}`)
    return id
  }), id => Effect.andThen(Effect.sleep("10 millis"), Effect.sync(() => record(`release ${id}`))))
  return yield* Effect.never
})))

function replaceRoot(): void { start(Lifetime, {}) }
const Replace = Command.make("Replace", {}, () => Effect.sync(replaceRoot))
const Lifetime = component({
  name: "Lifetime",
  model: Schema.String,
  message: Schema.Literal("Replace")
}).make({
  init: $ => $.set(events.join(", ") || "none").run(Hold.make()),
  update: $ => $.run(Replace.make().pipe(Command.asNoop)),
  view: (h, previous) => h.button.prop("title", `Replace root (previous: ${previous})`).on("press", "Replace")
})

if (bridge.callerOwnedScope) {
  const caller = Scope.makeUnsafe()
  Effect.runSync(Effect.gen(function*() {
    yield* Effect.acquireRelease(
      Effect.sync(() => record("acquire caller")),
      () => Effect.sync(() => record("release caller"))
    )
    yield* mount(bridge, Lifetime, {})
  }).pipe(Scope.provide(caller)))
} else {
  replaceRoot()
}
