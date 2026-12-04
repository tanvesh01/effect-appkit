import { expect, test } from "bun:test"
import { defineStyles, makeHost, type NativeNode } from "effect-swiftui"

function fixture(kind: string) {
  // Native nodes are opaque handles; only their identity crosses this seam.
  const handle = (): NativeNode => Object.create(null)
  const writes: string[] = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle,
    __suSet: (_, key, value) => { if (key === "style") writes.push(value) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const node = host.createElement(kind)
  return { set: (value: unknown) => host.setProp(node, "style", value), writes }
}

const { box } = defineStyles({
  box: {
    padding: 0, cornerRadius: 2.5, fill: { light: "#00ff0080", dark: "#AABBCC" },
    border: { width: 0, color: "secondary" }
  }
})

test("defining recipes returns the original collection", () => {
  const recipes = { card: box }
  expect(defineStyles(recipes)).toBe(recipes)
})

test("gradient recipes require ordered locations and keep adaptive colors", () => {
  const { panel } = defineStyles({ panel: { linearGradient: { startPoint: "top", endPoint: "bottom",
    stops: [{ color: box.fill, location: 0 }, { color: "accent", location: 0.7 }] } } })
  const { set, writes } = fixture("row")
  set(panel)
  for (const locations of [[0], [0.75, 0.25], [-0.1, 1], [0, 1.1]]) {
    expect(() => set({ linearGradient: { ...panel.linearGradient, stops: locations.map(location => ({ color: "primary", location })) } })).toThrow(TypeError)
  }
  expect(writes).toEqual([JSON.stringify(panel)])
})

test("sends resolved built-in styles, replaces the whole value, and clears with the bridge sentinel", () => {
  for (const [kind, style] of [
    ["stack", { ...box, spacing: 0, alignment: "trailing" }],
    ["spacer", { width: 0, height: 16 }], ["divider", { maxWidth: "fill", maxHeight: 40 }],
    ["stack", { minWidth: 0, idealWidth: 120, maxWidth: "fill", minHeight: 20, idealHeight: 20, maxHeight: 20 }],
    ["label", { width: 80, frameAlignment: "bottomTrailing" }],
    ["symbolImage", { aspectRatio: "fit", width: 60, height: 60 }], ["rectangle", { aspectRatio: "fill" }],
    ["symbolImage", { clipped: {} }], ["rectangle", { clipped: { antialiased: false } }], ["ellipse", { clipped: { antialiased: true } }],
    ["ellipse", { aspectRatio: { contentMode: "fit" } }], ["roundedRectangle", { aspectRatio: "fit" }], ["capsule", { aspectRatio: "fill" }], ["circle", { aspectRatio: { ratio: 0.5, contentMode: "fill" } }],
    ["rectangle", { aspectRatio: { ratio: 1e-9, contentMode: "fit" } }],
    ["label", { layoutPriority: 1 }], ["button", { layoutPriority: -1.5 }], ["stack", { layoutPriority: 0 }],
    ["divider", { layoutPriority: 1e6, maxWidth: "fill" }],
    ["label", { fixedSize: true }], ["button", { fixedSize: false }], ["row", { fixedSize: { horizontal: true, vertical: false } }],
    ["textEditor", { fixedSize: { horizontal: false, vertical: true }, maxWidth: "fill" }],
    ["stack", { padding: { top: 4, leading: 10, trailing: 30 } }], ["label", { padding: {} }],
    ["button", { padding: { top: 0, leading: 0, bottom: 0, trailing: 0 } }], ["textEditor", { padding: { bottom: 2.5 } }],
    ["row", { alignment: "top", minHeight: 40, frameAlignment: "leading" }], ["row", { minWidth: 50 }], ["label", { idealHeight: 1e6, maxHeight: "fill" }], ["button", { idealWidth: 0 }],
    ["row", { alignment: "bottom", spacing: 1.5 }],
    ["label", { foreground: "primary", textStyle: "subheadline" }],
    ["scroll", box], ["textEditor", box],
    ["textEditor", { editorBackgroundHidden: true, textInset: 0 }],
    ["label", { opacity: 0, brightness: 1, saturation: 2.5 }], ["slider", { opacity: 1, brightness: 0, saturation: 0 }],
    ["button", { contrast: -2.5, grayscale: 0.99, blur: { radius: 0 } }], ["textEditor", { contrast: 0, grayscale: 0, blur: { radius: 6, opaque: true } }],
    ["button", { tint: "accent" }], ["checkbox", { tint: box.fill }], ["slider", { tint: "secondary" }]
  ] as const) {
    const { set, writes } = fixture(kind)
    set(style); set({}); set(undefined)
    expect(writes).toEqual([JSON.stringify(style), "{}", ""])
  }
})

test("invalid or lossy authoring data cannot overwrite an installed style", () => {
  const { set, writes } = fixture("stack")
  set({ padding: 3 })
  for (const value of [
    null, [], "", { padding: null }, { padding: undefined }, { padding: false },
    { editorBackgroundHidden: false }, { textInset: 7 },
    { maxWidth: Infinity }, { maxHeight: "infinity" }, { width: "fill" }, { height: -1 },
    { minWidth: -1 }, { minWidth: Infinity }, { minHeight: "fill" }, { idealWidth: "fill" }, { idealHeight: NaN },
    { minWidth: 10, maxWidth: 5 }, { idealWidth: 30, maxWidth: 20 }, { minHeight: 30, idealHeight: 20 },
    { minHeight: 30, idealHeight: 20, maxHeight: "fill" }, { minWidth: 20, idealWidth: 21, maxWidth: 20 },
    { opacity: 1.01 }, { opacity: -0.5 }, { opacity: NaN }, { opacity: "0.5" }, { brightness: -0.1 },
    { brightness: 2 }, { saturation: -1 }, { saturation: Infinity }, { saturation: null },
    { layoutPriority: Infinity }, { layoutPriority: -Infinity }, { layoutPriority: NaN }, { layoutPriority: "1" },
    { layoutPriority: null }, { layoutPriority: true },
    { zIndex: Infinity }, { zIndex: -Infinity }, { zIndex: NaN }, { zIndex: "1" },
    { fixedSize: "true" }, { fixedSize: 1 }, { fixedSize: null }, { fixedSize: {} }, { fixedSize: { horizontal: true } },
    { fixedSize: { horizontal: true, vertical: 1 } }, { fixedSize: { horizontal: true, vertical: false, depth: true } },
    { fixedSize: [true, false] }, { fixedSize: { horizontal: true, depth: false } },
    { padding: { left: 4 } }, { padding: { right: 4 } }, { padding: { horizontal: 4 } }, { padding: { top: -1 } },
    { padding: { top: null } }, { padding: { top: undefined } }, { padding: { leading: Infinity } }, { padding: { top: "4" } },
    { padding: [4] }, { padding: Object.create({ top: 4 }) }, { padding: { get top() { return 4 } } },
    { frameAlignment: "left" }, { frameAlignment: "Top" }, { frameAlignment: null }, { frameAlignment: 0 },
    { frameAlignment: "leadingFirstTextBaseline" }, { frameAlignment: { horizontal: "leading", vertical: "top" } },
    { contrast: Infinity }, { contrast: -Infinity }, { contrast: NaN }, { contrast: "1" }, { grayscale: 1 }, { grayscale: -0.01 }, { blur: 4 }, { blur: {} },
    { blur: { opaque: true } }, { blur: { radius: -1 } }, { blur: { radius: 2, opaque: 1 } }, { blur: { radius: 2, style: "box" } },
    { constructor: 1 }, { toString: 0 },
    { spacing: NaN }, { spacing: Infinity }, { cornerRadius: -1 }, { radius: 3 },
    { fill: "blue" }, { fill: { light: "#ffffff" } }, { fill: { ...box.fill, dark: "#123" } },
    { fill: { ...box.fill, alpha: 1 } }, { border: { color: "accent" } },
    { border: { width: -0.1, color: "accent" } }, { border: { width: 1, color: null } },
    { border: { width: 1, color: "accent", radius: 2 } },
    { toJSON: () => ({}) }, { [Symbol()]: 1 }, Object.defineProperty({}, "padding", { value: 2 }),
    { get padding() { return 2 } }, Object.create({ padding: 2 })
  ]) expect(() => set(value)).toThrow(TypeError)
  expect(writes).toEqual(['{"padding":3}'])
})

test("aspectRatio is limited to images and shapes, and malformed values cannot overwrite a shape's style", () => {
  // Adding or removing aspectRatio remounts the view, so editors, controls and containers never take it.
  for (const kind of ["stack", "row", "scroll", "textEditor", "button", "checkbox", "slider", "label", "progress", "symbolLabel", "spacer", "divider"]) {
    const { set, writes } = fixture(kind)
    for (const value of [{ aspectRatio: "fit" }, { aspectRatio: { ratio: 2, contentMode: "fill" } }]) expect(() => set(value)).toThrow(TypeError)
    expect(writes).toEqual([])
  }
  const { set, writes } = fixture("rectangle")
  set({ aspectRatio: "fit" })
  for (const value of [
    { aspectRatio: "stretch" }, { aspectRatio: "Fit" }, { aspectRatio: 2 }, { aspectRatio: null }, { aspectRatio: {} },
    { aspectRatio: { ratio: 2 } }, { aspectRatio: { ratio: 0, contentMode: "fit" } }, { aspectRatio: { ratio: -1, contentMode: "fit" } },
    { aspectRatio: { ratio: Infinity, contentMode: "fill" } }, { aspectRatio: { ratio: null, contentMode: "fit" } },
    { aspectRatio: { ratio: { width: 4, height: 3 }, contentMode: "fit" } }, { aspectRatio: { contentMode: "fit", clip: true } }
  ]) expect(() => set(value)).toThrow(TypeError)
  expect(writes).toEqual(['{"aspectRatio":"fit"}'])
})

test("rejects unsupported combinations rather than silently dropping fields", () => {
  for (const [kind, value] of [
    ["stack", { alignment: "top" }], ["row", { alignment: "leading" }], ["scroll", { spacing: 8 }],
    ["stack", { alignment: "bottomTrailing" }], ["zStack", { spacing: 4 }], ["zStack", { alignment: "left" }],
    ["zStack", { clipped: {} }], ["textEditor", { clipped: { antialiased: false } }], ["button", { clipped: {} }],
    ["rectangle", { clipped: false }], ["rectangle", { clipped: { antialiased: "false" } }], ["rectangle", { clipped: { radius: 3 } }],
    ["textEditor", { textStyle: "body" }], ["button", { foreground: "accent" }],
    ["checkbox", { alignment: "center" }], ["slider", { spacing: 4 }], ["label", { tint: "accent" }],
    ["label", { textStyle: "tiny" }], ["custom:Panel", box]
  ] as const) {
    const { set, writes } = fixture(kind)
    expect(() => set(value)).toThrow()
    expect(writes).toEqual([])
  }
})
