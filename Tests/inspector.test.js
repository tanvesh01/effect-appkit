import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Redacted from "effect/Redacted"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"
import { component, mount } from "effect-appkit"

const Secret = Schema.Redacted(Schema.String)
const Change = UiSchema.TaggedEnum({ Increment: { secret: Secret } })
const Row = component({
  name: "Row", model: Schema.Struct({ count: Schema.Number, secret: Secret }), message: Change
}).make({
  init: () => ({ count: 0, secret: Redacted.make("model secret") }),
  update: ({ model }, { secret }) => ({ count: model.count + 1, secret }),
  view: h => h.button.prop("title", "Increment").on("press", Change.Increment({ secret: Redacted.make("message secret") }))
})
const ListMessage = UiSchema.TaggedEnum({ Toggle: {} })
const List = component({ name: "List", model: Schema.Boolean, message: ListMessage }).make({
  init: () => true,
  update: ({ model }) => !model,
  view: (h, visible) => h.stack.children(
    Row(h, { key: "left", props: {} }), visible && Row(h, { key: "right", props: {} }),
    h.keepAlive(s => visible && Row(s, { key: "kept", props: {} }))
  )
})

// Only Swift's node operations are substituted. The host, renderer, component instances,
// pressed-event dispatch and schema encoder are the same ones used in JavaScriptCore.
function node(kind) {
  return { kind, children: [], parent: null }
}
function detach(child) {
  if (!child.parent) return
  const siblings = child.parent.children
  siblings.splice(siblings.indexOf(child), 1)
  child.parent = null
}

test("a pick and reverse highlight identify the same keyed row as its recorded update", async () => {
  let session, inspect, nodesOf
  const frames = []
  const encoder = MessageLog.makeEncoder()
  const bridge = {
    __akRoot: node("root"), __akCreate: node,
    __akSet(child, key, value) { child[key] = value },
    __akListen(child, callback) { child.action = callback },
    __akInsert(parent, child, before) {
      detach(child)
      parent.children.splice(before ? parent.children.indexOf(before) : parent.children.length, 0, child)
      child.parent = parent
    },
    __akDetach: detach, __akRemove: detach,
    __akWindowTitle(title) { this.title = title },
    __akInspectInstall(id, lookup, nodes) { session = id; inspect = lookup; nodesOf = nodes }
  }
  const scope = Scope.makeUnsafe()
  let left
  try {
    const root = Effect.runSync(mount(bridge, List, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record: entry => frames.push(encoder.encode(entry)) }),
      Scope.provide(scope)
    ))
    expect(root.session).toBe(session)
    const stack = bridge.__akRoot.children[0]
    const [first, right, kept] = stack.children
    const keptOwner = inspect(kept)
    left = first
    const before = inspect(left), picked = inspect(right)
    const redacted = { "~redacted": true }
    expect(before.component).toBe("Row")
    expect(before.path).toBe("/List/Row[left]")
    expect(picked.path).toBe("/List/Row[right]")
    expect(picked.instance).toBeNumber()
    expect(picked.instance).not.toBe(before.instance)
    expect(nodesOf(picked.instance)).toEqual([right])
    expect(nodesOf(before.instance)).toEqual([left])
    right.action()
    const update = frames.findLast(frame => frame._tag === "Update")
    expect(update).toMatchObject({ session, instance: picked.instance, model: { count: 1, secret: redacted },
      message: { _tag: "Increment", secret: redacted } })
    expect(inspect(left)).toEqual(before)
    root.send(ListMessage.Toggle())
    await Promise.resolve()
    expect(inspect(right)).toBeNull()
    expect(nodesOf(picked.instance)).toEqual([])
    expect(inspect(kept)).toBeNull()
    expect(nodesOf(keptOwner.instance)).toEqual([])
    root.send(ListMessage.Toggle())
    await Promise.resolve()
    expect(inspect(kept)).toEqual(keptOwner)
    expect(nodesOf(keptOwner.instance)).toEqual([kept])
    const replacement = inspect(stack.children[1])
    expect(replacement.path).toBe(picked.path)
    expect(replacement.instance).not.toBe(picked.instance)
    expect(nodesOf(replacement.instance)).toEqual([stack.children[1]])
  } finally {
    Effect.runSync(Scope.close(scope, Exit.void))
  }
  expect(inspect(left)).toBeNull()
})
