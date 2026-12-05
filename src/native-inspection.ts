import type * as Component from "@effect/ui/Component"
import type * as Effect from "effect/Effect"
import type { Bridge, NativeNode } from "./swiftui.js"
import { encodeResizable, encodeStyle } from "./style.js"
import schema from "../schema/style.schema.json" with { type: "json" }
import buttonControls from "../schema/button-controls.json" with { type: "json" }
import symbolLabelControls from "../schema/symbol-label-controls.json" with { type: "json" }

const nodeControls: Partial<Record<string, string[]>> = { button: Object.keys(buttonControls), symbolLabel: Object.keys(symbolLabelControls) }
import inputControls from "../schema/input-controls.json" with { type: "json" }
import layoutControls from "../schema/layout-controls.json" with { type: "json" }

export type Outcome = { _tag: "Updated" | "Failed"; seq: number } | { _tag: "Ignored"; reason: string } | { _tag: "Unknown" }

// These are the live hooks used by upstream BrowserHost.controlledInstance. Renderer.Root
// doesn't declare them. Keep the pin-sensitive shape here, feature-detect it, and never
// import private modules, synthesize a child send, or silently dispatch to its parent.
interface Instance {
  readonly path: string
  readonly component: Component.Any
  readonly closed: boolean
  readonly rendered?: RenderRecord
  readonly at?: RenderRecord
}
interface RenderRecord {
  readonly inst: Instance
  readonly v: { _tag: string; tag?: string; text?: string; props?: Record<string, unknown>; owned?: readonly { owner: Instance }[] }
  readonly node?: NativeNode
  readonly kids?: readonly RenderRecord[]
}
export interface LiveRoot {
  readonly instance: Instance
  readonly session: string
  find(id: number): Instance | undefined
  numberOf(instance: Instance): number | undefined
  dispatch(instance: Instance, message: unknown): Effect.Effect<Outcome>
}
export function liveRoot(root: object): LiveRoot | undefined {
  return "find" in root && typeof root.find === "function" && "dispatch" in root && typeof root.dispatch === "function" &&
    "numberOf" in root && typeof root.numberOf === "function" && "instance" in root && root.instance != null
    ? root as LiveRoot : undefined
}

// disabled is the committed View.disabled(true) of that render; history draws it, not the live state.
type Display = { style?: string; disabled?: true; labelsHidden?: true; modifiers?: Record<string, string> } & (
  | { kind: "stack" | "row" | "zStack" | "grid" | "gridRow" | "scroll" | "list" | "form" | "untitledGroupBox"; children: Display[] }
  | { kind: "spacer" | "divider" }
  // value is the verbatim header title.
  | { kind: "section" | "groupBox"; value: string; children: Display[] }
  | { kind: "disclosureGroup"; value: string; isExpanded: boolean; children: Display[] }
  | { kind: "sectionWithFooter"; value: string; footer: string; children: Display[] }
  | { kind: "label"; value: string; lineLimit?: number | null }
  | { kind: "text" | "markdown"; value: string }
  // bounds is the bridge wire: "" for the default, otherwise its JSON. step is "" without a step.
  | { kind: "slider"; value: string; bounds: string; step: string }
  | { kind: "button"; value: string; children: Display[] }
  | { kind: "checkbox"; value: string; checked: boolean }
  // value is the title. range is the bridge wire: "" for the default, otherwise its JSON. step defaults to 1.
  | { kind: "stepper"; value: string; stepValue: number; range: string; step: number }
  // value is the title. progress null is indeterminate; SwiftUI's default total is 1.
  | { kind: "progress"; value: string; progress: number | null; total: number }
  // value is the title. bounds, currentValueLabel and boundsLabels are bridge wires: "" when unset (Apple's default
  // 0...1, or no label slot), otherwise their JSON. They are the committed render's, never the live gauge's.
  | { kind: "gauge"; value: string; gaugeValue: number; bounds: string; currentValueLabel: string; boundsLabels: string }
  | { kind: "symbolLabel"; value: string; systemImage: string }
  | { kind: "assetImage"; name: string; resizable: string }
  // value is the title; content is the committed value text.
  | { kind: "labeledContent"; value: string; content: string }
  // value is the accessibility label override, kept so a drawing reads as the live image did.
  | { kind: "symbolImage"; value: string; systemName: string; variableValue: number | null; resizable: string
      symbolRenderingMode: string; foregroundStyles: string }
  // fill and stroke are bridge wires: "" when unset, otherwise their JSON.
  // cornerStyle is "" for SwiftUI's default.
  | { kind: "rectangle" | "circle" | "ellipse"; fill: string; stroke: string; strokeBorder: string }
  | { kind: "capsule"; fill: string; stroke: string; strokeBorder: string; cornerStyle: string }
  // cornerSize is "" when unset, otherwise its JSON; when set it takes precedence over cornerRadius.
  | { kind: "roundedRectangle"; fill: string; stroke: string; strokeBorder: string; cornerStyle: string; cornerRadius: number; cornerSize: string })
export type Match = { tag: string; instance: number; path: string; component: string }
export interface InspectionBridge {
  __suDevToolsMatch(node: NativeNode, key: string, value: string): boolean
  __suDevToolsObserve(pick: ((contains: (node: NativeNode) => boolean) => boolean) | null, resume: (() => void) | null): void
  __suDevToolsPreview(node: NativeNode | null, seq: number): boolean
}

// Only placed records: a parked child, an unmounted instance at the same path and the
// inspector's own painted copy must not be attributed to the live application.
function visit(rec: RenderRecord | undefined, f: (rec: RenderRecord, owner: Instance, tag: string) => boolean): void {
  if (!rec) return
  if (rec.node !== undefined) {
    const owners = rec.v.owned
    const owner = owners?.length ? owners.reduce((a, b) => a.path.length <= b.owner.path.length ? a : b.owner, owners[0]!.owner) : rec.inst
    if (!f(rec, owner, rec.v.tag ?? "text")) return
  }
  if (rec.kids) for (const kid of rec.kids) visit(kid, f)
  else if (rec.v._tag === "Child" && rec.inst.at === rec) visit(rec.inst.rendered, f)
}

export function findNative(root: LiveRoot, bridge: InspectionBridge, selector: string) {
  const key = selector.startsWith("#") ? "id" : selector.startsWith("label=") ? "label" : selector.startsWith("text=") ? "text" : "tag"
  const value = key === "id" ? selector.slice(1) : key === "tag" ? selector : selector.slice(key.length + 1)
  if (!value || key === "tag" && value !== "*" && !/^[a-zA-Z][\w:-]*$/.test(value)) {
    throw new Error("SwiftUI selectors: tag, *, #identifier, label=exact or text=exact. CSS is not available.")
  }
  const matches: (Match & { index: number })[] = []
  let total = 0
  visit(root.instance.rendered, (rec, owner, tag) => {
    if (key === "text" && tag !== "button" && tag !== "checkbox" && tag !== "stepper" && tag !== "label" && tag !== "markdown" && tag !== "progress" && tag !== "gauge" && tag !== "labeledContent" && tag !== "symbolLabel" && tag !== "groupBox" && tag !== "disclosureGroup" && tag !== "section" && tag !== "sectionWithFooter" && tag !== "text") return true
    if ((key !== "tag" || value === "*" || value === tag) && bridge.__suDevToolsMatch(rec.node!, key, value)) {
      const id = root.numberOf(owner)
      if (id !== undefined && total++ < 20) matches.push({ index: total - 1, tag, instance: id, path: owner.path, component: owner.component.definition.name })
    }
    return true
  })
  return { total, matches }
}
export function pickNative(root: LiveRoot, contains: (node: NativeNode) => boolean) {
  let found: Match | undefined
  visit(root.instance.rendered, (rec, owner, tag) => {
    if (!contains(rec.node!)) return false
    const instance = root.numberOf(owner)
    if (instance !== undefined) found = { tag, instance, path: owner.path, component: owner.component.definition.name }
    return true
  })
  return found
}

// The host's range and bounds wire: only lower and upper, in that order, whatever else the committed object holds.
function rangeWire(range: unknown) {
  if (range === null || typeof range !== "object" || !("lower" in range) || !("upper" in range)) return ""
  return JSON.stringify({ lower: range.lower, upper: range.upper })
}

// The host's gauge boundsLabels wire: only minimum and maximum, in that order.
function boundsLabelsWire(labels: unknown) {
  if (labels === null || typeof labels !== "object" || !("minimum" in labels) || !("maximum" in labels)) return ""
  return JSON.stringify({ minimum: labels.minimum, maximum: labels.maximum })
}

// A semantic drawing of a committed render, not an image or a replay of messages. Keep
// no closures/models/native objects; in particular never save an edit buffer or custom
// view props. Unknown widgets are reported as skipped rather than executing their code.
export function visualHistory(bridge: Bridge & InspectionBridge) {
  const entries = new Map<number, { json: string; skipped: string[]; size: number }>()
  let bytes = 0
  function capture(root: LiveRoot, seq: number) {
    if (root.instance.closed || entries.has(seq)) return
    const skipped = new Set<string>()
    let nodes = 0, units = 0
    const displays = (rec: RenderRecord | undefined, output: Display[]) => {
      if (!rec || nodes > 2048 || units > 32_768) return
      if (!rec.node) {
        if (rec.kids) for (const kid of rec.kids) displays(kid, output)
        else if (rec.v._tag === "Child" && rec.inst.at === rec) displays(rec.inst.rendered, output)
        return
      }
      ++nodes
      const kind = rec.v.tag ?? "text", props = rec.v.props
      let display: Display
      switch (kind) {
        case "spacer": case "divider": display = { kind }; break
        case "row": case "stack": case "zStack": case "grid": case "gridRow": case "scroll": case "list": case "form": case "untitledGroupBox": {
          const children: Display[] = []
          for (const kid of rec.kids ?? []) displays(kid, children)
          display = { kind, children }
          if (kind === "form" && typeof props?.formStyle === "string") display.modifiers = { formStyle: props.formStyle }
          if (kind === "list" && Array.isArray(props?.rowIDs)) {
            display.modifiers = { rowIDs: JSON.stringify(props.rowIDs), selection: String(props.selection ?? "") }
          }
          if (kind === "scroll" && props?.axis) display.modifiers = { axis: String(props.axis) }
          break
        }
        case "disclosureGroup": {
          const isExpanded = props?.isExpanded === true, children: Display[] = []
          const composed = props?.label === "firstChild"
          for (const kid of isExpanded ? rec.kids ?? [] : composed ? rec.kids?.slice(0, 1) ?? [] : []) displays(kid, children)
          display = { kind, value: String(props?.title ?? ""), isExpanded, children }
          if (composed) display.modifiers = { label: "firstChild" }
          break
        }
        case "groupBox": case "section": {
          const children: Display[] = []
          for (const kid of rec.kids ?? []) displays(kid, children)
          display = { kind, value: String(props?.title ?? ""), children }
          break
        }
        case "sectionWithFooter": {
          const children: Display[] = []
          for (const kid of rec.kids ?? []) displays(kid, children)
          display = { kind, value: String(props?.title ?? ""), footer: String(props?.footer ?? ""), children }
          units += display.footer.length
          break
        }
        case "button": {
          const children: Display[] = []
          for (const kid of rec.kids ?? []) displays(kid, children)
          display = { kind, value: String(props?.title ?? ""), children }
          break
        }
        case "checkbox": display = { kind, value: String(props?.title ?? ""), checked: props?.checked === true }; break
        case "slider": display = { kind, value: String(props?.value ?? 0), bounds: rangeWire(props?.bounds),
          step: typeof props?.step === "number" ? String(props.step) : "" }; break
        case "stepper": display = { kind, value: String(props?.title ?? ""), stepValue: typeof props?.value === "number" ? props.value : 0,
          range: rangeWire(props?.range), step: typeof props?.step === "number" ? props.step : 1 }; break
        case "gauge": display = { kind, value: String(props?.title ?? ""), gaugeValue: typeof props?.value === "number" ? props.value : 0,
          bounds: rangeWire(props?.bounds),
          currentValueLabel: typeof props?.currentValueLabel === "string" ? JSON.stringify(props.currentValueLabel) : "",
          boundsLabels: boundsLabelsWire(props?.boundsLabels) }
          units += display.currentValueLabel.length + display.boundsLabels.length
          break
        case "progress": display = { kind, value: String(props?.title ?? ""),
          progress: typeof props?.value === "number" ? props.value : null, total: typeof props?.total === "number" ? props.total : 1 }; break
        case "symbolLabel": display = { kind, value: String(props?.title ?? ""), systemImage: String(props?.systemImage ?? "") }; break
        case "assetImage":
          display = { kind, name: String(props?.name ?? ""), resizable: encodeResizable(props?.resizable) }
          units += display.name.length + display.resizable.length
          break
        case "labeledContent":
          display = { kind, value: String(props?.title ?? ""), content: String(props?.value ?? "") }
          units += display.content.length
          break
        case "symbolImage": display = { kind, value: String(props?.accessibilityLabel ?? ""), systemName: String(props?.systemName ?? ""),
          variableValue: typeof props?.variableValue === "number" ? props.variableValue : null, resizable: encodeResizable(props?.resizable),
          symbolRenderingMode: typeof props?.symbolRenderingMode === "string" ? props.symbolRenderingMode : "",
          foregroundStyles: props?.foregroundStyles === undefined ? "" : JSON.stringify(props.foregroundStyles) }; break
        case "label": display = { kind, value: String(props?.value ?? "") }
          if (typeof props?.fontFamily === "string") display.modifiers = { fontFamily: props.fontFamily }
          if (typeof props?.fontSize === "number") (display.modifiers ??= {}).fontSize = String(props.fontSize)
          if (typeof props?.lineLimit === "number" || props?.lineLimit === null) display.lineLimit = props.lineLimit
          break
        case "text": display = { kind, value: String(rec.v.text ?? "") }; break
        case "markdown": display = { kind, value: String(props?.source ?? "") }; break
        // Committed props already passed the host's checks; the drawing replays the same bridge writes.
        case "rectangle": case "capsule": case "circle": case "ellipse": case "roundedRectangle": {
          const wire = (value: unknown) => value === undefined ? "" : JSON.stringify(value)
          const shape = { fill: wire(props?.fill), stroke: wire(props?.stroke), strokeBorder: wire(props?.strokeBorder) }
          const cornerStyle = typeof props?.cornerStyle === "string" ? props.cornerStyle : ""
          display = kind === "roundedRectangle"
            ? { kind, ...shape, cornerStyle, cornerRadius: typeof props?.cornerRadius === "number" ? props.cornerRadius : 0,
              cornerSize: wire(props?.cornerSize) }
            : kind === "capsule" ? { kind, ...shape, cornerStyle } : { kind, ...shape }
          break
        }
        default:
          skipped.add(rec.inst.path)
          display = { kind: "label", value: `[${kind} not painted]` }
          break
      }
      if (kind === display.kind && kind !== "text" && props?.style !== undefined) {
        display.style = encodeStyle(kind, props.style)
        units += display.style.length
      }
      if (kind === display.kind && Object.hasOwn(schema["x-text-label-kinds"], kind)) {
        for (const key of Object.keys(schema["x-label-modifiers"])) {
          if (props?.[key] !== undefined) (display.modifiers ??= {})[key] = String(props[key])
        }
      }
      // SDK-snapshot controls: each wire is its string value.
      if (kind === display.kind && Object.hasOwn(nodeControls, kind)) {
        for (const key of nodeControls[kind]!) {
          const wire = props?.[key]
          if (typeof wire === "string") (display.modifiers ??= {})[key] = wire
        }
      }
      for (const [key, kinds] of Object.entries(inputControls)) {
        if (kind === display.kind && Object.hasOwn(kinds, kind) && typeof props?.[key] === "string") (display.modifiers ??= {})[key] = props[key]
      }
      for (const [key, kinds] of Object.entries(layoutControls)) {
        if (kind === display.kind && Object.hasOwn(kinds, kind) && props?.[key] !== undefined) {
          (display.modifiers ??= {})[key] = String(props[key])
        }
      }
      for (const key of ["disabled", "labelsHidden"] as const) {
        if (kind === display.kind && Object.hasOwn(schema["x-node-props"][key], kind) && props?.[key] === true) display[key] = true
      }
      units += "value" in display ? display.value.length : "fill" in display ? display.fill.length + display.stroke.length + display.strokeBorder.length +
        ("cornerSize" in display ? display.cornerSize.length : 0) : 0
      output.push(display)
      if (kind.startsWith("custom:") && rec.kids) for (const kid of rec.kids) displays(kid, output)
    }
    const elements: Display[] = []
    displays(root.instance.rendered, elements)
    if (nodes > 2048 || units > 32_768 || !elements.length) return
    const json = JSON.stringify(elements), size = json.length * 2 + [...skipped].reduce((n, path) => n + path.length * 2, 0)
    if (size > 128 * 1024) return
    entries.set(seq, { json, skipped: [...skipped], size })
    bytes += size
    for (const [key, entry] of entries) {
      if (entries.size <= 64 && bytes <= 1024 * 1024) break
      entries.delete(key); bytes -= entry.size
    }
  }
  function draw(item: Display): NativeNode {
    const node = bridge.__suCreate(item.kind, "value" in item ? item.value : "")
    if (item.style !== undefined) bridge.__suSet(node, "style", item.style)
    if (item.disabled) bridge.__suSet(node, "disabled", "true")
    if (item.labelsHidden) bridge.__suSet(node, "labelsHidden", "true")
    if (item.kind === "label" && item.lineLimit !== undefined) bridge.__suSet(node, "lineLimit", String(item.lineLimit))
    if (item.modifiers) for (const [key, wire] of Object.entries(item.modifiers)) bridge.__suSet(node, key, wire)
    if (item.kind === "sectionWithFooter") bridge.__suSet(node, "footer", item.footer)
    if (item.kind === "slider") {
      if (item.bounds !== "") bridge.__suSet(node, "bounds", item.bounds)
      if (item.step !== "") bridge.__suSet(node, "step", item.step)
      bridge.__suSet(node, "value", item.value)
    }
    if (item.kind === "checkbox") bridge.__suSet(node, "checked", String(item.checked))
    if (item.kind === "disclosureGroup") bridge.__suSet(node, "isExpanded", String(item.isExpanded))
    if (item.kind === "stepper") {
      if (item.range !== "") bridge.__suSet(node, "range", item.range)
      bridge.__suSet(node, "step", String(item.step))
      bridge.__suSet(node, "value", String(item.stepValue))
    }
    if (item.kind === "gauge") {
      if (item.bounds !== "") bridge.__suSet(node, "bounds", item.bounds)
      if (item.currentValueLabel !== "") bridge.__suSet(node, "currentValueLabel", item.currentValueLabel)
      if (item.boundsLabels !== "") bridge.__suSet(node, "boundsLabels", item.boundsLabels)
      bridge.__suSet(node, "value", String(item.gaugeValue))
    }
    if (item.kind === "progress") {
      bridge.__suSet(node, "value", item.progress === null ? "" : String(item.progress))
      bridge.__suSet(node, "total", String(item.total))
    }
    if (item.kind === "symbolLabel") bridge.__suSet(node, "systemImage", item.systemImage)
    if (item.kind === "assetImage") {
      bridge.__suSet(node, "name", item.name)
      bridge.__suSet(node, "resizable", item.resizable)
    }
    if (item.kind === "labeledContent") bridge.__suSet(node, "value", item.content)
    if (item.kind === "symbolImage") {
      bridge.__suSet(node, "systemName", item.systemName)
      bridge.__suSet(node, "accessibilityLabel", item.value)
      bridge.__suSet(node, "variableValue", item.variableValue === null ? "" : String(item.variableValue))
      bridge.__suSet(node, "resizable", item.resizable)
      bridge.__suSet(node, "symbolRenderingMode", item.symbolRenderingMode)
      bridge.__suSet(node, "foregroundStyles", item.foregroundStyles)
    }
    if ("fill" in item && item.fill !== "") bridge.__suSet(node, "fill", item.fill)
    if ("stroke" in item && item.stroke !== "") bridge.__suSet(node, "stroke", item.stroke)
    if ("strokeBorder" in item && item.strokeBorder !== "") bridge.__suSet(node, "strokeBorder", item.strokeBorder)
    if (item.kind === "roundedRectangle") {
      bridge.__suSet(node, "cornerRadius", String(item.cornerRadius))
      if (item.cornerSize !== "") bridge.__suSet(node, "cornerSize", item.cornerSize)
    }
    if ("cornerStyle" in item && item.cornerStyle !== "") bridge.__suSet(node, "cornerStyle", item.cornerStyle)
    if ("children" in item) for (const child of item.children) bridge.__suInsert(node, draw(child), null)
    return node
  }
  return { capture, show(seq: number) {
    const entry = entries.get(seq)
    if (!entry) throw new Error(`No retained native render committed at #${seq}; intermediate or oversized renders cannot be shown.`)
    const wrapper = draw({ kind: "stack", children: JSON.parse(entry.json) })
    if (!bridge.__suDevToolsPreview(wrapper, seq)) throw new Error("The SwiftUI surface is not visible in a window.")
    return { fellBack: [], fallbacks: [], skipped: entry.skipped }
  }, resume() { bridge.__suDevToolsPreview(null, 0) } }
}
