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

test("sends resolved built-in styles, replaces the whole value, and clears with the bridge sentinel", () => {
  for (const [kind, style] of [
    ["stack", { ...box, spacing: 0, alignment: "trailing" }],
    ["row", { alignment: "bottom", spacing: 1.5 }],
    ["label", { foreground: "primary", textStyle: "subheadline" }],
    ["scroll", box], ["textEditor", box],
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

test("rejects unsupported combinations rather than silently dropping fields", () => {
  for (const [kind, value] of [
    ["stack", { alignment: "top" }], ["row", { alignment: "leading" }], ["scroll", { spacing: 8 }],
    ["textEditor", { textStyle: "body" }], ["button", { foreground: "accent" }],
    ["checkbox", { alignment: "center" }], ["slider", { spacing: 4 }], ["label", { tint: "accent" }],
    ["label", { textStyle: "tiny" }], ["custom:Panel", box]
  ] as const) {
    const { set, writes } = fixture(kind)
    expect(() => set(value)).toThrow()
    expect(writes).toEqual([])
  }
})
