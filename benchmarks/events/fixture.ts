import { component, defineNativeView, makeHost, SwiftUI, type Bridge } from "../../src/swiftui.ts"
import * as Renderer from "@effect/ui/Renderer"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

type Input = number | string | number[] | { step: number } | {
  document: { id: string; revision: number }; selection: { anchor: number; head: number }; replacement: string
} | {
  revision: number; title: string; tasks: Array<{ id: string; title: string; done: boolean }>
}
const g = globalThis as typeof globalThis & Bridge & {
  handlerProbe: boolean
  expectedEvents?: Input[]
  markEntry(): void
  markCommit(updates: number): void
  __suUnmount(): Promise<void>
}
const Driver = defineNativeView<{}, Input>("Input"), Quiet = defineNativeView<{}>("Silent")
const props = {}
function delta(e: Input) {
  if (typeof e === "number") return e
  if (typeof e === "string") return e.length
  if ("step" in e) return e.step
  if (Array.isArray(e)) return e.reduce((sum, n) => sum + n, 0)
  if ("selection" in e) {
    return e.document.id.length + e.document.revision + Math.abs(e.selection.head - e.selection.anchor) + e.replacement.length
  }
  let sum = e.revision + e.title.length
  for (const t of e.tasks) sum += t.id.length + t.title.length + Number(t.done)
  return sum
}
function sameValue(a: unknown, b: unknown): boolean {
  if (a === b) return true
  if (typeof a !== "object" || a === null || typeof b !== "object" || b === null ||
      Object.getPrototypeOf(a) !== Object.getPrototypeOf(b)) return false
  const keys = Object.keys(a)
  return keys.length === Object.keys(b).length && keys.every(k =>
    Object.hasOwn(b, k) && sameValue(Reflect.get(a, k), Reflect.get(b, k)))
}
let verified = 0
const expected = g.expectedEvents
const receive = expected ? (e: Input) => {
  if (!sameValue(e, expected[verified++ % expected.length])) throw new Error("Event differs from JSON control")
  return delta(e)
} : g.handlerProbe ? (e: Input) => { g.markEntry(); return delta(e) } : delta
let updates = 0
const Root = component({ name: "EventBench", model: Schema.Number, message: Schema.Number }).make({
  init: () => 0,
  update: g.handlerProbe
    ? (state, n) => { updates++; return state.model + n }
    : (state, n) => { g.markEntry(); updates++; return state.model + n },
  view: (h, n) => h.stack.children(Driver(props, receive), Quiet(props), h.label.prop("value", String(n)))
})
const scope = Scope.makeUnsafe()
Effect.runSync(Renderer.mount(Root, {}, g.__suRoot).pipe(
  Effect.provideService(Renderer.Renderer, { host: { ...makeHost(g), commit: () => g.markCommit(updates) } }),
  Effect.provideService(SwiftUI, g), Scope.provide(scope)
))
g.__suUnmount = () => Effect.runPromise(Scope.close(scope, Exit.void))
