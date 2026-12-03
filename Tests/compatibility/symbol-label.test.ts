import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function symbolLabelProps(h: Elements["Tags"]) {
  h.symbolLabel.prop("title", "Inbox").prop("systemImage", "tray.and.arrow.down.fill")
    .prop("accessibilityHint", "Shows new mail").prop("style", { textStyle: "headline", foreground: "secondary", padding: 2 })
  // @ts-expect-error The plain label keeps its text-only API.
  h.label.prop("systemImage", "folder")
  // @ts-expect-error The plain label's text is `value`, not `title`.
  h.label.prop("title", "Inbox")
  // @ts-expect-error A symbol label's text is `title`.
  h.symbolLabel.prop("value", "Inbox")
  // @ts-expect-error Only SF Symbol names; no asset images.
  h.symbolLabel.prop("image", "Logo")
  // @ts-expect-error No tint on a label.
  h.symbolLabel.prop("style", { tint: "accent" })
  // @ts-expect-error No custom title or icon views.
  h.symbolLabel.children("Inbox")
  // @ts-expect-error A label has no events.
  h.symbolLabel.on("press", () => undefined)
}
void symbolLabelProps

function fixture() {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  return { host, writes }
}

test("symbol label forwards verbatim titles and SF Symbol names, and clears with the string sentinel", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolLabel")
  for (const [key, value] of [["title", "完了 50%"], ["systemImage", "0.circle"], ["systemImage", "square.and.arrow.up.fill"],
    ["systemImage", undefined], ["title", undefined], ["style", { textStyle: "caption", foreground: "accent" }],
    ["accessibilityHint", "Opens"], ["accessibilityIdentifier", "inbox"]] as const) host.setProp(node, key, value)
  expect(writes.splice(0)).toEqual([["title", "完了 50%"], ["systemImage", "0.circle"], ["systemImage", "square.and.arrow.up.fill"],
    ["systemImage", ""], ["title", ""], ["style", JSON.stringify({ textStyle: "caption", foreground: "accent" })],
    ["accessibilityHint", "Opens"], ["accessibilityIdentifier", "inbox"]])
  for (const invalid of [3, null, true, {}]) expect(() => host.setProp(node, "systemImage", invalid)).toThrow(TypeError)
  expect(() => host.setProp(node, "title", 3)).toThrow(TypeError)
  expect(() => host.setProp(node, "style", { tint: "accent" })).toThrow("style.tint")
  for (const key of ["value", "checked", "focused", "accessibilityLabel", "props"]) {
    expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
  }
  expect(() => host.setEvents(node, { press: () => undefined }, () => false, {})).toThrow("unsupported 'press' event")
  expect(() => host.insertBefore(node, host.createText("Inbox"), undefined)).toThrow("cannot contain children")
  expect(writes).toEqual([])
})

test("the plain label keeps its text-only props and styles", () => {
  const { host, writes } = fixture()
  const label = host.createElement("label")
  host.setProp(label, "value", "Inbox")
  host.setProp(label, "style", { textStyle: "title", foreground: "primary" })
  expect(writes.splice(0)).toEqual([["value", "Inbox"], ["style", JSON.stringify({ textStyle: "title", foreground: "primary" })]])
  for (const key of ["systemImage", "title"]) expect(() => host.setProp(label, key, "folder")).toThrow("unsupported property")
  // Text styles stay limited to the two label kinds.
  expect(() => host.setProp(host.createElement("button"), "style", { textStyle: "title" })).toThrow("style.textStyle")
})

test("history redraws committed symbol labels while find and the live label follow the current state", async () => {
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
        (key === "label" || key === "text") && ["button", "checkbox", "progress", "symbolLabel", "label", "text"].includes(kind) && text === query
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  const states = [
    { title: "Inbox", systemImage: "tray", style: { textStyle: "headline" } as const },
    { title: "Archive", systemImage: "archivebox.fill" },
    { title: "Trash", systemImage: "trash" }
  ]
  let updates = 0
  const Mail = component({ name: "Mail", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => {
      const { title, systemImage, style } = states[step] as { title: string; systemImage: string; style?: { textStyle: "headline" } }
      return h.stack.children(
        h.symbolLabel.prop("title", title).prop("systemImage", systemImage).prop("style", style)
          .prop("labelStyle", step === 1 ? "iconOnly" : undefined),
        h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  // DevTools mounts with a recording log; without one, instances have no numbers to report.
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Mail, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const lives = [...nodes].filter(([, fake]) => fake.kind === "symbolLabel")
  expect(lives.length).toBe(1)
  const live = lives[0]![0]
  const settle = async (title: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.text !== title; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = (): Record<string, string> => {
    const label = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    return { kind: label.kind, text: label.text, ...label.props }
  }
  const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
  try {
    history.capture(root, 0)
    press!(); await settle("Archive")
    history.capture(root, 1)
    press!(); await settle("Trash")
    // Ordinary updates reuse the one native label; the cleared style is sent as the sentinel.
    expect(nodes.get(live)).toMatchObject({ text: "Trash", props: { systemImage: "trash", style: "" } })
    expect([...nodes.values()].filter(fake => fake.kind === "symbolLabel").length).toBe(1)
    const before = { listened: listened.length, updates, live: structuredClone(nodes.get(live)) }

    expect(history.show(1).skipped).toEqual([])
    expect(drawn()).toEqual({ kind: "symbolLabel", text: "Archive", systemImage: "archivebox.fill", labelStyle: "iconOnly" })
    history.show(0)
    expect(drawn()).toEqual({ kind: "symbolLabel", text: "Inbox", systemImage: "tray", style: JSON.stringify({ textStyle: "headline" }) })

    // Drawing installs no listeners, dispatches nothing and leaves the live label alone.
    expect({ listened: listened.length, updates, live: nodes.get(live) }).toEqual(before)
    expect([find("label=Trash"), find("text=Trash"), find("symbolLabel")]).toEqual([["symbolLabel"], ["symbolLabel"], ["symbolLabel"]])
    expect([find("text=Archive"), find("label=Inbox"), find("text=trash")]).toEqual([[], [], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
