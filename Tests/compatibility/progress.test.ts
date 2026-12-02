import { expect, test } from "bun:test"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as MessageLog from "@effect/ui/MessageLog"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function progressProps(h: Elements["Tags"]) {
  h.progress.prop("value", 0.5).prop("total", 2).prop("title", "Copying").prop("accessibilityHint", "Copies photos")
  h.progress.prop("value", undefined).prop("style", { padding: 4, maxWidth: "fill" })
  // @ts-expect-error The total is a number; omit the prop for SwiftUI's default of 1.
  h.progress.prop("total", undefined)
  // @ts-expect-error Progress is display-only.
  h.progress.on("change", () => undefined)
  // @ts-expect-error Progress has no focus or keyboard shortcut.
  h.progress.prop("focused", true)
  // @ts-expect-error Box styles only; tint is not part of this binding.
  h.progress.prop("style", { tint: "accent" })
  // @ts-expect-error Progress has no children.
  h.progress.children("50%")
}
void progressProps

type Write = [kind: string, key: string, value: string]

// Each step's expected writes are derived from the table below, not read back from the host.
const steps: ReadonlyArray<{ title?: string; value?: number; total?: number; writes: Write[] }> = [
  { title: "Preparing", writes: [] },
  { title: "Copying", value: 1, total: 4, writes: [["progress", "title", "Copying"], ["progress", "value", "1"], ["progress", "total", "4"]] },
  { title: "Copying", value: 3, total: 4, writes: [["progress", "value", "3"]] },
  // Passed through unchanged: SwiftUI pins a value above total, so the patch order of value and total cannot fail.
  { title: "Copying", value: 6, total: 4, writes: [["progress", "value", "6"]] },
  { value: 6, total: 0.5, writes: [["progress", "title", ""], ["progress", "total", "0.5"]] },
  { total: 0.5, writes: [["progress", "value", ""]] },
  // Same progress props again: the controlled value is re-applied by the renderer but not re-sent.
  { total: 0.5, writes: [] },
  { writes: [["progress", "total", "1"]] }
]

test("one native ProgressView follows indeterminate, value/total and title transitions without remounting", async () => {
  let created = 0
  const handle = (): NativeNode => Object.create(null)
  const kinds = new WeakMap<NativeNode, string>()
  const writes: Write[] = [], removed: string[] = []
  let press: (() => void) | undefined
  const bridge: Bridge = {
    __suRoot: handle(),
    __suCreate(kind) {
      const node = handle()
      kinds.set(node, kind)
      if (kind === "progress") created++
      return node
    },
    __suSet(node, key, value) { if (kinds.get(node) === "progress") writes.push([kinds.get(node)!, key, value]) },
    __suInsert() {},
    __suRemove(node) { removed.push(kinds.get(node) ?? "?") },
    __suListen(node, callback) { if (kinds.get(node) === "button") press = callback ? () => callback() : undefined }
  }
  const Job = component({ name: "Job", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => {
      const { title, value, total } = steps[step]!
      let progress = h.progress
      if (title !== undefined) progress = progress.prop("title", title)
      progress = progress.prop("value", value)
      if (total !== undefined) progress = progress.prop("total", total)
      return h.stack.children(progress, h.button.prop("title", `Step ${step}`).on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  await Effect.runPromise(Effect.gen(function*() { yield* mount(bridge, Job, {}) }).pipe(Scope.provide(scope)))
  const settle = async (count: number) => {
    for (let i = 0; i < 50 && writes.length < count; i++) await new Promise(resolve => setTimeout(resolve, 1))
    await new Promise(resolve => setTimeout(resolve, 5))
  }
  try {
    // The first render sets title and the indeterminate value; total is omitted.
    expect(writes.splice(0)).toEqual([["progress", "title", "Preparing"], ["progress", "value", ""]])
    for (const [index, step] of steps.entries()) {
      if (index === 0) continue
      press!()
      await settle(step.writes.length)
      expect([index, writes.splice(0)]).toEqual([index, step.writes])
    }
    expect(created).toBe(1)
    expect(removed).toEqual([])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("bridge writes are validated per prop and use string sentinels for SwiftUI defaults", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const node = host.createElement("progress")
  for (const [key, value] of [["value", 0], ["value", -0], ["value", 1e21], ["value", undefined],
    ["total", 1e-7], ["total", undefined], ["title", "Uploading"], ["title", undefined],
    ["accessibilityHint", "Uploads 3 files"], ["accessibilityHint", undefined]] as const) host.setProp(node, key, value)
  // -0 encodes as "0", the value already sent.
  expect(writes.splice(0)).toEqual([["value", "0"], ["value", "1e+21"], ["value", ""], ["total", "1e-7"], ["total", "1"],
    ["title", "Uploading"], ["title", ""], ["accessibilityHint", "Uploads 3 files"], ["accessibilityHint", ""]])
  for (const invalid of [-1, -Number.MIN_VALUE, NaN, Infinity, "0.5", null, true, 1n]) {
    expect(() => host.setProp(node, "value", invalid)).toThrow(TypeError)
  }
  for (const invalid of [0, -0, -1, NaN, Infinity, "1", null]) {
    expect(() => host.setProp(node, "total", invalid)).toThrow(TypeError)
  }
  expect(() => host.setProp(node, "title", 3)).toThrow(TypeError)
  for (const key of ["checked", "focused", "keyboardShortcut", "accessibilityLabel", "props"]) {
    expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
  }
  expect(() => host.setEvents(node, { change: () => undefined }, () => false, {})).toThrow("unsupported 'change' event")
  expect(() => host.insertBefore(node, host.createText("50%"), undefined)).toThrow("cannot contain children")
  expect(writes).toEqual([])
})

test("history redraws committed progress states while find and the live control follow the current state", async () => {
  type Fake = { kind: string; text: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const listened: string[] = []
  let press: (() => void) | undefined, preview: NativeNode | null = null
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
      listened.push(nodes.get(node)!.kind)
      if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined
    },
    // Mirrors NativeInspector's title match for the kinds it compares by text.
    __suDevToolsMatch(node, key, query) {
      const { kind, text } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind :
        (key === "label" || key === "text") && ["button", "checkbox", "progress", "label", "text"].includes(kind) && text === query
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  const states = [{ title: "Preparing" }, { title: "Copying", value: 3, total: 4 }, { title: "Verifying", total: 4 }]
  let updates = 0
  const Job = component({ name: "Job", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => {
      const { title, value, total } = states[step] as { title: string; value?: number; total?: number }
      let progress = h.progress.prop("title", title).prop("value", value)
      if (total !== undefined) progress = progress.prop("total", total)
      return h.stack.children(progress, h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  // DevTools mounts with a recording log; without one, instances have no numbers to report.
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Job, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "progress")![0]
  const settle = async (title: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.text !== title; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = (): Record<string, string> => {
    const progress = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    return { kind: progress.kind, text: progress.text, ...progress.props }
  }
  const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
  try {
    history.capture(root, 0)
    press!(); await settle("Copying")
    history.capture(root, 1)
    press!(); await settle("Verifying")
    expect(nodes.get(live)).toMatchObject({ text: "Verifying", props: { value: "", total: "4" } })
    const before = { listened: listened.length, updates, live: structuredClone(nodes.get(live)) }

    // The live control is indeterminate with total 4; history #1 is determinate 3 of 4.
    expect(history.show(1).skipped).toEqual([])
    expect(drawn()).toEqual({ kind: "progress", text: "Copying", value: "3", total: "4" })
    // The live control has a total of 4 but no value; history #0 had neither.
    history.show(0)
    expect(drawn()).toEqual({ kind: "progress", text: "Preparing", value: "", total: "1" })

    // Drawing installs no listeners, dispatches nothing and leaves the live control alone.
    expect({ listened: listened.length, updates, live: nodes.get(live) }).toEqual(before)
    // Find reads the live tree only: the drawn titles do not match.
    expect([find("label=Verifying"), find("text=Verifying"), find("progress")]).toEqual([["progress"], ["progress"], ["progress"]])
    expect([find("label=Copying"), find("text=Preparing")]).toEqual([[], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
