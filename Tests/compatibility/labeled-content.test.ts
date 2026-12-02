import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"
import schema from "../../schema/style.schema.json" with { type: "json" }

// Type-checked by `bun run check`.
function labeledContentProps(h: Elements["Tags"]) {
  h.labeledContent.prop("title", "Total").prop("value", "$12.00").prop("style", { padding: 2, opacity: 0.8 })
  h.labeledContent.prop("value", undefined).prop("accessibilityIdentifier", "total")
  h.labeledContent.prop("labelsHidden", undefined)
  // @ts-expect-error Label changes must not replace a focused checkbox.
  h.checkbox.prop("labelsHidden", true)
  // @ts-expect-error Label changes must not interrupt a held stepper.
  h.stepper.prop("labelsHidden", false)
  // @ts-expect-error The value is verbatim text, not a number to format.
  h.labeledContent.prop("value", 12)
  // @ts-expect-error The title is verbatim text, not a localized key or resource.
  h.labeledContent.prop("title", { key: "total" })
  // @ts-expect-error textStyle is limited to label, symbolLabel and symbolImage by the style contract.
  h.labeledContent.prop("style", { textStyle: "caption" })
  // @ts-expect-error No accessibility hint is bound.
  h.labeledContent.prop("accessibilityHint", "Sum")
  // @ts-expect-error The node-prop contract gives symbolLabel no value prop.
  h.symbolLabel.prop("value", "x")
  // @ts-expect-error LabeledContent has no events.
  h.labeledContent.on("press", () => undefined)
}
void labeledContentProps

test("labeledContent forwards title and value verbatim", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  expect(schema["x-node-props"].value.labeledContent).toBe(true)
  const node = host.createElement("labeledContent")
  for (const value of [true, false, true, undefined]) host.setProp(node, "labelsHidden", value)
  expect(writes.splice(0)).toEqual([["labelsHidden", "true"], ["labelsHidden", "false"], ["labelsHidden", "true"], ["labelsHidden", "false"]])
  expect(() => host.setProp(node, "labelsHidden", "false")).toThrow(TypeError)
  for (const kind of ["checkbox", "stepper", "button", "textField", "secureField", "form"]) {
    expect(() => host.setProp(host.createElement(kind), "labelsHidden", true)).toThrow("unsupported property")
  }
  // Markdown, format specifiers, interpolation syntax and spaces reach SwiftUI unchanged; Swift draws them verbatim.
  for (const [key, value] of [["title", "**Total** %@"], ["value", "\\(price) _12_ 50%"], ["value", ""], ["value", undefined],
    ["title", undefined], ["title", "  Ünïcode  "]] as const) host.setProp(node, key, value)
  host.setProp(node, "style", { width: 200 })
  expect(writes.splice(0)).toEqual([["title", "**Total** %@"], ["value", "\\(price) _12_ 50%"], ["value", ""], ["value", ""],
    ["title", ""], ["title", "  Ünïcode  "], ["style", JSON.stringify({ width: 200 })]])
  for (const key of ["title", "value"]) {
    for (const invalid of [12, null, true, { key: "total" }]) expect(() => host.setProp(node, key, invalid)).toThrow(TypeError)
  }
  for (const style of [{ tint: "accent" }, { foreground: "primary" }, { textStyle: "caption" }, { spacing: 2 }]) {
    expect(() => host.setProp(node, "style", style)).toThrow("style.")
  }
  for (const key of ["accessibilityHint", "accessibilityLabel", "disabled", "role", "currentValueLabel", "footer", "checked"]) {
    expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
  }
  expect(() => host.setEvents(node, { press: () => undefined }, () => false, {})).toThrow("unsupported 'press' event")
  expect(() => host.insertBefore(node, host.createText("x"), undefined)).toThrow("cannot contain children")
  // Kinds that own a `value` by hand keep their own rules; others reject it.
  for (const kind of ["symbolLabel", "button", "checkbox", "section"]) {
    expect(() => host.setProp(host.createElement(kind), "value", "x")).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})

test("the model drives one labeledContent, and history redraws each committed title and value without listeners", async () => {
  type Fake = { kind: string; text: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const listeners = new Map<NativeNode, () => void>()
  let preview: NativeNode | null = null
  const bridge: Bridge & InspectionBridge = {
    __suRoot: make("root", ""),
    __suCreate: make,
    __suSet(node, key, value) {
      const fake = nodes.get(node)!
      if (key === "title") fake.text = value
      else fake.props[key] = value
    },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) },
    __suRemove() {},
    __suListen(node, callback) {
      if (callback) listeners.set(node, () => callback())
      else listeners.delete(node)
    },
    __suDevToolsMatch(node, key, query) {
      const { kind, text, props } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind
        : (key === "label" || key === "text") && kind === "labeledContent" && (text === query || props.value === query)
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  // Each press changes the title, the value or both; step 2 has an empty value and step 3 Markdown-like text.
  const states = [
    { title: "Subtotal", value: "$10.00" },
    { title: "Subtotal", value: "$12.50" },
    { title: "Total", value: undefined },
    { title: "**Due** %@", value: "_$14.75_" }
  ] as const
  let updates = 0
  const Receipt = component({ name: "Receipt", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => {
      const { title, value } = states[step]!
      return h.stack.children(h.labeledContent.prop("title", title).prop("value", value).prop("labelsHidden", step === 1 || undefined),
        h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Receipt, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "labeledContent")![0]
  const next = [...nodes].find(([, fake]) => fake.kind === "button")![0]
  const settle = async (title: string, value: string) => {
    for (let i = 0; i < 50 && (nodes.get(live)!.text !== title || nodes.get(live)!.props.value !== value); i++) {
      await new Promise(resolve => setTimeout(resolve, 1))
    }
  }
  const drawn = () => {
    const item = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    const display: Record<string, string> = { kind: item.kind, text: item.text, ...item.props }
    return display
  }
  try {
    expect(nodes.get(live)).toMatchObject({ text: "Subtotal", props: { value: "$10.00" } })
    history.capture(root, 0)
    for (const [step, state] of states.entries()) {
      if (step === 0) continue
      listeners.get(next)!()
      await settle(state.title, state.value ?? "")
      expect([step, updates, nodes.get(live)!.text, nodes.get(live)!.props.value]).toEqual([step, step, state.title, state.value ?? ""])
      history.capture(root, step)
    }
    // One native node for every state: title and value writes update it in place.
    expect([...nodes.values()].filter(fake => fake.kind === "labeledContent").length).toBe(1)
    expect(listeners.has(live)).toBe(false)
    const before = { listeners: listeners.size, updates, live: structuredClone(nodes.get(live)) }

    expect(history.show(1).skipped).toEqual([])
    expect(drawn()).toEqual({ kind: "labeledContent", text: "Subtotal", value: "$12.50", labelsHidden: "true" })
    history.show(2)
    expect(drawn()).toEqual({ kind: "labeledContent", text: "Total", value: "" })
    history.show(0)
    expect(drawn()).toEqual({ kind: "labeledContent", text: "Subtotal", value: "$10.00" })
    history.show(3)
    expect(drawn()).toEqual({ kind: "labeledContent", text: "**Due** %@", value: "_$14.75_" })
    // Drawings install no listeners, dispatch nothing and leave the live node alone.
    expect({ listeners: listeners.size, updates, live: nodes.get(live) }).toEqual(before)
    const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
    expect([find("text=**Due** %@"), find("text=_$14.75_"), find("labeledContent"), find("text=Subtotal")])
      .toEqual([["labeledContent"], ["labeledContent"], ["labeledContent"], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
