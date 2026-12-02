import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function stepperProps(h: Elements["Tags"]) {
  h.stepper.prop("title", "Guests").prop("value", 2).prop("range", { lower: 1, upper: 8 }).prop("step", 2)
    .prop("accessibilityHint", "Number of guests").on("change", (value: number) => void value)
  h.stepper.prop("range", undefined).prop("step", undefined)
  // @ts-expect-error The value is a number, not a string.
  h.stepper.prop("value", "2")
  // @ts-expect-error A range is { lower, upper }.
  h.stepper.prop("range", [1, 8])
  // @ts-expect-error No tint: the stepper has no tinted part in this binding.
  h.stepper.prop("style", { tint: "accent" })
  // @ts-expect-error A stepper reports change, not press.
  h.stepper.on("press", () => undefined)
}
void stepperProps

function fixture() {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  return { host, writes }
}

test("stepper forwards title, integer value, range and step, and rejects values that are not exact integers", () => {
  const { host, writes } = fixture()
  const node = host.createElement("stepper")
  host.setProp(node, "title", "Guests")
  host.setProp(node, "range", { lower: -3, upper: 8, extra: true })
  host.setProp(node, "step", 2)
  host.setProp(node, "value", -3)
  host.setProp(node, "range", undefined)
  host.setProp(node, "step", undefined)
  host.setProp(node, "value", Number.MAX_SAFE_INTEGER)
  host.setProp(node, "value", undefined)
  expect(writes.splice(0)).toEqual([["title", "Guests"], ["range", JSON.stringify({ lower: -3, upper: 8 })], ["step", "2"],
    ["value", "-3"], ["range", ""], ["step", "1"], ["value", String(Number.MAX_SAFE_INTEGER)], ["value", "0"]])
  for (const invalid of [1.5, Number.MAX_SAFE_INTEGER + 1, NaN, Infinity, "2", null, true]) {
    expect(() => host.setProp(node, "value", invalid)).toThrow(TypeError)
  }
  for (const invalid of [0, -1, 1.5, "1", null, Number.MAX_SAFE_INTEGER + 1]) {
    expect(() => host.setProp(node, "step", invalid)).toThrow(TypeError)
  }
  for (const invalid of [{ lower: 2, upper: 1 }, { lower: 0.5, upper: 1 }, { lower: 0 }, [0, 1], null, "0...1",
    { lower: 0, upper: Number.MAX_SAFE_INTEGER + 1 }]) {
    expect(() => host.setProp(node, "range", invalid)).toThrow(TypeError)
  }
  for (const key of ["checked", "focused", "accessibilityLabel", "keyboardShortcut", "role", "total"]) {
    expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
  }
  expect(() => host.setEvents(node, { press: () => undefined }, () => false, {})).toThrow("unsupported 'press' event")
  expect(() => host.insertBefore(node, host.createText("Guests"), undefined)).toThrow("cannot contain children")
  // range and step belong to the stepper only.
  for (const kind of ["slider", "progress", "button"]) {
    expect(() => host.setProp(host.createElement(kind), "step", 1)).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})

test("increments update the model, a rejected change is restored, and history redraws committed steppers", async () => {
  type Fake = { kind: string; text: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const listeners = new Map<NativeNode, (payload?: unknown) => void>()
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
      // Like NativeNode.change(stepper:), the native side stores the new value before reporting it.
      if (callback) listeners.set(node, payload => { nodes.get(node)!.props.value = String(payload); callback(payload) })
      else listeners.delete(node)
    },
    __suDevToolsMatch(node, key, query) {
      const { kind, text } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind : (key === "label" || key === "text") && kind === "stepper" && text === query
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  // The model accepts values up to 6; the range widens once the count passes 3.
  let updates = 0
  const Guests = component({ name: "Guests", model: Schema.Number, message: Schema.Number }).make({
    init: () => 1,
    update: ({ model }, message) => (updates++, message <= 6 ? message : model),
    view: (h, count) => h.stack.children(h.stepper.prop("title", `Guests: ${count}`).prop("value", count)
      .prop("range", count > 3 ? { lower: 0, upper: 10 } : { lower: 1, upper: 4 }).prop("step", count > 3 ? 2 : undefined)
      .on("change", (value: number) => value))
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Guests, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "stepper")![0]
  const settle = async (done: () => boolean) => {
    for (let i = 0; i < 50 && !done(); i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = () => {
    const stepper = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    const display: Record<string, string> = { kind: stepper.kind, text: stepper.text, ...stepper.props }
    return display
  }
  try {
    expect(nodes.get(live)).toMatchObject({ text: "Guests: 1", props: { value: "1", range: JSON.stringify({ lower: 1, upper: 4 }), step: "1" } })
    history.capture(root, 0)
    // The native stepper reports the incremented Int; the model accepts it.
    listeners.get(live)!(2)
    await settle(() => nodes.get(live)!.text === "Guests: 2")
    listeners.get(live)!(4)
    await settle(() => nodes.get(live)!.text === "Guests: 4")
    expect(nodes.get(live)!.props).toMatchObject({ value: "4", range: JSON.stringify({ lower: 0, upper: 10 }), step: "2" })
    history.capture(root, 2)
    // The model rejects 8: the stepper is restored to the committed 4.
    listeners.get(live)!(8)
    await settle(() => nodes.get(live)!.props.value === "4")
    expect([updates, nodes.get(live)!.text, nodes.get(live)!.props.value]).toEqual([3, "Guests: 4", "4"])
    // A payload that is not a safe integer is rejected before it reaches the model.
    expect(() => listeners.get(live)!(2.5)).toThrow("invalid change payload")
    nodes.get(live)!.props.value = "4"
    expect(updates).toBe(3)
    expect([...nodes.values()].filter(fake => fake.kind === "stepper").length).toBe(1)
    const before = { listeners: listeners.size, updates, live: structuredClone(nodes.get(live)) }

    expect(history.show(2).skipped).toEqual([])
    expect(drawn()).toEqual({ kind: "stepper", text: "Guests: 4", value: "4", range: JSON.stringify({ lower: 0, upper: 10 }), step: "2" })
    history.show(0)
    expect(drawn()).toEqual({ kind: "stepper", text: "Guests: 1", value: "1", range: JSON.stringify({ lower: 1, upper: 4 }), step: "1" })
    // Drawings install no listeners, dispatch nothing and leave the live stepper alone.
    expect({ listeners: listeners.size, updates, live: nodes.get(live) }).toEqual(before)
    const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
    expect([find("text=Guests: 4"), find("stepper"), find("text=Guests: 1")]).toEqual([["stepper"], ["stepper"], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
