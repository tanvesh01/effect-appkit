import * as Renderer from "@effect/ui/Renderer"
import * as Effect from "effect/Effect"
import { mount, type start, type Bridge } from "effect-swiftui"

declare function __suLog(text: string): void
// Used only in diagnostic bundles. Never log raw props, models or messages.
export function trace<Name extends string, Model, Msg, Events>(root: Parameters<typeof start<Name, {}, Model, Msg, Events>>[0]) {
  const native = globalThis as unknown as Bridge
  const encoder = new TextEncoder()
  const counts = () => ({ create: 0, remove: 0, insert: 0, set: 0, props: 0, bytes: 0, bridgeMs: 0, updateMs: 0, viewMs: 0 })
  let writes = counts(), action = "mount"
  const timed = <A>(operation: () => A) => {
    const t = performance.now()
    const value = operation()
    writes.bridgeMs += performance.now() - t
    return value
  }
  const bridge = Object.create(native) as Bridge
  bridge.__suCreate = (kind, value) => { writes.create++; return timed(() => native.__suCreate(kind, value)) }
  bridge.__suInsert = (parent, node, anchor) => { writes.insert++; timed(() => native.__suInsert(parent, node, anchor)) }
  bridge.__suRemove = node => { writes.remove++; timed(() => native.__suRemove(node)) }
  bridge.__suSet = (node, key, value) => {
    writes.set++
    timed(() => native.__suSet(node, key, value))
    if (key === "props") { writes.props++; writes.bytes += encoder.encode(value).byteLength }
  }
  const phases = Renderer.slowPhases({ update: 0, view: 0, flush: 0, onSlow: slow => {
    if (slow.phase === "view") writes.viewMs += slow.duration
    else if (slow.phase === "update") {
      writes.updateMs += slow.duration
      const message = slow.message as { _tag: string; query?: string }
      action = message._tag === "ChangedSearch" ? (message.query === "" ? "clear" : "search") : message._tag
    } else {
      __suLog("NOTEBOOK_TRACE " + JSON.stringify({ action, ...writes, flushMs: slow.duration }))
      writes = counts(); action = "other"
    }
  } })
  Effect.runFork(Effect.scoped(Effect.andThen(mount(bridge, root, {}), Effect.never)).pipe(Effect.provide(phases)))
}
