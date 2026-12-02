import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, type ImageResizable, type SymbolForegroundStyles, type SymbolRenderingMode, makeHost, mount, type NativeNode } from "effect-swiftui"
import { findNative, type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function symbolImageProps(h: Elements["Tags"]) {
  h.symbolImage.prop("systemName", "star.fill").prop("accessibilityLabel", "Favorite")
    .prop("accessibilityHint", "Marked by you").prop("style", { textStyle: "title", foreground: "accent", padding: 2 })
  // @ts-expect-error Apple's parameter is systemName; systemImage belongs to Label.
  h.symbolImage.prop("systemImage", "star")
  // @ts-expect-error No asset catalog or URL images.
  h.symbolImage.prop("name", "Logo")
  h.symbolImage.prop("variableValue", 0.5).prop("variableValue", undefined)
  h.symbolImage.prop("resizable", {}).prop("resizable", { capInsets: { top: 2, trailing: 1 }, resizingMode: "tile" })
    .prop("resizable", undefined)
  // @ts-expect-error Apple's modes are stretch and tile.
  h.symbolImage.prop("resizable", { resizingMode: "fit" })
  // @ts-expect-error Insets use leading/trailing, not left/right.
  h.symbolImage.prop("resizable", { capInsets: { left: 2 } })
  // @ts-expect-error The modifier takes its arguments, not a boolean.
  h.symbolImage.prop("resizable", true)
  // @ts-expect-error resizable is an Image modifier; Label has no resizable image.
  h.symbolLabel.prop("resizable", {})
  h.symbolImage.prop("symbolRenderingMode", "hierarchical").prop("symbolRenderingMode", undefined)
  h.symbolImage.prop("foregroundStyles", ["accent", { light: "#FFCC00", dark: "#FFD60A" }])
    .prop("foregroundStyles", ["primary", "secondary", "accent"]).prop("foregroundStyles", undefined)
  // @ts-expect-error Palette rendering comes from foregroundStyles; there is no "palette" mode literal.
  h.symbolImage.prop("symbolRenderingMode", "palette")
  // The public type stays exactly Apple's three single-style modes.
  const exactModes: [SymbolRenderingMode] extends ["monochrome" | "hierarchical" | "multicolor"]
    ? ["monochrome" | "hierarchical" | "multicolor"] extends [SymbolRenderingMode] ? true : false : false = true
  void exactModes
  // @ts-expect-error Apple's overloads take two or three styles; one is style.foreground.
  h.symbolImage.prop("foregroundStyles", ["accent"])
  // @ts-expect-error At most three levels.
  h.symbolImage.prop("foregroundStyles", ["accent", "primary", "secondary", "accent"])
  // @ts-expect-error Styles are style roles or light/dark pairs, not CSS colors.
  h.symbolImage.prop("foregroundStyles", ["red", "blue"])
  // @ts-expect-error Bound on symbolImage only.
  h.symbolLabel.prop("foregroundStyles", ["accent", "primary"])
  // @ts-expect-error Bitmap interpolation is not bound for vector symbol images.
  h.symbolImage.prop("interpolation", "none")
  // @ts-expect-error The Image overload is bound on symbolImage only.
  h.symbolLabel.prop("symbolRenderingMode", "multicolor")
  // @ts-expect-error A variable value is a number, not a string or a percentage.
  h.symbolImage.prop("variableValue", "50%")
  // @ts-expect-error An image has no title.
  h.symbolImage.prop("title", "Star")
  // @ts-expect-error No tint.
  h.symbolImage.prop("style", { tint: "accent" })
  // @ts-expect-error A leaf.
  h.symbolImage.children("Star")
  // @ts-expect-error No events.
  h.symbolImage.on("press", () => undefined)
  // @ts-expect-error The label's symbol prop stays systemImage.
  h.symbolLabel.prop("systemName", "star")
}
void symbolImageProps

function fixture() {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  return { host, writes }
}

test("symbol image forwards names, accessibility and text styles verbatim and clears with the string sentinel", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolImage")
  const style = { textStyle: "caption", foreground: { light: "#112233", dark: "#DDEEFF" } } as const
  for (const [key, value] of [["systemName", "star.fill"], ["accessibilityLabel", "お気に入り"], ["accessibilityHint", "Marked"],
    ["style", style], ["systemName", undefined], ["accessibilityLabel", undefined], ["accessibilityHint", undefined]] as const) {
    host.setProp(node, key, value)
  }
  expect(writes.splice(0)).toEqual([["systemName", "star.fill"], ["accessibilityLabel", "お気に入り"], ["accessibilityHint", "Marked"],
    ["style", JSON.stringify(style)], ["systemName", ""], ["accessibilityLabel", ""], ["accessibilityHint", ""]])
  for (const key of ["systemImage", "title", "value", "focused", "props"]) {
    expect(() => host.setProp(node, key, "star")).toThrow("unsupported property")
  }
  expect(() => host.setProp(node, "style", { tint: "accent" })).toThrow("style.tint")
  expect(() => host.setEvents(node, { press: () => undefined }, () => false, {})).toThrow("unsupported 'press' event")
  expect(() => host.insertBefore(node, host.createText("Star"), undefined)).toThrow("cannot contain children")
  expect(writes).toEqual([])
})

test("variableValue selects the overload in [0, 1] and clears back to Image(systemName:) with the string sentinel", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolImage")
  for (const value of [0.3, 0, 1, -0, 5e-324, undefined, 0.6]) host.setProp(node, "variableValue", value)
  expect(writes.splice(0)).toEqual([["variableValue", "0.3"], ["variableValue", "0"], ["variableValue", "1"],
    ["variableValue", "0"], ["variableValue", "5e-324"], ["variableValue", ""], ["variableValue", "0.6"]])
  // Apple documents 0.0 through 1.0 and no clamping, so out-of-domain values are errors, not pinned.
  for (const invalid of [-0.01, 1.0000001, -Infinity, Infinity, NaN, "0.5", "", null, true]) {
    expect(() => host.setProp(node, "variableValue", invalid)).toThrow(TypeError)
  }
  // Only the image takes it; the label overload has no variable value.
  expect(() => host.setProp(host.createElement("symbolLabel"), "variableValue", 0.5)).toThrow("unsupported property")
  expect(writes).toEqual([])
})

test("resizable forwards its arguments verbatim, takes Apple's defaults when omitted, and clears to the unmodified image", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolImage")
  const tile = { capInsets: { top: 1.5, leading: 0, bottom: 2, trailing: 3 }, resizingMode: "tile" } as const
  for (const value of [{}, tile, { resizingMode: "stretch" }, { capInsets: {} }, undefined]) host.setProp(node, "resizable", value)
  expect(writes.splice(0)).toEqual([["resizable", "{}"], ["resizable", JSON.stringify(tile)],
    ["resizable", `{"resizingMode":"stretch"}`], ["resizable", `{"capInsets":{}}`], ["resizable", ""]])
  const getter = Object.defineProperty({}, "resizingMode", { get: () => "tile", enumerable: true })
  for (const invalid of [true, null, "stretch", [], { resizingMode: "fit" }, { mode: "tile" }, { capInsets: { left: 1 } },
    { capInsets: { top: -1 } }, { capInsets: { top: Infinity } }, { capInsets: { top: NaN } }, { capInsets: { top: "1" } },
    { capInsets: null }, { capInsets: [1, 2, 3, 4] }, getter, { toJSON: () => ({}) }, new (class Box {})()]) {
    expect(() => host.setProp(node, "resizable", invalid)).toThrow(TypeError)
  }
  expect(() => host.setProp(host.createElement("symbolLabel"), "resizable", {})).toThrow("unsupported property")
  expect(writes).toEqual([])
})

test("symbolRenderingMode forwards Apple's single-style modes and clears to the unmodified image", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolImage")
  for (const mode of ["monochrome", "hierarchical", "multicolor", undefined, "hierarchical"]) host.setProp(node, "symbolRenderingMode", mode)
  expect(writes.splice(0)).toEqual([["symbolRenderingMode", "monochrome"], ["symbolRenderingMode", "hierarchical"],
    ["symbolRenderingMode", "multicolor"], ["symbolRenderingMode", ""], ["symbolRenderingMode", "hierarchical"]])
  for (const invalid of ["palette", "", "Hierarchical", "automatic", "template", null, 1, {}]) {
    expect(() => host.setProp(node, "symbolRenderingMode", invalid)).toThrow(new TypeError(
      "SwiftUI: symbolImage 'symbolRenderingMode' must be undefined, \"monochrome\", \"hierarchical\" or \"multicolor\""))
  }
  for (const kind of ["symbolLabel", "label"]) {
    expect(() => host.setProp(host.createElement(kind), "symbolRenderingMode", "multicolor")).toThrow("unsupported property")
  }
  expect(() => host.setProp(node, "interpolation", "none")).toThrow("unsupported property")
  expect(writes).toEqual([])
})

test("foregroundStyles forwards 2 or 3 existing style colors and clears to the single foreground style", () => {
  const { host, writes } = fixture()
  const node = host.createElement("symbolImage")
  const pair = { light: "#FFCC00", dark: "#00FFFFFF" }
  for (const value of [["accent", pair], ["primary", "secondary", pair], undefined]) host.setProp(node, "foregroundStyles", value)
  expect(writes.splice(0)).toEqual([["foregroundStyles", JSON.stringify(["accent", pair])],
    ["foregroundStyles", JSON.stringify(["primary", "secondary", pair])], ["foregroundStyles", ""]])
  const extra = Object.assign(["accent", "primary"], { note: 1 })
  const sparse = ["accent", , "primary"]
  for (const invalid of [[], ["accent"], ["accent", "primary", "secondary", "accent"], ["accent", "red"], ["accent", { light: "#FFF" }],
    ["accent", { light: "#FFFFFF", dark: "#000000", typo: "#000000" }], ["accent", null], "accent", { 0: "accent", 1: "primary", length: 2 },
    extra, sparse, null]) {
    expect(() => host.setProp(node, "foregroundStyles", invalid)).toThrow(TypeError)
  }
  // style.foreground stays the single-style path and is untouched by these writes.
  host.setProp(node, "style", { foreground: "accent" })
  expect(writes.splice(0)).toEqual([["style", JSON.stringify({ foreground: "accent" })]])
  for (const kind of ["symbolLabel", "label"]) {
    expect(() => host.setProp(host.createElement(kind), "foregroundStyles", ["accent", "primary"])).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})

test("image and label share one forward-compatible symbol-name policy without a catalog", () => {
  const { host, writes } = fixture()
  const image = host.createElement("symbolImage"), label = host.createElement("symbolLabel")
  // Names today's catalog lacks, or a later one could add, pass through; the OS decides what draws.
  const names = ["star", "Folder", "folder..fill", "folder-fill", "assets/logo", "ﬁle", "symbol.from.2031", " "]
  for (const name of names) {
    host.setProp(image, "systemName", name)
    host.setProp(label, "systemImage", name)
  }
  expect(writes.splice(0)).toEqual(names.flatMap(name => [["systemName", name], ["systemImage", name]]))
  for (const invalid of [3, null, true, {}, ["star"]]) {
    expect(() => host.setProp(image, "systemName", invalid)).toThrow(TypeError)
    expect(() => host.setProp(label, "systemImage", invalid)).toThrow(TypeError)
  }
  expect(writes).toEqual([])
})

test("history redraws committed symbol images while find and the live image follow the current state", async () => {
  type Fake = { kind: string; text: string; props: Record<string, string> }
  const nodes = new Map<NativeNode, Fake & { children: NativeNode[] }>()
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
    __suSet(node, key, value) { nodes.get(node)!.props[key] = value },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) },
    __suRemove() {},
    __suListen(node, callback) {
      listened.push(nodes.get(node)!.kind)
      if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined
    },
    // Mirrors NativeInspector: label= on a symbol image compares its accessibility label; text= never matches it.
    __suDevToolsMatch(node, key, query) {
      const { kind, props } = nodes.get(node)!
      return key === "tag" ? query === "*" || query === kind :
        key === "label" && kind === "symbolImage" && props.accessibilityLabel === query
    },
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  const states = [
    { systemName: "star", accessibilityLabel: "Not favorite", style: { foreground: "secondary" } as const, symbolRenderingMode: "multicolor" },
    { systemName: "speaker.wave.3.fill", accessibilityLabel: "Favorite", variableValue: 0.6,
      resizable: { capInsets: { top: 2 }, resizingMode: "tile" } as const, foregroundStyles: ["accent", { light: "#FFCC00", dark: "#FFD60A" }] as const },
    { systemName: "star.slash", variableValue: 0.25, symbolRenderingMode: "hierarchical", foregroundStyles: ["primary", "secondary", "accent"] as const }
  ]
  let updates = 0
  const Rating = component({ name: "Rating", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => (updates++, model + 1),
    view: (h, step) => {
      const { systemName, accessibilityLabel, style, variableValue, resizable, symbolRenderingMode, foregroundStyles } = states[step] as
        { systemName: string; accessibilityLabel?: string; style?: { foreground: "secondary" }; variableValue?: number; resizable?: ImageResizable
          symbolRenderingMode?: SymbolRenderingMode; foregroundStyles?: SymbolForegroundStyles }
      let image = h.symbolImage.prop("systemName", systemName).prop("style", style).prop("variableValue", variableValue)
        .prop("symbolRenderingMode", symbolRenderingMode).prop("foregroundStyles", foregroundStyles)
      if (resizable !== undefined) image = image.prop("resizable", resizable)
      if (accessibilityLabel !== undefined) image = image.prop("accessibilityLabel", accessibilityLabel)
      return h.stack.children(image, h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  const recording = { enabled: true, record() {} }
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Rating, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, recording), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].find(([, fake]) => fake.kind === "symbolImage")![0]
  const settle = async (name: string) => {
    for (let i = 0; i < 50 && nodes.get(live)!.props.systemName !== name; i++) await new Promise(resolve => setTimeout(resolve, 1))
  }
  const drawn = (): Record<string, string> => {
    const image = nodes.get(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)!
    return { kind: image.kind, ...image.props }
  }
  const find = (selector: string) => findNative(root, bridge, selector).matches.map(match => match.tag)
  try {
    history.capture(root, 0)
    // The first render sends the ordinary initializer's sentinel.
    expect(nodes.get(live)!.props.variableValue).toBe("")
    expect(nodes.get(live)!.props.resizable).toBeUndefined()
    // Unset on the first render: only the single style.foreground applies.
    expect(nodes.get(live)!.props.foregroundStyles).toBe("")
    press!(); await settle("speaker.wave.3.fill")
    expect(nodes.get(live)!.props.resizable).toBe(JSON.stringify(states[1]!.resizable))
    // Removing the mode clears it to the unmodified image.
    expect(nodes.get(live)!.props.symbolRenderingMode).toBe("")
    history.capture(root, 1)
    press!(); await settle("star.slash")
    // One native image; the removed label and style are cleared with sentinels.
    // Removing resizable clears it to the unmodified image.
    expect(nodes.get(live)!.props).toEqual({ systemName: "star.slash", accessibilityLabel: "", style: "", variableValue: "0.25", resizable: "",
      symbolRenderingMode: "hierarchical", foregroundStyles: JSON.stringify(["primary", "secondary", "accent"]) })
    expect([...nodes.values()].filter(fake => fake.kind === "symbolImage").length).toBe(1)
    const before = { listened: listened.length, updates, live: structuredClone(nodes.get(live)) }

    expect(history.show(1).skipped).toEqual([])
    // Live 0.25; history #1 draws its own 0.6.
    // Live: unmodified, 0.25. History #1 draws its own tile insets and 0.6.
    expect(drawn()).toEqual({ kind: "symbolImage", systemName: "speaker.wave.3.fill", accessibilityLabel: "Favorite", variableValue: "0.6",
      resizable: JSON.stringify({ capInsets: { top: 2 }, resizingMode: "tile" }), symbolRenderingMode: "",
      // Live: three styles under hierarchical. History #1: its own two-style palette with no mode.
      foregroundStyles: JSON.stringify(["accent", { light: "#FFCC00", dark: "#FFD60A" }]) })
    history.show(0)
    expect(drawn()).toEqual({ kind: "symbolImage", style: JSON.stringify({ foreground: "secondary" }),
      systemName: "star", accessibilityLabel: "Not favorite", variableValue: "", resizable: "", symbolRenderingMode: "multicolor",
      foregroundStyles: "" })
    // Showing history again still draws the unset value, not the live 0.25.
    history.show(0)
    expect(drawn().variableValue).toBe("")

    expect({ listened: listened.length, updates, live: nodes.get(live) }).toEqual(before)
    // The live image has no label override, so neither drawn label matches; text= never targets images.
    expect([find("symbolImage"), find("label=Favorite"), find("label=Not favorite"), find("text=star.slash")])
      .toEqual([["symbolImage"], [], [], []])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
