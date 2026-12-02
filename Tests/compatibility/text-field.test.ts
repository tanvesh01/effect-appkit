import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode, type SubmitLabel } from "effect-swiftui"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"

function fieldTypes(h: (Elements & { Msg: string })["Tags"]) {
  h.textField.prop("placeholder", undefined).prop("value", "").on("change", (value: string) => value)
  // @ts-expect-error Focus takes a boolean request, not a native field identifier.
  h.secureField.prop("focused", "password")
  // @ts-expect-error The label is a semantic choice, not custom text.
  h.textField.prop("submitLabel", "Continue shopping")
  // @ts-expect-error Only textField exposes the label.
  h.textEditor.prop("submitLabel", "done")
  // @ts-expect-error The field edits a string, not a formatted number.
  h.textField.prop("value", 3)
  h.textField.on("submit", (value: string) => value)
  // @ts-expect-error The label modifier is not part of the secure binding.
  h.secureField.prop("submitLabel", "done")
  // @ts-expect-error Submit carries the full string, not a key code.
  h.textField.on("submit", (value: number) => value)
  // @ts-expect-error The multiline editor has no placeholder.
  h.textEditor.prop("placeholder", "Draft")
}
void fieldTypes

test.each(["textField", "secureField"] as const)("%s keeps accepted edits, restores rejected edits, and omits its buffer from history", async kind => {
  type Entry = { kind: string; text: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Entry>()
  const create = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const listeners = new Map<NativeNode, NonNullable<Parameters<Bridge["__suListen"]>[1]>>()
  let preview: NativeNode | null = null
  const bridge: Bridge & InspectionBridge = {
    __suRoot: create("root", ""), __suCreate: create,
    __suSet(node, key, value) { nodes.get(node)!.props[key] = value },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) }, __suRemove() {},
    __suListen(node, cb) { if (cb) listeners.set(node, cb); else listeners.delete(node) },
    __suDevToolsMatch: () => true, __suDevToolsObserve() {}, __suDevToolsPreview(node) { preview = node; return true }
  }
  const messages: string[] = []
  const Field = component({ name: "Field", model: Schema.String, message: Schema.String }).make({
    init: () => "seed",
    update: ({ model }, edit) => { messages.push(edit); return edit.includes("!") || edit.startsWith("submit:") ? model : edit },
    view: (h, value) => (kind === "textField" ? h.textField.prop("submitLabel", value === "seed" ? "search" : undefined) : h.secureField)
      .prop("focused", value === "seed")
      .prop("value", value).prop("placeholder", value === "seed" ? "**Draft** %@" : "New prompt")
      .on("change", (edit: string) => edit).on("submit", (text: string) => `submit:${text}`)
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Field, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const [live, field] = [...nodes].find(([, entry]) => entry.kind === kind)!
    expect(field.props).toEqual({ focused: "true", placeholder: "**Draft** %@", value: "seed", ...(kind === "textField" && { submitLabel: "search" }) })
    const accepted = " e\u0301🧪 "
    const edit = async (value: string) => {
      field.props.value = value // The native binding changes before the event reaches the host.
      listeners.get(live)!(value)
      await Bun.sleep(0)
    }
    await edit(accepted)
    expect(field.props).toEqual({ focused: "false", placeholder: "New prompt", value: accepted, ...(kind === "textField" && { submitLabel: "" }) })
    await edit("no!")
    expect(field.props.value).toBe(accepted)
    history.capture(root, 2)
    expect(history.show(2).skipped).toHaveLength(1)
    const drawing = nodes.get(nodes.get(preview!)!.children[0]!)!
    expect(drawing).toEqual({ kind: "label", text: `[${kind} not painted]`, props: {}, children: [] })
    expect([...listeners.keys()]).toEqual([live])
    expect([...nodes.values()].filter(entry => entry.kind === kind)).toHaveLength(1)
    expect(findNative(root, bridge, `text=${accepted}`).total).toBe(0)
    const found = findNative(root, bridge, kind)
    expect(found.total).toBe(1)
    expect(JSON.stringify(found)).not.toContain(accepted)
    expect(() => listeners.get(live)!(42)).toThrow("invalid change payload")
    expect(messages).toEqual([accepted, "no!"])
    listeners.get(live)!(field.props.value, "submit")
    await Bun.sleep(0)
    expect(messages).toEqual([accepted, "no!", `submit:${accepted}`])
    expect(field.props.value).toBe(accepted)
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }

  const host = makeHost(bridge), field = host.createElement(kind)
  expect(() => host.setProp(field, "focused", "true")).toThrow(TypeError)
  host.setProp(field, "focused", undefined)
  expect(nodes.get(field)!.props.focused).toBe("false")
  if (kind === "secureField") {
    expect(() => host.setProp(field, "submitLabel", "done")).toThrow("unsupported property")
    const invalid = { value: "dummy-diagnostic-marker" }
    expect(() => host.setProp(field, "value", invalid)).toThrow(new TypeError("SwiftUI: 'value' must be a string"))
    return
  }
  for (const label of ["continue", "done", "go", "join", "next", "return", "route", "search", "send"] satisfies SubmitLabel[]) {
    host.setProp(field, "submitLabel", label)
    expect(nodes.get(field)!.props.submitLabel).toBe(label)
  }
  for (const label of ["", "Search", "automatic", null, true]) expect(() => host.setProp(field, "submitLabel", label)).toThrow(TypeError)
  expect(() => host.setProp(host.createElement("textEditor"), "submitLabel", "return")).toThrow("unsupported property")
  for (const key of ["value", "placeholder"]) expect(() => host.setProp(field, key, false)).toThrow(TypeError)
  for (const key of ["axis", "title"]) expect(() => host.setProp(field, key, "x")).toThrow("unsupported property")
  const events: unknown[] = []
  host.setEvents(field, { submit() {} }, (event, _, value) => { events.push([event, value]); return true }, {})
  listeners.get(field)!("typing")
  listeners.get(field)!("typing", "submit")
  expect(events).toEqual([["submit", "typing"]])
  expect(() => host.setProp(host.createElement("textEditor"), "placeholder", "x")).toThrow("unsupported property")
})
