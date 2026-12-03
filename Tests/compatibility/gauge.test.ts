import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function gaugeProps(h: Elements["Tags"]) {
  h.gauge.prop("title", "Battery").prop("value", 0.4).prop("bounds", { lower: -1, upper: 1.5 })
    .prop("accessibilityHint", "Charge level").prop("style", { width: 120, padding: 2, opacity: 0.8 })
  h.gauge.prop("bounds", undefined)
  h.gauge.prop("currentValueLabel", "40%").prop("boundsLabels", { minimum: "0", maximum: "100" })
  h.gauge.prop("currentValueLabel", undefined).prop("boundsLabels", undefined)
  // @ts-expect-error Apple takes the minimum and maximum labels together.
  h.gauge.prop("boundsLabels", { minimum: "0" })
  // @ts-expect-error Labels are verbatim strings.
  h.gauge.prop("currentValueLabel", 40)
  // @ts-expect-error The label slots belong to the gauge only, by the node-prop contract.
  h.progress.prop("currentValueLabel", "40%")
  // @ts-expect-error The label slots belong to the gauge only, by the node-prop contract.
  h.slider.prop("boundsLabels", { minimum: "0", maximum: "1" })
  // @ts-expect-error The value is a number.
  h.gauge.prop("value", "0.4")
  // @ts-expect-error Bounds are { lower, upper }.
  h.gauge.prop("bounds", [0, 1])
  // @ts-expect-error Tint is limited to button, checkbox and slider by the style contract.
  h.gauge.prop("style", { tint: "accent" })
  // @ts-expect-error A gauge has no text style.
  h.gauge.prop("style", { textStyle: "caption" })
  // @ts-expect-error A gauge has no events.
  h.gauge.on("change", () => undefined)
}
void gaugeProps

test("gauge forwards title, value and bounds, and rejects non-finite values and empty or inverted bounds", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const node = host.createElement("gauge")
  host.setProp(node, "title", "Battery")
  host.setProp(node, "bounds", { lower: -1, upper: 1.5, extra: true })
  host.setProp(node, "value", 0.25)
  // The renderer writes a controlled value again after each patch; an unchanged value is not sent twice.
  host.setProp(node, "value", 0.25)
  host.setProp(node, "value", 2)
  host.setProp(node, "bounds", undefined)
  host.setProp(node, "value", undefined)
  host.setProp(node, "style", { width: 120 })
  // Label slots: "" leaves a slot out; a present label, even an empty one, is JSON.
  host.setProp(node, "currentValueLabel", "25%")
  host.setProp(node, "currentValueLabel", "")
  host.setProp(node, "currentValueLabel", undefined)
  host.setProp(node, "boundsLabels", { maximum: "Full", minimum: "Empty", extra: "x" })
  host.setProp(node, "boundsLabels", undefined)
  expect(writes.splice(0)).toEqual([["title", "Battery"], ["bounds", JSON.stringify({ lower: -1, upper: 1.5 })], ["value", "0.25"],
    ["value", "2"], ["bounds", ""], ["value", "0"], ["style", JSON.stringify({ width: 120 })],
    ["currentValueLabel", '"25%"'], ["currentValueLabel", '""'], ["currentValueLabel", ""],
    ["boundsLabels", '{"minimum":"Empty","maximum":"Full"}'], ["boundsLabels", ""]])
  for (const invalid of [25, null, true, { text: "25%" }]) expect(() => host.setProp(node, "currentValueLabel", invalid)).toThrow(TypeError)
  for (const invalid of [{ minimum: "0" }, { maximum: "1" }, { minimum: 0, maximum: 1 }, ["0", "1"], null, "0...1"]) {
    expect(() => host.setProp(node, "boundsLabels", invalid)).toThrow(TypeError)
  }
  for (const invalid of [NaN, Infinity, -Infinity, "1", null, true]) expect(() => host.setProp(node, "value", invalid)).toThrow(TypeError)
  for (const invalid of [{ lower: 1, upper: 1 }, { lower: 2, upper: 1 }, { lower: 0, upper: Infinity }, { lower: 0 }, [0, 1], null, "0...1"]) {
    expect(() => host.setProp(node, "bounds", invalid)).toThrow(TypeError)
  }
  for (const style of [{ tint: "accent" }, { foreground: "primary" }, { textStyle: "caption" }, { spacing: 2 }]) {
    expect(() => host.setProp(node, "style", style)).toThrow("style.")
  }
  for (const key of ["total", "checked", "focused", "accessibilityLabel", "range", "step", "role"]) {
    expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
  }
  expect(() => host.setEvents(node, { change: () => undefined }, () => false, {})).toThrow("unsupported 'change' event")
  expect(() => host.insertBefore(node, host.createText("Battery"), undefined)).toThrow("cannot contain children")
  for (const kind of ["progress", "stepper"]) {
    expect(() => host.setProp(host.createElement(kind), "bounds", { lower: 0, upper: 1 })).toThrow("unsupported property")
  }
  for (const kind of ["progress", "slider", "stepper"]) {
    expect(() => host.setProp(host.createElement(kind), "currentValueLabel", "1")).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "boundsLabels", { minimum: "0", maximum: "1" })).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})

test("the model drives one gauge, and history redraws committed gauges without listeners", async () => {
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
      const { kind, text } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind : (key === "label" || key === "text") && kind === "gauge" && text === query
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  // Each press moves the reading. Step 1 adds a current-value label, step 2 uses custom bounds and both label slots,
  // step 3 keeps only the bounds labels. The live gauge stays on step 3 while history draws the earlier steps.
  const states = [
    { title: "Battery", value: 0.4, bounds: undefined, current: undefined, labels: undefined },
    { title: "Battery", value: 0.9, bounds: undefined, current: "90%", labels: undefined },
    { title: "Temperature", value: 21.5, bounds: { lower: -10, upper: 40 }, current: "21.5°", labels: { minimum: "-10°", maximum: "40°" } },
    { title: "Temperature", value: 30, bounds: { lower: -10, upper: 40 }, current: undefined, labels: { minimum: "Cold", maximum: "Hot" } }
  ] as const
  let updates = 0
  const Meter = component({ name: "Meter", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => {
      const { title, value, bounds, current, labels } = states[step]!
      return h.stack.children(h.gauge.prop("title", title).prop("value", value).prop("bounds", bounds)
        .prop("currentValueLabel", current).prop("boundsLabels", labels),
        h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Meter, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "gauge")![0]
  const next = [...nodes].find(([, fake]) => fake.kind === "button")![0]
  const settle = async (value: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.props.value !== value; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = () => {
    const gauge = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    const display: Record<string, string> = { kind: gauge.kind, text: gauge.text, ...gauge.props }
    return display
  }
  try {
    expect(nodes.get(live)).toMatchObject({ text: "Battery", props: { value: "0.4", bounds: "", currentValueLabel: "", boundsLabels: "" } })
    history.capture(root, 0)
    for (const [step, state] of states.entries()) {
      if (step === 0) continue
      listeners.get(next)!()
      await settle(String(state.value))
      expect([step, updates, nodes.get(live)!.text, nodes.get(live)!.props.value, nodes.get(live)!.props.bounds,
        nodes.get(live)!.props.currentValueLabel, nodes.get(live)!.props.boundsLabels])
        .toEqual([step, step, state.title, String(state.value), state.bounds ? JSON.stringify(state.bounds) : "",
          state.current === undefined ? "" : JSON.stringify(state.current), state.labels ? JSON.stringify(state.labels) : ""])
      history.capture(root, step)
    }
    expect(nodes.get(live)!.props).toMatchObject({ currentValueLabel: "", boundsLabels: JSON.stringify({ minimum: "Cold", maximum: "Hot" }) })
    expect([...nodes.values()].filter(fake => fake.kind === "gauge").length).toBe(1)
    expect(listeners.has(live)).toBe(false)
    const before = { listeners: listeners.size, updates, live: structuredClone(nodes.get(live)) }

    expect(history.show(2).skipped).toEqual([])
    expect(drawn()).toEqual({ kind: "gauge", text: "Temperature", value: "21.5", bounds: JSON.stringify({ lower: -10, upper: 40 }),
      currentValueLabel: '"21.5°"', boundsLabels: JSON.stringify({ minimum: "-10°", maximum: "40°" }) })
    // Default bounds and absent label slots are not written, like a fresh gauge, even though the live gauge has labels.
    history.show(1)
    expect(drawn()).toEqual({ kind: "gauge", text: "Battery", value: "0.9", currentValueLabel: '"90%"' })
    history.show(0)
    expect(drawn()).toEqual({ kind: "gauge", text: "Battery", value: "0.4" })
    history.show(3)
    expect(drawn()).toEqual({ kind: "gauge", text: "Temperature", value: "30", bounds: JSON.stringify({ lower: -10, upper: 40 }),
      boundsLabels: JSON.stringify({ minimum: "Cold", maximum: "Hot" }) })
    expect({ listeners: listeners.size, updates, live: nodes.get(live) }).toEqual(before)
    const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
    expect([find("text=Temperature"), find("gauge"), find("text=Battery")]).toEqual([["gauge"], ["gauge"], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
