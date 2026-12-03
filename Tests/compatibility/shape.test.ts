import { expect, test } from "bun:test"
import * as MessageLog from "@effect/ui/MessageLog"
import { type Bridge, component, type Elements, makeHost, mount, type NativeNode } from "effect-swiftui"
import { type InspectionBridge, liveRoot, visualHistory } from "../../src/native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

// Type-checked by `bun run check`.
function shapeProps(h: Elements["Tags"]) {
  h.rectangle.prop("fill", "accent").prop("style", { width: 40, height: 20, fill: "secondary" })
  h.capsule.prop("fill", { light: "#FF0000", dark: "#00FF00" })
  h.circle.prop("fill", undefined).prop("accessibilityIdentifier", "dot")
  h.ellipse.prop("style", { maxWidth: "fill", opacity: 0.5 })
  h.roundedRectangle.prop("cornerRadius", 8).prop("fill", "primary")
  h.circle.prop("stroke", { color: "accent", lineWidth: 2 }).prop("fill", "secondary")
  h.rectangle.prop("stroke", { color: { light: "#000000", dark: "#FFFFFF" }, lineWidth: 0.5 }).prop("stroke", undefined)
  // @ts-expect-error A stroke needs a lineWidth.
  h.capsule.prop("stroke", { color: "accent" })
  h.capsule.prop("strokeBorder", { color: "accent", lineWidth: 1, dash: [2, 3], lineCap: "round", lineJoin: "bevel" })
  // @ts-expect-error The box keeps style.border; stroke is not a style field.
  h.ellipse.prop("style", { stroke: { color: "accent", lineWidth: 1 } })
  h.roundedRectangle.prop("cornerRadius", 8).prop("cornerStyle", "circular").prop("cornerStyle", undefined)
  h.capsule.prop("cornerStyle", "continuous")
  // @ts-expect-error RoundedCornerStyle has only circular and continuous.
  h.capsule.prop("cornerStyle", "round")
  // @ts-expect-error Circle, Ellipse and Rectangle take no corner style.
  h.circle.prop("cornerStyle", "circular")
  h.roundedRectangle.prop("cornerSize", { width: 12, height: 4 }).prop("cornerRadius", 8).prop("cornerSize", undefined)
  // @ts-expect-error A corner size needs both a width and a height.
  h.roundedRectangle.prop("cornerSize", { width: 12 })
  // @ts-expect-error Only RoundedRectangle has a corner size.
  h.capsule.prop("cornerSize", { width: 12, height: 4 })
  // @ts-expect-error Only RoundedRectangle has a corner radius.
  h.rectangle.prop("cornerRadius", 8)
  // @ts-expect-error The radius is a number; omit the prop for 0.
  h.roundedRectangle.prop("cornerRadius", undefined)
  // @ts-expect-error A fill is a style role or a light/dark pair, not a CSS color.
  h.circle.prop("fill", "red")
  // @ts-expect-error No gradients, strokes or other ShapeStyles in this slice.
  h.capsule.prop("fill", { gradient: ["#000000", "#FFFFFF"] })
  // @ts-expect-error Shapes take box styles only.
  h.ellipse.prop("style", { foreground: "accent" })
  // @ts-expect-error Shapes are display-only leaves.
  h.circle.on("press", () => undefined)
  // @ts-expect-error Shapes have no children.
  h.rectangle.children("x")
  // @ts-expect-error Shapes have no accessibility element to hint.
  h.capsule.prop("accessibilityHint", "Decorative")
}
void shapeProps

const shapes = ["rectangle", "roundedRectangle", "capsule", "circle", "ellipse"] as const

test("shape fill, stroke and corner radius are validated per prop and stay apart from style.fill and style.border", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  for (const kind of shapes) {
    const node = host.createElement(kind)
    host.setProp(node, "fill", "accent")
    host.setProp(node, "fill", { light: "#FF000080", dark: "#00ff00" })
    host.setProp(node, "fill", undefined)
    host.setProp(node, "style", { fill: "secondary", padding: 2 })
    expect([kind, writes.splice(0)]).toEqual([kind, [["fill", "\"accent\""], ["fill", "{\"light\":\"#FF000080\",\"dark\":\"#00ff00\"}"],
      ["fill", ""], ["style", "{\"fill\":\"secondary\",\"padding\":2}"]]])
    for (const invalid of ["red", "foreground", null, 1, { light: "#FF0000" }, { light: "#FF0000", dark: "#00FF00", typo: 1 },
      { light: "red", dark: "#00FF00" }, { colors: ["#000000", "#FFFFFF"] }]) {
      expect(() => host.setProp(node, "fill", invalid)).toThrow(TypeError)
    }
    const stroke = { color: { light: "#FF0000", dark: "#00FFFF" }, lineWidth: 0.5 }
    host.setProp(node, "stroke", stroke)
    host.setProp(node, "stroke", { color: "primary", lineWidth: 1e21 })
    host.setProp(node, "stroke", undefined)
    host.setProp(node, "style", { border: { color: "accent", width: 2 } })
    expect([kind, writes.splice(0)]).toEqual([kind, [["stroke", JSON.stringify(stroke)],
      ["stroke", "{\"color\":\"primary\",\"lineWidth\":1e+21}"], ["stroke", ""],
      ["style", "{\"border\":{\"color\":\"accent\",\"width\":2}}"]]])
    for (const invalid of ["accent", null, { color: "accent" }, { lineWidth: 1 }, { color: "accent", lineWidth: 0 },
      { color: "accent", lineWidth: -0 }, { color: "accent", lineWidth: -1 }, { color: "accent", lineWidth: NaN },
      { color: "accent", lineWidth: Infinity }, { color: "accent", lineWidth: "1" }, { color: "red", lineWidth: 1 },
      { color: "accent", width: 1 }, { color: "accent", lineWidth: 1, dash: [-2] }, [{ color: "accent", lineWidth: 1 }]]) {
      expect(() => host.setProp(node, "stroke", invalid)).toThrow(TypeError)
    }
    // A shape-only style field is not a box style, and box styles reject label/control fields.
    expect(() => host.setProp(node, "style", { foreground: "accent" })).toThrow("style.foreground")
    for (const key of ["title", "value", "accessibilityHint", "focused", "props", ...(kind === "roundedRectangle" ? [] : ["cornerRadius"])]) {
      expect(() => host.setProp(node, key, undefined)).toThrow("unsupported property")
    }
    expect(() => host.setEvents(node, { press: () => undefined }, () => false, {})).toThrow("unsupported 'press' event")
    expect(() => host.insertBefore(node, host.createText("x"), undefined)).toThrow("cannot contain children")
  }
  const rounded = host.createElement("roundedRectangle")
  for (const value of [0, -0, 8.5, 1e21, undefined]) host.setProp(rounded, "cornerRadius", value)
  expect(writes.splice(0)).toEqual([["cornerRadius", "0"], ["cornerRadius", "0"], ["cornerRadius", "8.5"],
    ["cornerRadius", "1e+21"], ["cornerRadius", "0"]])
  for (const invalid of [-1, -Number.MIN_VALUE, NaN, Infinity, "8", null, true]) {
    expect(() => host.setProp(rounded, "cornerRadius", invalid)).toThrow(TypeError)
  }
  // `fill` belongs to shapes only; the box background stays style.fill.
  expect(() => host.setProp(host.createElement("label"), "fill", "accent")).toThrow("unsupported property")
  expect(() => host.setProp(host.createElement("stack"), "stroke", { color: "accent", lineWidth: 1 })).toThrow("unsupported property")
  expect(writes).toEqual([])
})

test("a component renders each stock shape as its own leaf and patches fill and radius in place", async () => {
  type Write = [kind: string, key: string, value: string]
  const handle = (): NativeNode => Object.create(null)
  const kinds = new WeakMap<NativeNode, string>()
  const created: string[] = [], writes: Write[] = [], removed: string[] = []
  let press: (() => void) | undefined
  const bridge: Bridge = {
    __suRoot: handle(),
    __suCreate(kind) {
      const node = handle()
      kinds.set(node, kind)
      created.push(kind)
      return node
    },
    __suSet(node, key, value) { if (kinds.get(node) !== "button") writes.push([kinds.get(node)!, key, value]) },
    __suInsert() {},
    __suRemove(node) { removed.push(kinds.get(node) ?? "?") },
    __suListen(node, callback) { if (kinds.get(node) === "button") press = callback ? () => callback() : undefined }
  }
  // A new object literal per render is a new prop value, as with style; keep the reference stable.
  const ink = { light: "#112233", dark: "#445566" }
  const Swatches = component({ name: "Swatches", model: Schema.Boolean, message: Schema.Literal("Toggle") }).make({
    init: () => false,
    update: ({ model }) => !model,
    view: (h, on) => h.row.children(
      h.rectangle.prop("fill", on ? "accent" : undefined),
      h.roundedRectangle.prop("cornerRadius", on ? 12 : 4),
      h.capsule, h.circle.prop("fill", ink), h.ellipse,
      h.button.prop("title", "Toggle").on("press", "Toggle"))
  })
  const scope = Scope.makeUnsafe()
  await Effect.runPromise(Effect.gen(function*() { yield* mount(bridge, Swatches, {}) }).pipe(Scope.provide(scope)))
  try {
    expect(created).toEqual(["row", ...shapes, "button"])
    expect(writes.splice(0)).toEqual([["rectangle", "fill", ""], ["roundedRectangle", "cornerRadius", "4"],
      ["circle", "fill", "{\"light\":\"#112233\",\"dark\":\"#445566\"}"]])
    for (const expected of <Write[][]>[
      [["rectangle", "fill", "\"accent\""], ["roundedRectangle", "cornerRadius", "12"]],
      [["rectangle", "fill", ""], ["roundedRectangle", "cornerRadius", "4"]]
    ]) {
      press!()
      for (let i = 0; i < 50 && writes.length < expected.length; i++) await new Promise(resolve => setTimeout(resolve, 1))
      await new Promise(resolve => setTimeout(resolve, 5))
      expect(writes.splice(0)).toEqual(expected)
    }
    expect(created).toHaveLength(7)
    expect(removed).toEqual([])
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("history redraws committed shapes as new nodes with the same fill, stroke and radius writes", async () => {
  type Fake = { kind: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, props: {}, children: [] })
    return node
  }
  let press: (() => void) | undefined, preview: NativeNode | null = null
  const bridge: Bridge & InspectionBridge = {
    __suRoot: make("root"),
    __suCreate: make,
    __suSet(node, key, value) { nodes.get(node)!.props[key] = value },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) },
    __suRemove() {},
    __suListen(node, callback) { if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined },
    __suDevToolsMatch: () => false,
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  const red = { light: "#FF0000", dark: "#00FFFF" }
  const ring = { color: "primary", lineWidth: 3 } as const
  const Badge = component({ name: "Badge", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => h.stack.children(
      h.roundedRectangle.prop("cornerRadius", step === 0 ? 6 : 0).prop("fill", step === 0 ? red : undefined)
        .prop("style", step === 0 ? { width: 40, height: 20, fill: "secondary", clipped: { antialiased: false } } : undefined),
      h.capsule.prop("fill", step === 0 ? undefined : "accent").prop("stroke", step === 0 ? ring : undefined)
        .prop("strokeBorder", step === 0 ? { ...ring, dash: [2, 5], dashPhase: -1 } : undefined),
      h.button.prop("title", "Next").on("press", "Next"))
  })
  const scope = Scope.makeUnsafe()
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Badge, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].filter(([, fake]) => fake.kind === "roundedRectangle" || fake.kind === "capsule").map(([node]) => node)
  const drawn = (): Record<string, string>[] => nodes.get(nodes.get(preview!)!.children[0]!)!.children.map(node => {
    const { kind, props } = nodes.get(node)!
    return { kind, ...props }
  })
  try {
    history.capture(root, 0)
    press!()
    for (let i = 0; i < 50 && nodes.get(live[1]!)!.props.fill !== "\"accent\""; i++) await new Promise(resolve => setTimeout(resolve, 1))
    history.capture(root, 1)
    const before = structuredClone(live.map(node => nodes.get(node)))
    expect(history.show(0).skipped).toEqual([])
    expect(drawn()).toEqual([
      { kind: "roundedRectangle", style: JSON.stringify({ width: 40, height: 20, fill: "secondary", clipped: { antialiased: false } }),
        fill: JSON.stringify(red), cornerRadius: "6" },
      { kind: "capsule", stroke: JSON.stringify(ring), strokeBorder: JSON.stringify({ ...ring, dash: [2, 5], dashPhase: -1 }) },
      { kind: "button" }
    ])
    history.show(1)
    // An undefined fill draws without a write, which is the inherited foreground.
    expect(drawn()).toEqual([{ kind: "roundedRectangle", cornerRadius: "0" }, { kind: "capsule", fill: "\"accent\"" }, { kind: "button" }])
    // The drawings are new nodes; the live shapes are not reused or written.
    expect(live.map(node => nodes.get(node))).toEqual(before)
    expect(live.includes(nodes.get(nodes.get(preview!)!.children[0]!)!.children[0]!)).toBe(false)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("cornerStyle is validated, written to the live shape, and cleared to SwiftUI's default in live and history drawings", async () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  for (const kind of ["roundedRectangle", "capsule"] as const) {
    const node = host.createElement(kind)
    for (const value of ["circular", "continuous", undefined]) host.setProp(node, "cornerStyle", value)
    expect([kind, writes.splice(0)]).toEqual([kind, [["cornerStyle", "circular"], ["cornerStyle", "continuous"], ["cornerStyle", ""]]])
    for (const invalid of ["", "round", "Circular", " continuous", ".circular", null, 0, true, ["circular"]]) {
      expect(() => host.setProp(node, "cornerStyle", invalid)).toThrow(TypeError)
    }
  }
  for (const kind of ["rectangle", "circle", "ellipse", "label"]) {
    expect(() => host.setProp(host.createElement(kind), "cornerStyle", "circular")).toThrow("unsupported property")
  }
  expect(writes).toEqual([])

  type Fake = { kind: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, props: {}, children: [] })
    return node
  }
  let press: (() => void) | undefined, preview: NativeNode | null = null
  const bridge: Bridge & InspectionBridge = {
    __suRoot: make("root"),
    __suCreate: make,
    __suSet(node, key, value) { nodes.get(node)!.props[key] = value },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) },
    __suRemove() {},
    __suListen(node, callback) { if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined },
    __suDevToolsMatch: () => false,
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  const styles = [undefined, "circular", "continuous", undefined] as const
  const Pill = component({ name: "Pill", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => h.stack.children(
      h.roundedRectangle.prop("cornerRadius", 10).prop("cornerStyle", styles[step]),
      h.capsule.prop("cornerStyle", styles[step]),
      h.button.prop("title", "Next").on("press", "Next"))
  })
  const scope = Scope.makeUnsafe()
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Pill, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  const live = [...nodes].filter(([, fake]) => fake.kind === "roundedRectangle" || fake.kind === "capsule").map(([node]) => node)
  const liveStyles = () => live.map(node => nodes.get(node)!.props.cornerStyle)
  const drawn = (): Array<string | undefined> =>
    nodes.get(nodes.get(preview!)!.children[0]!)!.children.slice(0, 2).map(node => nodes.get(node)!.props.cornerStyle)
  try {
    // An undefined prop writes the "" sentinel: the native shape omits `style:` and keeps SwiftUI's default.
    expect(liveStyles()).toEqual(["", ""])
    history.capture(root, 0)
    const expectedLive = ["", "circular", "continuous", ""]
    for (let step = 1; step < styles.length; step++) {
      press!()
      for (let i = 0; i < 50 && nodes.get(live[1]!)!.props.cornerStyle !== expectedLive[step]; i++) await new Promise(resolve => setTimeout(resolve, 1))
      // Clearing writes the "" sentinel to the same live node.
      expect([step, liveStyles()]).toEqual([step, [expectedLive[step], expectedLive[step]]])
      history.capture(root, step)
    }
    expect([...nodes.values()].filter(fake => fake.kind === "capsule")).toHaveLength(1)
    const liveBefore = structuredClone(live.map(node => nodes.get(node)))
    // A drawing is a new node: an unset or cleared style is not written, leaving SwiftUI's default.
    for (const [seq, expected] of [[2, "continuous"], [0, undefined], [1, "circular"], [3, undefined]] as const) {
      history.show(seq)
      expect([seq, drawn()]).toEqual([seq, [expected, expected]])
      expect(live.includes(nodes.get(nodes.get(preview!)!.children[0]!)!.children[1]!)).toBe(false)
    }
    expect(live.map(node => nodes.get(node))).toEqual(liveBefore)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})

test("cornerSize takes precedence over cornerRadius in any write order, in live and history drawings", async () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[string, string]> = []
  const host = makeHost({
    __suRoot: handle(), __suCreate: handle, __suSet: (_, key, value) => { writes.push([key, value]) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const node = host.createElement("roundedRectangle")
  // Both forms at once, in either order, are valid states; neither write checks the other prop.
  for (const [key, value] of [["cornerSize", { width: 30, height: 10 }], ["cornerRadius", 8], ["cornerSize", undefined],
    ["cornerSize", { height: 0, width: 1e21 }], ["cornerRadius", undefined], ["cornerSize", { width: -0, height: 2.5 }]] as const) {
    host.setProp(node, key, value)
  }
  expect(writes.splice(0)).toEqual([["cornerSize", "{\"width\":30,\"height\":10}"], ["cornerRadius", "8"], ["cornerSize", ""],
    ["cornerSize", "{\"height\":0,\"width\":1e+21}"], ["cornerRadius", "0"], ["cornerSize", "{\"width\":0,\"height\":2.5}"]])
  for (const invalid of [8, "8", null, [30, 10], { width: 30 }, { height: 10 }, { width: -1, height: 10 }, { width: 30, height: NaN },
    { width: Infinity, height: 1 }, { width: "30", height: 10 }, { width: 30, height: 10, depth: 1 }, { w: 30, h: 10 }]) {
    expect(() => host.setProp(node, "cornerSize", invalid)).toThrow(TypeError)
  }
  for (const kind of ["rectangle", "capsule", "circle", "ellipse", "stack"]) {
    expect(() => host.setProp(host.createElement(kind), "cornerSize", { width: 1, height: 1 })).toThrow("unsupported property")
  }
  expect(writes).toEqual([])

  type Fake = { kind: string; props: Record<string, string>; children: NativeNode[] }
  const nodes = new Map<NativeNode, Fake>()
  const make = (kind: string): NativeNode => {
    const node: NativeNode = Object.create(null)
    nodes.set(node, { kind, props: {}, children: [] })
    return node
  }
  let press: (() => void) | undefined, preview: NativeNode | null = null
  const live: Array<[string, string]> = []
  let card: NativeNode | undefined
  const bridge: Bridge & InspectionBridge = {
    __suRoot: make("root"),
    __suCreate: make,
    __suSet(node, key, value) {
      nodes.get(node)!.props[key] = value
      if (node === card) live.push([key, value])
    },
    __suInsert(parent, node) { nodes.get(parent)!.children.push(node) },
    __suRemove() {},
    __suListen(node, callback) { if (nodes.get(node)!.kind === "button") press = callback ? () => callback() : undefined },
    __suDevToolsMatch: () => false,
    __suDevToolsObserve() {},
    __suDevToolsPreview(node) { preview = node; return true }
  }
  // Radius form, switch to an asymmetric size (radius removed), both forms, back to the radius form (size removed).
  const steps: ReadonlyArray<{ cornerRadius?: number; cornerSize?: { width: number; height: number } }> = [
    { cornerRadius: 8 }, { cornerSize: { width: 30, height: 10 } },
    { cornerRadius: 20, cornerSize: { width: 30, height: 10 } }, { cornerRadius: 20 }
  ]
  const Card = component({ name: "Card", model: Schema.Number, message: Schema.Literal("Next") }).make({
    init: () => 0,
    update: ({ model }) => model + 1,
    view: (h, step) => {
      const { cornerRadius, cornerSize } = steps[step]!
      let card = h.roundedRectangle
      if (cornerRadius !== undefined) card = card.prop("cornerRadius", cornerRadius)
      if (cornerSize !== undefined) card = card.prop("cornerSize", cornerSize)
      return h.stack.children(card, h.button.prop("title", "Next").on("press", "Next"))
    }
  })
  const scope = Scope.makeUnsafe()
  const mounted = await Effect.runPromise(Effect.gen(function*() { return yield* mount(bridge, Card, {}) }).pipe(
    Effect.provideService(MessageLog.MessageLog, { enabled: true, record() {} }), Scope.provide(scope)))
  const root = liveRoot(mounted)!
  const history = visualHistory(bridge)
  card = [...nodes].find(([, fake]) => fake.kind === "roundedRectangle")![0]
  const size = JSON.stringify(steps[1]!.cornerSize)
  // The live card's state after each step; a removed prop is written back to its sentinel.
  const expected = [{ cornerRadius: "8" }, { cornerRadius: "0", cornerSize: size },
    { cornerRadius: "20", cornerSize: size }, { cornerRadius: "20", cornerSize: "" }]
  try {
    expect(nodes.get(card)!.props).toEqual(expected[0]!)
    history.capture(root, 0)
    for (let step = 1; step < steps.length; step++) {
      press!()
      for (let i = 0; i < 50 && JSON.stringify(nodes.get(card)!.props) !== JSON.stringify(expected[step]); i++) {
        await new Promise(resolve => setTimeout(resolve, 1))
      }
      expect([step, nodes.get(card)!.props]).toEqual([step, expected[step]!])
      history.capture(root, step)
    }
    expect([...nodes.values()].filter(fake => fake.kind === "roundedRectangle")).toHaveLength(1)
    const liveBefore = structuredClone(nodes.get(card))
    const writesBefore = live.length
    // A drawing is a new node; an unset or removed cornerSize is not written, so the radius form is drawn.
    for (const [seq, props] of [[2, { cornerRadius: "20", cornerSize: size }], [0, { cornerRadius: "8" }],
      [3, { cornerRadius: "20" }], [1, { cornerRadius: "0", cornerSize: size }]] as const) {
      history.show(seq)
      const drawn = nodes.get(preview!)!.children[0]!
      const shape = nodes.get(drawn)!.children[0]!
      expect([seq, nodes.get(shape)!.props]).toEqual([seq, props])
      expect(shape === card).toBe(false)
    }
    expect(nodes.get(card)).toEqual(liveBefore)
    expect(live.length).toBe(writesBefore)
  } finally {
    await Effect.runPromise(Scope.close(scope, Exit.void))
  }
})
