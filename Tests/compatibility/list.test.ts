import { expect, test } from "bun:test"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Command from "@effect/ui/Command"
import * as MessageLog from "@effect/ui/MessageLog"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function listProps(h: Elements["Tags"]) {
  // @ts-expect-error This initializer has no label. Use groupBox for an empty title.
  h.untitledGroupBox.prop("title", "")
  h.list.prop("style", { padding: 4, maxHeight: "fill" }).children(h.label.key("a").prop("value", "A"), "B")
  // @ts-expect-error Only a read-only text label exposes lineLimit, not its list.
  h.list.prop("lineLimit", 2)
  // @ts-expect-error Only the optional Int overload is exposed.
  h.label.prop("lineLimit", { lower: 1, upper: 3 })
  // @ts-expect-error Spacing between text lines is not spacing between stack children.
  h.stack.prop("lineSpacing", 4)
  // @ts-expect-error Supply points as a number, not a CSS length.
  h.label.prop("lineSpacing", "4px")
  // @ts-expect-error Scale is a fraction, not a percentage string.
  h.label.prop("minimumScaleFactor", "50%")
  // @ts-expect-error Single-line input does not bind this text modifier.
  h.textField.prop("minimumScaleFactor", 0.5)
  // @ts-expect-error Tightening takes a boolean, not a tracking amount.
  h.label.prop("allowsTightening", 0)
  // @ts-expect-error Only read-only text labels expose tightening.
  h.row.prop("allowsTightening", false)
  // @ts-expect-error Only read-only labels bind the modifier, not containers.
  h.list.prop("truncationMode", "head")
  // @ts-expect-error The stock case for the beginning is head, not start.
  h.label.prop("truncationMode", "start")
  // @ts-expect-error Text alignment is semantic, not a physical edge or frame alignment.
  h.label.prop("multilineTextAlignment", "left")
  // @ts-expect-error The renderer exposes this modifier only on read-only labels.
  h.textEditor.prop("multilineTextAlignment", "leading")
  // @ts-expect-error List(content:) has no follow-bottom behavior; that is h.scroll.
  h.list.prop("followBottom", true)
  // @ts-expect-error A List lays out rows itself; spacing is a stack or row field.
  h.list.prop("style", { spacing: 4 })
  // @ts-expect-error No selection binding in this slice.
  h.list.prop("selection", "a")
  // @ts-expect-error The list is not an accessibility element for its rows.
  h.list.prop("accessibilityHint", "Rows")
  // @ts-expect-error The list sends no events.
  h.list.on("change", () => undefined)
  h.list.children(h.section.key("s").prop("title", "Today").children(h.label.key("a").prop("value", "A"), "B"))
  // @ts-expect-error The header is verbatim text, not a number.
  h.section.prop("title", 3)
  // @ts-expect-error A section is not a box: style would reach each row.
  h.section.prop("style", { padding: 4 })
  // @ts-expect-error SwiftUI passes an identifier on a Section to each of its rows.
  h.section.prop("accessibilityIdentifier", "today")
  // @ts-expect-error No collapsing in this slice.
  h.section.prop("isExpanded", true)
  // @ts-expect-error No footer in this slice.
  h.section.prop("footer", "2 items")
  // @ts-expect-error The section sends no events.
  h.section.on("change", () => undefined)
  h.list.children(h.sectionWithFooter.key("f").prop("title", "Today").prop("footer", "").children(h.label.prop("value", "A")))
  // @ts-expect-error h.section has no footer; use h.sectionWithFooter, whose footer is fixed for its lifetime.
  h.section.prop("footer", "2 items")
  // @ts-expect-error The footer is verbatim text: omit it with h.section, not with undefined.
  h.sectionWithFooter.prop("footer", undefined)
  // @ts-expect-error A section is not a box.
  h.sectionWithFooter.prop("style", { padding: 4 })
  // @ts-expect-error SwiftUI passes an identifier on a Section to each of its rows.
  h.sectionWithFooter.prop("accessibilityIdentifier", "today")
}
void listProps

type Row = readonly [id: string, title: string]
// Each step's rows are the expected native rows, in order. Expected identities are derived from the ids.
const steps: ReadonlyArray<ReadonlyArray<Row>> = [
  [["a", "Alpha"], ["b", "Beta"]],
  // Insert in the middle.
  [["a", "Alpha"], ["c", "Gamma"], ["b", "Beta"]],
  // Remove the first row.
  [["c", "Gamma"], ["b", "Beta"]],
  // Keyed update: rename one row and swap the order. Both rows keep their native nodes.
  [["b", "Beta 2"], ["c", "Gamma"]],
  // Append after a removal of every old row.
  [["d", "Delta"]],
  // Empty list.
  []
]

test("one native list takes Effect-owned rows: insert, remove and keyed updates keep row identity", async () => {
  type Fake = { kind: string; text: string; children: NativeNode[]; parent?: NativeNode }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, children: [] })
    return node
  }
  const removed: NativeNode[] = []
  let press: (() => void) | undefined
  const detach = (node: NativeNode) => {
    const fake = nodes.get(node)!
    if (fake.parent) {
      const siblings = nodes.get(fake.parent)!.children
      siblings.splice(siblings.indexOf(node), 1)
      delete fake.parent
    }
  }
  const root = make("root", "")
  const Rows = component({ name: "Rows", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => h.stack.children(
      h.list.children(steps[step]!.map(([id, title]) => h.label.key(id).prop("value", title))),
      h.button.prop("title", "Next").on("press", "Next")
    )
  })
  const scope = Scope.makeUnsafe()
  await Effect.runPromise(Effect.gen(function*() {
    yield* mount({
      __suRoot: root,
      __suCreate: make,
      __suSet(node, key, value) { if (key === "value" || key === "title") nodes.get(node)!.text = value },
      __suInsert(parent, node, before) {
        detach(node)
        const siblings = nodes.get(parent)!.children
        siblings.splice(before ? siblings.indexOf(before) : siblings.length, 0, node)
        nodes.get(node)!.parent = parent
      },
      __suRemove(node) { removed.push(node); detach(node) },
      __suListen(node, callback) { if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined }
    }, Rows, {})
  }).pipe(Scope.provide(scope)))
  const lists = () => [...nodes].filter(([, fake]) => fake.kind === "list")
  const list = lists()[0]![0]
  const rows = () => nodes.get(list)!.children.map(node => ({ node, ...nodes.get(node)! }))
  const byId = new Map<string, NativeNode>()
  const settle = async (expected: ReadonlyArray<Row>) => {
    const same = () => JSON.stringify(rows().map(row => row.text)) === JSON.stringify(expected.map(([, title]) => title))
    for (let i = 0; i < 50 && !same(); i++) await new Promise(resolve => setTimeout(resolve, 1))
    await new Promise(resolve => setTimeout(resolve, 5))
  }
  try {
    for (const [index, expected] of steps.entries()) {
      if (index > 0) press!()
      await settle(expected)
      const actual = rows()
      expect([index, actual.map(row => [row.kind, row.text])]).toEqual([index, expected.map(([, title]) => ["label", title])])
      for (const [position, [id]] of expected.entries()) {
        const known = byId.get(id)
        // A key seen before must still be the same native row; a new key must be a new node.
        if (known) expect([index, id, actual[position]!.node === known]).toEqual([index, id, true])
        else {
          expect([index, id, [...byId.values()].includes(actual[position]!.node)]).toEqual([index, id, false])
          byId.set(id, actual[position]!.node)
        }
      }
    }
    // One list for the whole run. Exactly the rows whose keys left were removed, once each.
    expect(lists().length).toBe(1)
    expect(nodes.get(list)!.parent).toBe(nodes.get(root)!.children[0])
    expect(removed.map(node => [...byId].find(([, n]) => n === node)?.[0]).sort()).toEqual(["a", "b", "c", "d"])
    expect(byId.size).toBe(4)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("list accepts rows and box styles only", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const inserts: NativeNode[] = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert(_, node) { inserts.push(node) }, __suRemove() {}, __suListen() {}
  })
  const list = host.createElement("list")
  const label = host.createElement("label"), text = host.createText("Plain row"), nested = host.createElement("list")
  for (const child of [label, text, nested]) host.insertBefore(list, child, undefined)
  expect(inserts).toEqual([label, text, nested])
  expect([host.nextOf(label), host.nextOf(text), host.parentOf(nested)]).toEqual([text, nested, list])
  host.setProp(list, "style", { padding: 2, fill: "accent" })
  host.setProp(list, "accessibilityIdentifier", "rows")
  expect(writes.splice(0)).toEqual([["style", '{"padding":2,"fill":"accent"}'], ["accessibilityIdentifier", "rows"]])
  for (const key of ["followBottom", "selection", "accessibilityHint", "value", "title"]) {
    expect(() => host.setProp(list, key, undefined)).toThrow("unsupported property")
  }
  for (const style of [{ spacing: 4 }, { alignment: "leading" }, { tint: "accent" }]) {
    expect(() => host.setProp(list, "style", style)).toThrow(TypeError)
  }
  expect(() => host.setEvents(list, { change: () => undefined }, () => false, {})).toThrow("unsupported 'change' event")
  expect(() => host.insertBefore(label, host.createText("x"), undefined)).toThrow("cannot contain children")
  expect(writes).toEqual([])
})

type Fake = { kind: string; text: string; props: Record<string, string>; children: NativeNode[]; parent?: NativeNode }
function fakeBridge() {
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string, text: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, text, props: {}, children: [] })
    return node
  }
  const detach = (node: NativeNode) => {
    const fake = nodes.get(node)!
    if (!fake.parent) return
    const siblings = nodes.get(fake.parent)!.children
    siblings.splice(siblings.indexOf(node), 1)
    delete fake.parent
  }
  const removed: NativeNode[] = [], listened: string[] = []
  const control: { press: (() => void) | undefined; preview: NativeNode | null } = { press: undefined, preview: null }
  const bridge: Bridge & InspectionBridge = {
    __suRoot: make("root", ""),
    __suCreate: make,
    __suSet(node, key, value) {
      const fake = nodes.get(node)!
      if (key === "value" || key === "title") fake.text = value
      else fake.props[key] = value
    },
    __suInsert(parent, node, before) {
      // Mirrors the Swift runtime: the footer is part of a sectionWithFooter's structure before it is placed.
      if (nodes.get(node)!.kind === "sectionWithFooter" && !("footer" in nodes.get(node)!.props)) throw new Error("footer before insertion")
      detach(node)
      const siblings = nodes.get(parent)!.children
      siblings.splice(before ? siblings.indexOf(before) : siblings.length, 0, node)
      nodes.get(node)!.parent = parent
    },
    __suRemove(node) { removed.push(node); detach(node) },
    __suListen(node, callback) {
      listened.push(nodes.get(node)!.kind)
      if (nodes.get(node)!.kind === "button") control.press = callback ? () => callback() : undefined
    },
    // Mirrors NativeInspector's text match: a section's header, and a footed section's header or footer.
    __suDevToolsMatch(node, key, query) {
      const { kind, text, props } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind :
        (key === "label" || key === "text") && (["button", "label", "section", "groupBox", "text"].includes(kind) && text === query ||
          kind === "sectionWithFooter" && (text === query || props.footer === query))
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { control.preview = node; return true }
  }
  return { nodes, bridge, removed, listened, control }
}

test("navigation retains the mounted draft across model navigation and a native Back proposal", async () => {
  const { nodes, bridge, control } = fakeBridge()
  const callbacks = new Map<NativeNode, NonNullable<Parameters<Bridge["__suListen"]>[1]>>()
  const listen = bridge.__suListen
  bridge.__suListen = (node, callback) => {
    if (callback) callbacks.set(node, callback); else callbacks.delete(node)
    listen(node, callback)
  }
  const Draft = component({ name: "Draft", model: Schema.String, message: Schema.String }).make({
    init: () => "", update: (_, text) => text,
    view: (h, draft) => h.textField.prop("value", draft).on("change", text => text)
  })
  const backs: string[][] = []
  const App = component({ name: "Routes", model: Schema.Array(Schema.String), message: Schema.Array(Schema.String) }).make({
    init: () => [], update: (_, path) => path,
    view: (h, path) => h.stack.children(
      h.navigationStack.prop("path", path).on("back", rest => { backs.push([...rest]); return rest }).children(
        Draft(h, { key: "root" }), ...path.map(id => h.label.key(id).prop("value", id))),
      h.button.on("press", () => path.length ? [] : ["café", "🧭"]))
  })
  const scope = Scope.makeUnsafe()
  try {
    await Effect.runPromise(mount(bridge, App, {}).pipe(Scope.provide(scope)))
    const [stack, entry] = [...nodes].find(([, v]) => v.kind === "navigationStack")!
    const field = entry.children[0]!
    const check = (path: string[]) => {
      expect(JSON.parse(entry.props.path!)).toEqual(path)
      expect(entry.children[0]).toBe(field)
      expect(entry.children.slice(1).map(node => nodes.get(node)!.text)).toEqual(path)
    }
    nodes.get(field)!.text = "unsent draft"
    callbacks.get(field)!("unsent draft")
    await Bun.sleep(0)
    control.press!(); await Bun.sleep(0)
    check(["café", "🧭"])
    const firstDetail = entry.children[1]!
    expect(backs).toEqual([])
    callbacks.get(stack)!(["café"]); await Bun.sleep(0)
    check(["café"])
    expect(entry.children[1]).toBe(firstDetail)
    control.press!(); await Bun.sleep(0)
    check([])
    expect(backs).toEqual([["café"]])
    expect(nodes.get(field)!.text).toBe("unsent draft")
    const host = makeHost(bridge), probe = host.createElement("navigationStack")
    for (const bad of ["route", [1], [""], ["x", "x"], ["e\u0301"], ["\ud800"], Array(1)]) {
      expect(() => host.setProp(probe, "path", bad)).toThrow(TypeError)
    }
    host.setProp(probe, "path", undefined)
    expect(nodes.get(probe)!.props.path).toBe("[]")
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test("tab switches retain keyed routes and drafts; removing a tab releases only its scope, once", async () => {
  const { nodes, bridge } = fakeBridge()
  const callbacks = new Map<NativeNode, NonNullable<Parameters<Bridge["__suListen"]>[1]>>()
  bridge.__suListen = (node, cb) => { if (cb) callbacks.set(node, cb); else callbacks.delete(node) }
  const selected: string[] = [], acquired: string[] = [], released: string[] = []
  const HoldTab = Command.make("HoldTab", { args: { id: Schema.String } }, ({ id }) => Effect.scoped(Effect.gen(function*() {
    yield* Effect.acquireRelease(Effect.sync(() => acquired.push(id)), () => Effect.sync(() => released.push(id)))
    return yield* Effect.never
  })))
  const Page = component({ name: "TabPage", props: Schema.Struct({ id: Schema.String }), model: Schema.String, message: Schema.String }).make({
    init: $ => $.set("").run(HoldTab.make({ id: $.props.id })), update: (_, text) => text,
    view: (h, draft) => h.navigationStack.prop("path", draft ? [h.props.id + "/detail"] : []).children(
      h.textField.key("draft").prop("value", draft).on("change", text => text),
      ...(draft ? [h.label.key("detail").prop("value", draft)] : []))
  })
  const tabs = [{ id: "a", title: "First" }, { id: "b", title: "Second", systemImage: "map" }]
  const App = component({ name: "Tabs", model: Schema.Struct({ selection: Schema.String, removed: Schema.Boolean }), message: Schema.String }).make({
    init: () => ({ selection: "a", removed: false }),
    update: ({ model }, msg) => msg === "ClosedSecond" ? { selection: "a", removed: true } : { ...model, selection: msg },
    view: (h, model) => {
      const items = model.removed ? tabs.slice(0, 1) : tabs
      return h.stack.children(h.tabView.prop("tabs", items).prop("selection", model.selection)
        .on("select", id => { selected.push(id); return id }).children(items.map(({ id }) => Page(h, { key: id, props: { id } }))),
        h.button.on("press", "a"), h.button.on("press", "ClosedSecond"))
    }
  })
  const scope = Scope.makeUnsafe()
  try {
    await Effect.runPromise(mount(bridge, App, {}).pipe(Scope.provide(scope)))
    const [view, state] = [...nodes].find(([, n]) => n.kind === "tabView")!
    const [first, second] = state.children, [a, b] = state.children.map(node => nodes.get(node)!)
    const [modelSwitch, close] = nodes.get(state.parent!)!.children.slice(1)
    async function send(node: NativeNode, data?: string) { callbacks.get(node)!(data); await Bun.sleep(0) }
    expect(JSON.parse(state.props.tabs!)).toEqual(tabs)
    await send(a!.children[0]!, "unsent A")
    await send(view, "b")
    expect(state.props.selection).toBe("b")
    await send(b!.children[0]!, "unsent B")
    await send(modelSwitch!)
    expect(state.props.selection).toBe("a")
    expect(selected).toEqual(["b"])
    expect(state.children[0]).toBe(first); expect(state.children[1]).toBe(second)
    expect([a!, b!].map(page => [JSON.parse(page.props.path!), nodes.get(page.children[1]!)!.text]))
      .toEqual([[["a/detail"], "unsent A"], [["b/detail"], "unsent B"]])
    expect([...acquired].sort()).toEqual(["a", "b"]); expect(released).toEqual([])
    await send(view, "b")
    await send(close!)
    expect(state.children).toHaveLength(1); expect(state.children[0]).toBe(first)
    expect(state.props.selection).toBe("a"); expect(selected).toEqual(["b", "b"])
    expect(released).toEqual(["b"])
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
  expect(released).toEqual(["b", "a"])
})

test("read-only label replays committed text, line limit, truncation and alignment separately from the live row", async () => {
  const { nodes, bridge, control } = fakeBridge(), host = makeHost(bridge)
  const probe = host.createElement("label")
  host.setProp(probe, "lineLimit", Number.MAX_SAFE_INTEGER)
  for (const invalid of [0, -1, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1, "2", { lower: 1, upper: 3 }]) {
    expect(() => host.setProp(probe, "lineLimit", invalid)).toThrow(TypeError)
  }
  expect(nodes.get(probe)!.props.lineLimit).toBe("9007199254740991")
  for (const invalid of [-0.25, Infinity, NaN, "0", null]) {
    expect(() => host.setProp(probe, "lineSpacing", invalid)).toThrow(TypeError)
  }
  for (const invalid of [-Number.EPSILON, 1 + Number.EPSILON, NaN, Infinity, "0.5", null]) {
    expect(() => host.setProp(probe, "minimumScaleFactor", invalid)).toThrow(TypeError)
  }
  for (const invalid of ["false", 0, null]) expect(() => host.setProp(probe, "allowsTightening", invalid)).toThrow(TypeError)
  for (const invalid of ["Heavy", 800, "toString", null]) expect(() => host.setProp(probe, "fontWeight", invalid)).toThrow(TypeError)
  for (const invalid of ["", "start", "Head", null, 1]) {
    expect(() => host.setProp(probe, "truncationMode", invalid)).toThrow(TypeError)
  }
  for (const invalid of ["", "left", "bottomTrailing", null, 1]) {
    expect(() => host.setProp(probe, "multilineTextAlignment", invalid)).toThrow(TypeError)
  }
  for (const kind of ["labeledContent", "symbolLabel", "textField", "row"]) {
    expect(() => host.setProp(host.createElement(kind), "lineLimit", 1)).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "lineSpacing", 0)).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "minimumScaleFactor", 1)).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "allowsTightening", false)).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "truncationMode", "tail")).toThrow("unsupported property")
    expect(() => host.setProp(host.createElement(kind), "multilineTextAlignment", "center")).toThrow("unsupported property")
  }
  expect(() => host.setProp(host.createText("raw"), "lineLimit", 1)).toThrow("unsupported property")
  const limits = [1, null, undefined] as const
  const spacing = [undefined, 2.75, 0, undefined] as const
  const factors = [1, 0, undefined, 0.8] as const
  const tightening = [true, false, undefined, true] as const
  const bold = [false, true, undefined, false] as const
  const weights = ["light", "heavy", undefined, "semibold"] as const
  const cases = ["uppercase", undefined, "lowercase", undefined] as const
  const modes = ["head", "middle", "tail", undefined] as const
  const alignments = ["trailing", "leading", "center", undefined] as const
  const Row = component({ name: "Row", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0, update: ({ model }) => model + 1,
    view: (h, i) => h.list.children(h.label.prop("value", `**Row ${i}**\nSecond line`).prop("lineLimit", limits[i])
      .prop("truncationMode", modes[i]).prop("multilineTextAlignment", alignments[i]).prop("lineSpacing", spacing[i])
      .prop("minimumScaleFactor", factors[i]).prop("allowsTightening", tightening[i]).prop("bold", bold[i])
      .prop("fontWeight", weights[i]).prop("textCase", cases[i]).prop("italic", tightening[i]).prop("monospaced", bold[i]),
      h.button.prop("title", "Next").on("press", "Next"))
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Row, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const row = (parent: NativeNode) => nodes.get(nodes.get(nodes.get(parent)!.children[0]!)!.children[0]!)!
    const live = row(bridge.__suRoot)
    for (const [i, wire] of ["1", "null", "", ""].entries()) {
      if (i) { control.press!(); await Bun.sleep(0) }
      expect([live.text, live.props.lineLimit]).toEqual([`**Row ${i}**\nSecond line`, wire])
      expect(live.props.truncationMode).toBe(modes[i] ?? "")
      expect(live.props.multilineTextAlignment).toBe(alignments[i] ?? "")
      expect(live.props.lineSpacing ?? "").toBe(String(spacing[i] ?? ""))
      expect(live.props.minimumScaleFactor).toBe(String(factors[i] ?? ""))
      expect(live.props.allowsTightening).toBe(String(tightening[i] ?? ""))
      expect(live.props.bold).toBe(String(bold[i] ?? ""))
      expect([live.props.fontWeight, live.props.textCase, live.props.italic, live.props.monospaced]).toEqual([
        weights[i] ?? "", cases[i] ?? "", String(tightening[i] ?? ""), String(bold[i] ?? "")])
      history.capture(root, i)
    }
    for (const [i, wire] of ["1", "null", undefined, undefined].entries()) {
      expect(history.show(i).skipped).toEqual([])
      const old = row(control.preview!)
      expect(old).not.toBe(live)
      expect(old.text).toBe(`**Row ${i}**\nSecond line`)
      expect(old.props).toEqual({ ...(wire !== undefined && { lineLimit: wire }), ...(modes[i] && { truncationMode: modes[i] }),
        ...(alignments[i] && { multilineTextAlignment: alignments[i] }), ...(spacing[i] !== undefined && { lineSpacing: String(spacing[i]) }),
        ...(factors[i] !== undefined && { minimumScaleFactor: String(factors[i]) }),
        ...(tightening[i] !== undefined && { allowsTightening: String(tightening[i]) }),
        ...(weights[i] !== undefined && { fontWeight: weights[i] }), ...(cases[i] !== undefined && { textCase: cases[i] }),
        ...(tightening[i] !== undefined && { italic: String(tightening[i]) }),
        ...(bold[i] !== undefined && { bold: String(bold[i]), monospaced: String(bold[i]) }) })
    }
    expect([live.text, live.props.lineLimit, live.props.truncationMode]).toEqual(["**Row 3**\nSecond line", "", ""])
    expect(live.props.multilineTextAlignment).toBe("")
    expect(live.props.lineSpacing).toBe("")
    expect(live.props.minimumScaleFactor).toBe("0.8")
    expect(live.props.allowsTightening).toBe("true")
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test("zIndex writes and detached history keep Effect's declaration order", async () => {
  const { nodes, bridge, control, listened } = fakeBridge()
  const levels = [undefined, 1.5, -2.5, undefined]
  const Layers = component({ name: "Layers", model: Schema.Number, message: Schema.Literal("ClickedNext") }).make({
    init: () => 0, update: ({ model }) => model + 1,
    view: (h, step) => {
      const level = levels[step]
      return h.zStack.children(h.rectangle.key("bar").prop("style", level === undefined ? undefined : { zIndex: level }),
        h.button.key("next").prop("title", String(step)).on("press", "ClickedNext"))
    }
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Layers, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const live = nodes.get(nodes.get(bridge.__suRoot)!.children[0]!)!, [bar, next] = live.children
    for (const [i, level] of levels.entries()) {
      if (i) control.press!()
      for (let n = 0; n < 50 && nodes.get(next!)!.text !== String(i); n++) await Bun.sleep(1)
      expect(nodes.get(next!)!.text).toBe(String(i))
      expect(live.children[0]).toBe(bar); expect(live.children[1]).toBe(next)
      expect(JSON.parse(nodes.get(bar!)!.props.style || "{}")).toEqual(level === undefined ? {} : { zIndex: level })
      history.capture(root, i)
    }
    const listeners = listened.length
    for (const [i, level] of levels.entries()) {
      expect(history.show(i).skipped).toEqual([])
      const copy = nodes.get(nodes.get(control.preview!)!.children[0]!)!
      expect(copy.children.map(n => nodes.get(n)!.kind)).toEqual(["rectangle", "button"])
      expect(copy.children[0]).not.toBe(bar); expect(copy.children[1]).not.toBe(next)
      expect(JSON.parse(nodes.get(copy.children[0]!)!.props.style || "{}")).toEqual(level === undefined ? {} : { zIndex: level })
      expect(nodes.get(copy.children[1]!)!.text).toBe(String(i))
    }
    history.resume()
    expect(listened).toHaveLength(listeners)
    expect(nodes.get(bar!)!.props.style).toBe("")
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test("zStack history keeps the old back-to-front order and alignment without moving live children", async () => {
  const { nodes, bridge, control, listened } = fakeBridge()
  const Layers = component({ name: "Layers", model: Schema.Boolean, message: Schema.Literal("ClickedSwap") }).make({
    init: () => false, update: ({ model }) => !model,
    view: (h, swapped) => {
      const label = h.label.key("badge").prop("value", "Badge"), button = h.button.key("swap").prop("title", "Swap").on("press", "ClickedSwap")
      return h.zStack.prop("style", { alignment: swapped ? "bottomTrailing" : "topLeading" }).children(swapped ? [button, label] : [label, button])
    }
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Layers, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const live = nodes.get(nodes.get(bridge.__suRoot)!.children[0]!)!, [badge, swap] = live.children
    history.capture(root, 0)
    control.press!()
    for (let i = 0; i < 50 && live.children[0] !== swap; i++) await Bun.sleep(1)
    expect(live.children[0]).toBe(swap); expect(live.children[1]).toBe(badge)
    const listeners = listened.length
    expect(history.show(0).skipped).toEqual([])
    const copy = nodes.get(nodes.get(control.preview!)!.children[0]!)!
    expect([copy.kind, JSON.parse(copy.props.style!), copy.children.map(n => nodes.get(n)!.text)])
      .toEqual(["zStack", { alignment: "topLeading" }, ["Badge", "Swap"]])
    expect(copy.children[0]).not.toBe(badge); expect(copy.children[1]).not.toBe(swap)
    expect(listened).toHaveLength(listeners)
    history.resume()
    expect(JSON.parse(live.props.style!)).toEqual({ alignment: "bottomTrailing" })
    expect(live.children[0]).toBe(swap); expect(live.children[1]).toBe(badge)
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test("sheet content and presentation follow the Effect model; only a native dismissal notifies it", async () => {
  const { bridge, nodes } = fakeBridge()
  const callbacks = new Map<string, NonNullable<Parameters<Bridge["__suListen"]>[1]>>()
  bridge.__suListen = (node, callback) => {
    const kind = nodes.get(node)!.kind
    if (callback) callbacks.set(kind, callback); else callbacks.delete(kind)
  }
  const App = component({ name: "Edit", model: Schema.Struct({ open: Schema.Boolean, closes: Schema.Number }),
    message: Schema.Literals(["ClickedToggle", "DismissedEditor"]) }).make({
    init: () => ({ open: false, closes: 0 }),
    update: ({ model }, msg) => msg === "ClickedToggle" ? { ...model, open: !model.open } : { open: false, closes: model.closes + 1 },
    view: (h, m) => h.zStack.children(h.button.on("press", "ClickedToggle"),
      h.sheet.prop("isPresented", m.open).prop("presentationDetents", m.open ? ["medium", "large"] : undefined)
        .on("dismissed", "DismissedEditor").children(`Dismissed ${m.closes}`))
  })
  const scope = Scope.makeUnsafe()
  try {
    await Effect.runPromise(mount(bridge, App, {}).pipe(Scope.provide(scope)))
    const sheet = [...nodes.values()].find(entry => entry.kind === "sheet")!, child = sheet.children[0]!
    const check = (open: boolean, count: number) => {
      expect(sheet.props.presentationDetents).toBe(open ? '["large","medium"]' : "")
      expect([sheet.props.isPresented, sheet.children[0] === child, nodes.get(child)!.text])
        .toEqual([String(open), true, `Dismissed ${count}`])
    }
    const fire = async (kind: string) => { callbacks.get(kind)!(); await Bun.sleep(0) }
    check(false, 0)
    await fire("button"); check(true, 0)
    await fire("button"); check(false, 0)
    await fire("sheet"); check(false, 1)
    await fire("button"); check(true, 1)
    await fire("sheet"); check(false, 2)
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
  expect(callbacks.size).toBe(0)
})

test("DisclosureGroup keeps the child's model when closed and paints only the committed history", async () => {
  const { nodes, bridge, listened, control } = fakeBridge()
  const listen = bridge.__suListen
  let request: Parameters<Bridge["__suListen"]>[1] = null
  bridge.__suListen = (node, callback) => {
    if (nodes.get(node)!.kind === "disclosureGroup") request = callback
    listen(node, callback)
  }
  const Count = component({ name: "Count", model: Schema.Number, message: Schema.Literal("ClickedIncrement") }).make({
    init: () => 0, update: ({ model }) => model + 1,
    view: (h, count) => h.button.prop("title", String(count)).on("press", "ClickedIncrement")
  })
  const App = component({ name: "Details", model: Schema.Struct({ open: Schema.Boolean, requests: Schema.Number }), message: Schema.Boolean }).make({
    init: () => ({ open: false, requests: 0 }),
    update: ({ model }, proposed) => ({ open: model.requests > 0 && proposed, requests: model.requests + 1 }),
    view: (h, model) => h.disclosureGroup.prop("isExpanded", model.open).prop("title", `**%@** ${model.requests}`)
      .on("change", open => open).children(Count(h, { key: "count" }))
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, App, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const history = visualHistory(bridge), root = liveRoot(mounted)!
    const group = nodes.get(nodes.get(bridge.__suRoot)!.children[0]!)!, child = group.children[0]!
    const propose = async (value: boolean, n: number, accepted: boolean) => {
      request!(value)
      for (let i = 0; i < 50 && group.text !== `**%@** ${n}`; i++) await Bun.sleep(1)
      expect([group.text, group.props.isExpanded]).toEqual([`**%@** ${n}`, String(accepted)])
      expect(group.children[0]).toBe(child)
    }
    await propose(true, 1, false)
    await propose(true, 2, true)
    control.press!()
    for (let i = 0; i < 50 && nodes.get(child)!.text !== "1"; i++) await Bun.sleep(1)
    expect(nodes.get(child)!.text).toBe("1")
    history.capture(root, 2)
    await propose(false, 3, false)
    history.capture(root, 3)
    await propose(true, 4, true)
    const listeners = listened.length
    for (const seq of [3, 2]) {
      expect(history.show(seq).skipped).toEqual([])
      const drawing = nodes.get(nodes.get(control.preview!)!.children[0]!)!
      expect([drawing.kind, drawing.text, drawing.props.isExpanded]).toEqual(["disclosureGroup", `**%@** ${seq}`, String(seq === 2)])
      expect(drawing.children.map(n => nodes.get(n)!.text)).toEqual(seq === 2 ? ["1"] : [])
      expect(drawing.children).not.toContain(child)
    }
    history.resume()
    expect(listened).toHaveLength(listeners)
    expect([group.props.isExpanded, nodes.get(child)!.text]).toEqual(["true", "1"])
    control.press!()
    for (let i = 0; i < 50 && nodes.get(child)!.text !== "2"; i++) await Bun.sleep(1)
    expect(nodes.get(child)!.text).toBe("2")
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test("a button retains its press handler across label changes and redraws its committed children", async () => {
  const { bridge, nodes, listened, control } = fakeBridge()
  const App = component({ name: "Action", model: Schema.Number, message: Schema.Literal("ClickedAction") }).make({
    init: () => 0, update: ({ model }) => model + 1,
    view: (h, n) => h.button.prop("title", `Fallback ${n}`).on("press", "ClickedAction").children(
      n % 2 === 0 && h.row.children(h.symbolImage.prop("systemName", "star"), `Star ${n}`))
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, App, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const parent = nodes.get(bridge.__suRoot)!, button = parent.children[0]!, live = nodes.get(button)!
    for (const n of [0, 1, 2]) {
      if (n) control.press!()
      for (let i = 0; i < 50 && live.text !== `Fallback ${n}`; i++) await Bun.sleep(1)
      expect(parent.children[0]).toBe(button)
      expect(live.text).toBe(`Fallback ${n}`)
      expect(live.children).toHaveLength(n % 2 === 0 ? 1 : 0)
      history.capture(root, n)
    }
    const count = listened.length
    for (const n of [1, 0]) {
      expect(history.show(n).skipped).toEqual([])
      const copy = nodes.get(nodes.get(control.preview!)!.children[0]!)!
      expect([copy.kind, copy.text]).toEqual(["button", `Fallback ${n}`])
      if (n === 1) expect(copy.children).toEqual([])
      else {
        const row = nodes.get(copy.children[0]!)!
        expect(row.kind).toBe("row")
        expect(row.children.map(child => { const c = nodes.get(child)!; return [c.kind, c.props.systemName || c.text] }))
          .toEqual([["symbolImage", "star"], ["text", "Star 0"]])
      }
    }
    expect(listened).toHaveLength(count)
    expect(live.text).toBe("Fallback 2")
  } finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
})

test.each(["groupBox", "untitledGroupBox"] as const)("%s keeps its children and replays the original label form", async kind => {
  const { nodes, bridge, listened, control } = fakeBridge()
  if (kind === "untitledGroupBox") {
    const host = makeHost(bridge)
    expect(() => host.setProp(host.createElement(kind), "title", "")).toThrow("unsupported property")
  }
  const Card = component({ name: "Card", model: Schema.Boolean, message: Schema.Literal("Edit") }).make({
    init: () => false, update: ({ model }) => !model,
    view: (h, edited) => (kind === "groupBox" ? h.groupBox.prop("title", edited ? "" : "**Draft** %@") : h.untitledGroupBox).prop("disabled", edited).children(
      h.button.key("edit").prop("title", "Edit").on("press", "Edit"), edited ? "Published" : "Pending")
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Card, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const live = nodes.get(bridge.__suRoot)!.children[0]!, box = nodes.get(live)!
    const [button, text] = box.children
    expect(findNative(root, bridge, "text=**Draft** %@").matches.map(match => match.tag)).toEqual(kind === "groupBox" ? ["groupBox"] : [])
    history.capture(root, 0)
    control.press!()
    for (let i = 0; i < 50 && nodes.get(text!)!.text !== "Published"; i++) await new Promise(resolve => setTimeout(resolve, 1))
    expect(box.kind).toBe(kind)
    expect(box.text).toBe("")
    expect(box.props.disabled).toBe("true")
    expect(nodes.get(text!)!.text).toBe("Published")
    expect(box.children[0]).toBe(button)
    expect(box.children[1]).toBe(text)
    const listeners = listened.length
    expect(history.show(0).skipped).toEqual([])
    const old = nodes.get(nodes.get(control.preview!)!.children[0]!)!
    expect([old.kind, old.text, old.children.map(child => nodes.get(child)!.text)])
      .toEqual([kind, kind === "groupBox" ? "**Draft** %@" : "", ["Edit", "Pending"]])
    expect(old.children[0]).not.toBe(button)
    expect(listened).toHaveLength(listeners)
    history.resume()
    expect(nodes.get(bridge.__suRoot)!.children[0]).toBe(live)
    expect([box.text, nodes.get(text!)!.text]).toEqual(["", "Published"])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("form keeps its keyed editors and draws history with placeholders, not edit buffers", async () => {
  const { nodes, bridge, listened, control } = fakeBridge()
  const Draft = component({ name: "Draft", model: Schema.Boolean, message: Schema.Literal("Next") }).make({
    init: () => false, update: () => true,
    view: (h, edited) => h.form.prop("disabled", edited).children(
      h.sectionWithFooter.prop("title", edited ? "Final" : "Draft").prop("footer", "Local only").children(
        h.textField.key("subject").prop("value", "Private subject"), h.textEditor.key("body").prop("value", "Private body")),
      h.section.prop("title", "Actions").children(h.button.prop("title", "Next").on("press", "Next")),
      edited ? "Saved" : "Editing")
  })
  const scope = Scope.makeUnsafe()
  try {
    const mounted = await Effect.runPromise(mount(bridge, Draft, {}).pipe(
      Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
    const root = liveRoot(mounted)!, history = visualHistory(bridge)
    const child = (node: NativeNode, index: number) => nodes.get(node)!.children[index]!
    const form = child(bridge.__suRoot, 0), section = child(form, 0)
    const [field, editor] = nodes.get(section)!.children
    history.capture(root, 0)
    control.press!()
    for (let i = 0; i < 50 && nodes.get(section)!.text !== "Final"; i++) await new Promise(resolve => setTimeout(resolve, 1))
    expect(nodes.get(section)!.text).toBe("Final")
    expect(nodes.get(form)!.props.disabled).toBe("true")
    const listeners = listened.length
    expect(history.show(0).skipped.length).toBeGreaterThan(0)
    const drawing = child(control.preview!, 0), old = child(drawing, 0)
    expect([nodes.get(drawing)!.kind, nodes.get(old)!.text, nodes.get(old)!.props.footer, nodes.get(child(drawing, 2))!.text])
      .toEqual(["form", "Draft", "Local only", "Editing"])
    expect(nodes.get(old)!.children.map(node => [nodes.get(node)!.kind, nodes.get(node)!.text])).toEqual([
      ["label", "[textField not painted]"], ["label", "[textEditor not painted]"]])
    expect(listened.length).toBe(listeners)
    history.resume()
    expect(child(bridge.__suRoot, 0)).toBe(form)
    expect(child(form, 0)).toBe(section)
    expect(child(section, 0)).toBe(field)
    expect(child(section, 1)).toBe(editor)
    expect(nodes.get(child(form, 2))!.text).toBe("Saved")
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

type Group = readonly [id: string, title: string, rows: ReadonlyArray<string>]
// Expected sections per step: [key, header, row keys]. A row's text is its key, so only identity can tell rows apart.
const groups: ReadonlyArray<ReadonlyArray<Group>> = [
  [["today", "Today", ["a", "b"]], ["later", "Later", ["c"]]],
  // Header change only: no row or section may be created or removed.
  [["today", "Due today", ["a", "b"]], ["later", "Later", ["c"]]],
  // Header to the empty string, which SwiftUI draws as an empty header; rows stay.
  [["today", "", ["a", "b"]], ["later", "Later", ["c"]]],
  // A row moves between sections in the same render as a header change: a new row node in the new section.
  [["today", "Today", ["a"]], ["later", "Soon", ["b", "c"]]],
  // Insert a section before the others.
  [["now", "Now", ["d"]], ["today", "Today", ["a"]], ["later", "Soon", ["b", "c"]]],
  // Remove a section with its rows.
  [["now", "Now", ["d"]], ["later", "Soon", ["b", "c"]]]
]

test("list sections take a verbatim header; changing it keeps the section and every row node", async () => {
  const { nodes, bridge, removed, control } = fakeBridge()
  const Sections = component({ name: "Sections", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => h.stack.children(
      h.list.children(groups[step]!.map(([id, title, rows]) =>
        h.section.key(id).prop("title", title).children(rows.map(row => h.label.key(row).prop("value", row))))),
      h.button.prop("title", "Next").on("press", "Next")
    )
  })
  const scope = Scope.makeUnsafe()
  await Effect.runPromise(Effect.gen(function*() { yield* mount(bridge, Sections, {}) }).pipe(Scope.provide(scope)))
  const list = [...nodes].find(([, fake]) => fake.kind === "list")![0]
  const shape = () => nodes.get(list)!.children.map(section => {
    const fake = nodes.get(section)!
    return [fake.kind, fake.text, fake.children.map(row => nodes.get(row)!.text)]
  })
  const expected = (step: number) => groups[step]!.map(([, title, rows]) => ["section", title, [...rows]])
  const sectionNodes = new Map<string, NativeNode>(), rowNodes = new Map<string, NativeNode>()
  try {
    for (const step of groups.keys()) {
      if (step > 0) control.press!()
      for (let i = 0; i < 50 && JSON.stringify(shape()) !== JSON.stringify(expected(step)); i++) {
        await new Promise(resolve => setTimeout(resolve, 1))
      }
      await new Promise(resolve => setTimeout(resolve, 5))
      expect([step, shape()]).toEqual([step, expected(step)])
      const removedBefore = removed.length
      for (const [index, [id, , rows]] of groups[step]!.entries()) {
        const section = nodes.get(list)!.children[index]!
        if (!sectionNodes.has(id)) sectionNodes.set(id, section)
        expect([step, id, sectionNodes.get(id) === section]).toEqual([step, id, true])
        for (const [position, row] of rows.entries()) {
          const node = nodes.get(section)!.children[position]!
          // Row keys are scoped to their section. The same key in another section is another row node.
          const key = `${id}/${row}`
          if (!rowNodes.has(key)) {
            expect([step, key, [...rowNodes.values()].includes(node)]).toEqual([step, key, false])
            rowNodes.set(key, node)
          }
          expect([step, key, rowNodes.get(key) === node]).toEqual([step, key, true])
        }
      }
      if (step === 1 || step === 2) expect([step, removed.length]).toEqual([step, removedBefore])
    }
    // Exactly the departed nodes were removed: today/b (moved), and the "today" section, which took today/a with it.
    const name = (node: NativeNode) =>
      [...sectionNodes].find(([, n]) => n === node)?.[0] ?? [...rowNodes].find(([, n]) => n === node)?.[0]
    expect(removed.map(name).sort()).toEqual(["today", "today/b"])
    expect(nodes.get(rowNodes.get("today/a")!)!.parent).toBe(sectionNodes.get("today"))
    expect(nodes.get(sectionNodes.get("today")!)!.parent).toBeUndefined()
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("a section belongs directly in a list and takes only a verbatim title", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const list = host.createElement("list"), section = host.createElement("section")
  host.insertBefore(list, section, undefined)
  const row = host.createElement("label"), text = host.createText("Plain row")
  host.insertBefore(section, row, undefined)
  host.insertBefore(section, text, undefined)
  expect([host.parentOf(row), host.nextOf(row)]).toEqual([section, text])
  for (const title of ["Today", "**not markdown** %@", ""]) host.setProp(section, "title", title)
  host.setProp(section, "title", undefined)
  expect(writes.splice(0)).toEqual([["title", "Today"], ["title", "**not markdown** %@"], ["title", ""], ["title", ""]])
  expect(() => host.setProp(section, "title", 3)).toThrow(TypeError)
  for (const key of ["style", "accessibilityIdentifier", "accessibilityHint", "footer", "isExpanded", "value"]) {
    expect(() => host.setProp(section, key, undefined)).toThrow(/unsupported property|style/)
  }
  expect(() => host.setEvents(section, { change: () => undefined }, () => false, {})).toThrow("unsupported 'change' event")
  for (const parent of [host.createElement("stack"), host.createElement("scroll"), host.createElement("section"), host.createElement("custom:Card")]) {
    expect(() => host.insertBefore(parent, host.createElement("section"), undefined)).toThrow("must be a direct child of <list>")
  }
  expect(writes).toEqual([])
})

test("history draws a detached section with its committed header while find follows the live one", async () => {
  const { nodes, bridge, listened, control } = fakeBridge()
  const titles = ["Today", "Due today"]
  let updates = 0
  const Sections = component({ name: "Sections", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => h.stack.children(
      h.list.children(h.section.key("s").prop("title", titles[step]!).children(h.label.key("a").prop("value", "Alpha"), "Beta")),
      h.button.prop("title", "Next").on("press", "Next")
    )
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Sections, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "section")![0]
  const tree = (node: NativeNode): unknown => {
    const { kind, text, children } = nodes.get(node)!
    return children.length ? [kind, text, children.map(tree)] : [kind, text]
  }
  const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
  try {
    history.capture(root, 0)
    control.press!()
    for (let i = 0; i < 50 && nodes.get(live)!.text !== "Due today"; i++) await new Promise(resolve => setTimeout(resolve, 1))
    const before = { listened: listened.length, updates, live: tree(live) }
    expect(before.live).toEqual(["section", "Due today", [["label", "Alpha"], ["text", "Beta"]]])

    expect(history.show(0).skipped).toEqual([])
    // The preview wrapper is a detached stack around the committed root stack.
    const drawing = control.preview!
    expect(nodes.get(drawing)!.parent).toBeUndefined()
    expect(tree(drawing)).toEqual(["stack", "", [["stack", "", [
      ["list", "", [["section", "Today", [["label", "Alpha"], ["text", "Beta"]]]]], ["button", "Next"]]]]])
    const drawnSection = nodes.get(nodes.get(nodes.get(drawing)!.children[0]!)!.children[0]!)!.children[0]!
    expect(drawnSection).not.toBe(live)

    // Drawing installs no listeners, dispatches nothing and leaves the live section alone.
    expect({ listened: listened.length, updates, live: tree(live) }).toEqual(before)
    expect([find("text=Due today"), find("label=Due today"), find("section")]).toEqual([["section"], ["section"], ["section"]])
    expect(find("text=Today")).toEqual([])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

type Footed = { title: string; footer: string; rows: ReadonlyArray<string> }
// One footed section ("f") beside a plain one ("p"). Expected values are written out per step, not read from the host.
const footedSteps: ReadonlyArray<Footed> = [
  { title: "Today", footer: "2 items", rows: ["a", "b"] },
  // Header only.
  { title: "Due today", footer: "2 items", rows: ["a", "b"] },
  // Footer only.
  { title: "Due today", footer: "2 open", rows: ["a", "b"] },
  // Empty footer text is still a footer: it is written as "" and the section keeps its structure.
  { title: "Due today", footer: "", rows: ["a", "b"] },
  // Both at once, back from empty.
  { title: "", footer: "Nothing due", rows: ["a", "b"] },
  // A row insert in the same render as a footer change.
  { title: "", footer: "3 items", rows: ["a", "c", "b"] }
]

test("a footed section keeps the section and its rows across header and footer writes; empty is not missing", async () => {
  const { nodes, bridge, removed, control } = fakeBridge()
  const Footed = component({ name: "Footed", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => {
      const { title, footer, rows } = footedSteps[step]!
      return h.stack.children(
        h.list.children(
          h.sectionWithFooter.key("f").prop("title", title).prop("footer", footer)
            .children(rows.map(row => h.label.key(row).prop("value", row))),
          h.section.key("p").prop("title", "Plain").children(h.label.key("z").prop("value", "z"))
        ),
        h.button.prop("title", "Next").on("press", "Next")
      )
    }
  })
  const scope = Scope.makeUnsafe()
  await Effect.runPromise(Effect.gen(function*() { yield* mount(bridge, Footed, {}) }).pipe(Scope.provide(scope)))
  const list = [...nodes].find(([, fake]) => fake.kind === "list")![0]
  const [footed, plain] = nodes.get(list)!.children
  const shape = () => {
    const fake = nodes.get(footed!)!
    return { kind: fake.kind, title: fake.text, footer: fake.props.footer, rows: fake.children.map(row => nodes.get(row)!.text) }
  }
  const rowNodes = new Map<string, NativeNode>()
  try {
    for (const [step, { title, footer, rows }] of footedSteps.entries()) {
      if (step > 0) control.press!()
      const want = { kind: "sectionWithFooter", title, footer, rows: [...rows] }
      for (let i = 0; i < 50 && JSON.stringify(shape()) !== JSON.stringify(want); i++) await new Promise(resolve => setTimeout(resolve, 1))
      await new Promise(resolve => setTimeout(resolve, 5))
      expect([step, shape()]).toEqual([step, want])
      expect([step, nodes.get(list)!.children]).toEqual([step, [footed, plain]])
      for (const [position, row] of rows.entries()) {
        const node = nodes.get(footed!)!.children[position]!
        if (!rowNodes.has(row)) {
          expect([step, row, [...rowNodes.values()].includes(node)]).toEqual([step, row, false])
          rowNodes.set(row, node)
        }
        expect([step, row, rowNodes.get(row) === node]).toEqual([step, row, true])
      }
      expect([step, removed.length]).toEqual([step, 0])
    }
    // A plain section never receives a footer write: missing, not "".
    expect(Object.hasOwn(nodes.get(plain!)!.props, "footer")).toBe(false)
    expect(nodes.get(plain!)!.kind).toBe("section")
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("a footed section needs its footer before insertion and cannot drop it", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const list = host.createElement("list"), footed = host.createElement("sectionWithFooter")
  expect(() => host.insertBefore(list, footed, undefined)).toThrow("needs its 'footer' before insertion")
  expect(host.parentOf(footed)).toBeUndefined()
  for (const invalid of [undefined, null, 3, false]) expect(() => host.setProp(footed, "footer", invalid)).toThrow(TypeError)
  expect(() => host.insertBefore(list, footed, undefined)).toThrow("needs its 'footer' before insertion")
  host.setProp(footed, "footer", "")
  host.insertBefore(list, footed, undefined)
  host.insertBefore(footed, host.createText("row"), undefined)
  host.setProp(footed, "title", "Today")
  host.setProp(footed, "footer", "**3** %@")
  expect(() => host.setProp(footed, "footer", undefined)).toThrow(TypeError)
  expect(writes.splice(0)).toEqual([["footer", ""], ["title", "Today"], ["footer", "**3** %@"]])
  for (const key of ["style", "accessibilityIdentifier", "accessibilityHint", "value"]) {
    expect(() => host.setProp(footed, key, undefined)).toThrow(/unsupported property/)
  }
  expect(() => host.setProp(host.createElement("section"), "footer", "x")).toThrow("unsupported property 'footer' on <section>")
  const elsewhere = host.createElement("sectionWithFooter")
  host.setProp(elsewhere, "footer", "x")
  expect(() => host.insertBefore(host.createElement("stack"), elsewhere, undefined)).toThrow("<sectionWithFooter> must be a direct child of <list>")
  expect(writes).toEqual([["footer", "x"]])
})

test("history draws a detached footed section with its committed header and footer", async () => {
  const { nodes, bridge, listened, control } = fakeBridge()
  const states = [["Today", "2 items"], ["Due today", ""]] as const
  let updates = 0
  const Footed = component({ name: "Footed", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => h.stack.children(
      h.list.children(h.sectionWithFooter.key("f").prop("title", states[step]![0]).prop("footer", states[step]![1])
        .children(h.label.key("a").prop("value", "Alpha"))),
      h.button.prop("title", "Next").on("press", "Next")
    )
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Footed, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "sectionWithFooter")![0]
  const footedOf = (drawing: NativeNode) => nodes.get(nodes.get(nodes.get(drawing)!.children[0]!)!.children[0]!)!.children[0]!
  const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
  try {
    history.capture(root, 0)
    expect([find("text=2 items"), find("label=Today")]).toEqual([["sectionWithFooter"], ["sectionWithFooter"]])
    control.press!()
    for (let i = 0; i < 50 && nodes.get(live)!.text !== "Due today"; i++) await new Promise(resolve => setTimeout(resolve, 1))
    history.capture(root, 1)
    const before = { listened: listened.length, updates, live: structuredClone(nodes.get(live)!.props), text: nodes.get(live)!.text }
    expect(before.live).toEqual({ footer: "" })

    expect(history.show(0).skipped).toEqual([])
    const first = footedOf(control.preview!)
    expect(nodes.get(control.preview!)!.parent).toBeUndefined()
    expect(first).not.toBe(live)
    expect([nodes.get(first)!.kind, nodes.get(first)!.text, nodes.get(first)!.props, nodes.get(first)!.children.map(n => nodes.get(n)!.text)])
      .toEqual(["sectionWithFooter", "Today", { footer: "2 items" }, ["Alpha"]])
    // The empty committed footer is drawn as a present, empty footer.
    history.show(1)
    expect(nodes.get(footedOf(control.preview!))!.props).toEqual({ footer: "" })

    expect({ listened: listened.length, updates, live: nodes.get(live)!.props, text: nodes.get(live)!.text }).toEqual(before)
    expect([find("text=Due today"), find("sectionWithFooter")]).toEqual([["sectionWithFooter"], ["sectionWithFooter"]])
    expect([find("text=Today"), find("text=2 items")]).toEqual([[], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
