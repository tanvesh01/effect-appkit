import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"
import { type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"

// Type-checked by `bun run check`.
function disabledProps(h: Elements["Tags"], disabled: boolean | undefined) {
  h.button.prop("disabled", disabled)
  h.checkbox.prop("disabled", disabled)
  h.slider.prop("disabled", disabled)
  h.stepper.prop("disabled", disabled)
  h.textEditor.prop("disabled", disabled)
  h.stack.prop("disabled", disabled)
  h.row.prop("disabled", disabled)
  h.scroll.prop("disabled", disabled)
  h.list.prop("disabled", disabled)
  // @ts-expect-error disabled is a boolean, not a string.
  h.button.prop("disabled", "true")
  // @ts-expect-error A label has no interaction to disable.
  h.label.prop("disabled", disabled)
  // @ts-expect-error A shape has no interaction to disable.
  h.rectangle.prop("disabled", disabled)
}
void disabledProps

function fixture() {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[NativeNode, string, string]> = []
  const root = handle()
  const host = makeHost({
    __suRoot: root, __suCreate: handle, __suSet: (...write) => { writes.push(write) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  return { host, root, writes }
}

test("controls and containers send disabled as a boolean, and undefined clears to SwiftUI's false", () => {
  const { host, writes } = fixture()
  for (const kind of ["button", "checkbox", "slider", "stepper", "textEditor", "stack", "row", "scroll", "list"]) {
    const node = host.createElement(kind)
    for (const value of [true, false, true, undefined]) host.setProp(node, "disabled", value)
    for (const invalid of [null, 0, 1, "true", "", {}]) expect(() => host.setProp(node, "disabled", invalid)).toThrow(TypeError)
    expect(writes.splice(0)).toEqual([[node, "disabled", "true"], [node, "disabled", "false"],
      [node, "disabled", "true"], [node, "disabled", "false"]])
  }
})

test("views without interaction, sections and custom views reject disabled before any write", () => {
  const { host, root, writes } = fixture()
  for (const kind of ["label", "spacer", "divider", "progress", "symbolLabel", "symbolImage", "rectangle", "circle",
    "section", "sectionWithFooter", "custom:Card"]) {
    expect(() => host.setProp(host.createElement(kind), "disabled", true)).toThrow("unsupported property")
  }
  for (const node of [root, host.createText("text")]) {
    expect(() => host.setProp(node, "disabled", true)).toThrow("unsupported property")
  }
  expect(writes.filter(([, key]) => key === "disabled")).toEqual([])
})

test("history draws the committed disabled state of each render, not the live one, and keeps the editor placeholder", async () => {
  type Fake = { kind: string; text: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const presses = new Map<NativeNode, () => void>()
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
      if (callback) presses.set(node, () => callback())
      else presses.delete(node)
    },
    __suDevToolsMatch: () => false,
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  // Step 0: nothing disabled. Step 1: the stack. Step 2: only the button and slider. Step 3: cleared.
  const states = [
    { stack: undefined, button: undefined, slider: false },
    { stack: true, button: false, slider: undefined },
    { stack: false, button: true, slider: true },
    { stack: undefined, button: undefined, slider: undefined }
  ] as const
  const Panel = component({ name: "Panel", model: Schema.Number, message: Schema.Literal("Press") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => h.stack.prop("disabled", states[step]!.stack).children(
      h.button.prop("title", `Step ${step}`).prop("disabled", states[step]!.button).on("press", "Press"),
      h.slider.prop("value", 0.5).prop("disabled", states[step]!.slider)
        .prop("bounds", step === 2 ? { lower: -1, upper: 2 } : undefined)
        .prop("step", step === 2 ? 0.25 : undefined).prop("controlSize", step === 2 ? "small" : undefined),
      h.textEditor.prop("value", "draft").prop("disabled", true))
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Panel, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "button")![0]
  const settle = async (title: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.text !== title; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  // The drawn wrapper holds the drawn stack; report each node's kind, text and disabled wire.
  const drawn = () => {
    const stack = nodes.get(nodes.get(preview!)!.children[0]!)!
    const entry = (fake: Fake): { kind: string; text: string; disabled: string | undefined } =>
      ({ kind: fake.kind, text: fake.text, disabled: fake.props.disabled })
    return [entry(stack), ...stack.children.map(child => entry(nodes.get(child)!))]
  }
  try {
    history.capture(root, 0)
    for (let step = 1; step < states.length; step++) {
      presses.get(live)!()
      await settle(`Step ${step}`)
      history.capture(root, step)
    }
    // The live tree is at step 3 (cleared); drawings still show their own committed state.
    expect(nodes.get(live)!.props.disabled).toBe("false")
    const before = { listeners: presses.size, live: structuredClone(nodes.get(live)) }
    const placeholder = { kind: "label", text: "[textEditor not painted]", disabled: undefined }
    const expected = (step: number, stack?: string, button?: string, slider?: string) => [
      { kind: "stack", text: "", disabled: stack }, { kind: "button", text: `Step ${step}`, disabled: button },
      { kind: "slider", text: "0.5", disabled: slider }, placeholder]
    history.show(1)
    expect(drawn()).toEqual(expected(1, "true"))
    history.show(2)
    expect(drawn()).toEqual(expected(2, undefined, "true", "true"))
    const replayedStack = nodes.get(nodes.get(preview!)!.children[0]!)!
    expect(nodes.get(replayedStack.children[1]!)!.props).toEqual({ value: "0.5", bounds: '{"lower":-1,"upper":2}',
      step: "0.25", controlSize: "small", disabled: "true" })
    for (const step of [0, 3]) {
      history.show(step)
      expect(drawn()).toEqual(expected(step))
    }
    expect({ listeners: presses.size, live: nodes.get(live) }).toEqual(before)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
