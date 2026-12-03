import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, type ButtonRole, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function roleProps(h: Elements["Tags"]) {
  h.button.prop("title", "Delete").prop("role", "destructive").on("press", () => undefined)
  h.button.prop("role", "cancel")
  h.button.prop("role", undefined)
  h.button.prop("role", "close")
  h.button.prop("role", "confirm").prop("controlSize", "extraLarge").prop("buttonBorderShape", "capsule").prop("buttonRepeatBehavior", "disabled")
  // @ts-expect-error The SDK has no medium control size.
  h.button.prop("controlSize", "medium")
  // @ts-expect-error A checkbox (Toggle) has no ButtonRole.
  h.checkbox.prop("role", "cancel")
}
void roleProps
// Runtime availability is checked by Swift before accepting newer roles.
type Same<A, B> = [A] extends [B] ? [B] extends [A] ? true : false : false
const exactRoles: Same<ButtonRole, "cancel" | "close" | "confirm" | "destructive"> = true
void exactRoles

test("button role forwards cancel and destructive, clears to the no-role sentinel and rejects other values", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const button = host.createElement("button")
  for (const value of ["destructive", "cancel", "confirm", "close", undefined]) host.setProp(button, "role", value)
  expect(writes.splice(0)).toEqual([["role", "destructive"], ["role", "cancel"], ["role", "confirm"], ["role", "close"], ["role", ""]])
  for (const invalid of ["Cancel", "", null, 1, {}]) {
    expect(() => host.setProp(button, "role", invalid)).toThrow(
      new TypeError("SwiftUI: button 'role' must be undefined, \"cancel\", \"close\", \"confirm\" or \"destructive\""))
  }
  for (const kind of ["checkbox", "slider", "label", "symbolLabel", "list"]) {
    expect(() => host.setProp(host.createElement(kind), "role", "cancel")).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})

test("press dispatches once per press with any role, and history redraws the committed role without listeners", async () => {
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
  // The role changes after each press; step 3 returns to no role.
  const roles = [undefined, "destructive", "cancel", undefined] as const
  const styles = [undefined, "glassProminent", "glass", undefined] as const
  let updates = 0
  const Confirm = component({ name: "Confirm", model: Schema.Number, message: Schema.Literal("Press") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => h.stack.children(h.button.prop("title", `Step ${step}`).prop("role", roles[step]).prop("buttonStyle", styles[step]).on("press", "Press"))
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Confirm, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "button")![0]
  const settle = async (title: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.text !== title; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = () => {
    const button = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    const display: Record<string, string> = { kind: button.kind, text: button.text, ...button.props }
    return display
  }
  try {
    // An undefined role is the empty wire, which the native side reads as Apple's nil role.
    expect(nodes.get(live)!.props).toEqual({ role: "", buttonStyle: "" })
    history.capture(root, 0)
    for (const [step, role] of roles.entries()) {
      if (step === 0) continue
      presses.get(live)!()
      await settle(`Step ${step}`)
      expect([step, updates, nodes.get(live)!.props.role]).toEqual([step, step, role ?? ""])
      expect(nodes.get(live)!.props.buttonStyle).toBe(styles[step] ?? "")
      history.capture(root, step)
    }
    expect([...nodes.values()].filter(fake => fake.kind === "button").length).toBe(1)
    const before = { listeners: presses.size, updates, live: structuredClone(nodes.get(live)) }

    history.show(1)
    expect(drawn()).toEqual({ kind: "button", text: "Step 1", role: "destructive", buttonStyle: "glassProminent" })
    history.show(2)
    expect(drawn()).toEqual({ kind: "button", text: "Step 2", role: "cancel", buttonStyle: "glass" })
    // A no-role drawing writes no role, like a fresh default button.
    history.show(0)
    expect(drawn()).toEqual({ kind: "button", text: "Step 0" })
    // Drawings install no listeners and dispatch nothing.
    expect({ listeners: presses.size, updates, live: nodes.get(live) }).toEqual(before)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
