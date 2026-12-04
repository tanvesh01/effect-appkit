import "./runtime.js"
import * as Component from "@effect/ui/Component"
import * as Renderer from "@effect/ui/Renderer"
import * as View from "@effect/ui/View"
import * as Cause from "effect/Cause"
import * as Context from "effect/Context"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Fiber from "effect/Fiber"
import * as Scope from "effect/Scope"
import { type DevToolsBridge, hasDevTools, withDevTools } from "./devtools.js"
import { color as isStyleColor, cornerSize, encodeResizable, encodeStyle, shapeStroke, type ImageResizable, type StyleProps } from "./style.js"
import type { StyleAlignment, StyleColor } from "./style-wire.js"
import type { ChromeItem, ChromeMenu, ChromePicker, ChromeToolbar } from "./chrome-wire.js"
import schema from "../schema/style.schema.json" with { type: "json" }
import buttonControls from "../schema/button-controls.json" with { type: "json" }
import presentationControls from "../schema/presentation-controls.json" with { type: "json" }
import symbolLabelControls from "../schema/symbol-label-controls.json" with { type: "json" }
import inputControls from "../schema/input-controls.json" with { type: "json" }
import layoutControls from "../schema/layout-controls.json" with { type: "json" }

export { defineStyles, type ImageResizable } from "./style.js"
export type { StyleColor, StyleWire } from "./style-wire.js"

/** JavaScriptCore exports native objects, not indexes into a node registry. */
export interface NativeNode { readonly _nativeNode: unique symbol }
type CustomKind = `custom:${string}`
type Kind = "root" | "text" | keyof Tags<never> | CustomKind

function isCustom(tag: string): tag is CustomKind {
  return tag.startsWith("custom:")
}

export interface Bridge extends Partial<DevToolsBridge> {
  readonly __suRoot: NativeNode
  __suCreate(kind: Kind, value: string): NativeNode
  __suInsert(parent: NativeNode, node: NativeNode, before: NativeNode | null): void
  __suRemove(node: NativeNode): void
  __suSet(node: NativeNode, key: string, value: string): void
  __suOnClose?(release: () => Promise<void>): () => void
  __suCopyText?(text: string): boolean
  __suListen(node: NativeNode, callback: ((payload?: unknown, channel?: true | "submit" | "sort" | "accessibilityAction") => void) | null): void
}

export class SwiftUI extends Context.Service<SwiftUI, Bridge>()("effect-swiftui/SwiftUI") {}

declare module "@effect/ui/Command" {
  interface FrameworkServices { readonly SwiftUI: SwiftUI }
}

/** Write-only clipboard access. The host never exposes existing pasteboard contents. */
export const copyText = (text: string) => SwiftUI.use(bridge => Effect.sync(() => bridge.__suCopyText?.(text) === true))

interface Control<Msg, Props, Events, R = never> extends View.ElementBuilder<Msg, R, Events & Pick<{ accessibilityAction: string }, Extract<keyof Props, "accessibilityAction">>, NativeNode> {
  readonly "~With"?: Control<Msg, Props, Events, R | this["~Add"]>
  prop<K extends keyof Props & string>(key: K, value: Props[K]): this
  prop(key: "accessibilityIdentifier", value: string): this
}
interface Layout<Msg, Props, Events = {}, R = never> extends View.ContainerBuilder<Msg, R, Events, NativeNode> {
  readonly "~With"?: Layout<Msg, Props, Events, R | this["~Add"]>
  prop<K extends keyof Props & string>(key: K, value: Props[K]): this
  prop(key: "accessibilityIdentifier", value: string): this
}
// A Section is not a box or an accessibility element: an identifier or style would reach each of its rows.
interface SectionBuilder<Msg, R = never> extends View.ContainerBuilder<Msg, R, {}, NativeNode> {
  readonly "~With"?: SectionBuilder<Msg, R | this["~Add"]>
  prop(key: "title", value: string): this
}
interface GridRowBuilder<Msg, R = never> extends View.ContainerBuilder<Msg, R, {}, NativeNode> {
  readonly "~With"?: GridRowBuilder<Msg, R | this["~Add"]>
  prop(key: "alignment", value: keyof typeof layoutControls.alignment.gridRow | undefined): this
}
interface FootedSectionBuilder<Msg, R = never> extends View.ContainerBuilder<Msg, R, {}, NativeNode> {
  readonly "~With"?: FootedSectionBuilder<Msg, R | this["~Add"]>
  prop(key: "title" | "footer", value: string): this
}
type PresentationKind = keyof NodeProps["isPresented"]
type PresentationProps<K extends PresentationKind> = Omit<BuiltInProps<K>, "style">
interface PresentationBuilder<Msg, K extends PresentationKind, R = never> extends View.ContainerBuilder<Msg, R, { dismissed: undefined }, NativeNode> {
  readonly "~With"?: PresentationBuilder<Msg, K, R | this["~Add"]>
  prop<P extends keyof PresentationProps<K> & string>(key: P, value: PresentationProps<K>[P]): this
}
const shortcutKeys = [
  "return", "escape", "space", "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
  "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
  "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"
] as const
const shortcutModifiers = ["command", "option", "control", "shift"] as const
export type KeyboardShortcut = {
  readonly key: typeof shortcutKeys[number]
  readonly modifiers?: readonly (typeof shortcutModifiers[number])[]
}
type FocusProps = { focused: boolean }
// Only leaves with a SwiftUI-owned accessibility element. Layouts and the
// platform text editor must not attach a hint to a wrapper or its children.
type HintProps = { accessibilityHint: string | undefined }
type ButtonProps = FocusProps & HintProps & { title: string; keyboardShortcut: KeyboardShortcut }
// Node props that are not style fields. The schema's x-node-props lists the kinds that accept each one; the TS types,
// this host's check and Swift's NodePropControls all derive from that list. SwiftUI owns what the prop does.
// View.disabled(_:). SwiftUI combines it with every ancestor, so `false` cannot re-enable inside a disabled
// container or host; undefined is false.
type NodeProps = typeof schema["x-node-props"] & typeof buttonControls & typeof presentationControls & typeof symbolLabelControls & typeof schema["x-node-props"] & typeof inputControls & typeof layoutControls
export type TableColumn<Key extends string = string> = { readonly id: Key; readonly title: string }
export type TableRow<Key extends string = string> = { readonly id: string; readonly cells: Readonly<Record<Key, string>> }
export type TableSort<Key extends string = string> = { readonly column: Key; readonly ascending: boolean }
/** Metadata for a user-selected local file, not a read handle or a persistent sandbox grant. */
export type LocalFileReference = { readonly name: string; readonly url: string }

function isLocalFileReference(value: unknown): value is LocalFileReference {
  return value !== null && typeof value === "object" && "name" in value && typeof value.name === "string" &&
    "url" in value && typeof value.url === "string" && value.url.startsWith("file://")
}
type RelativeFrame = { readonly axis: "horizontal" | "vertical"; readonly fraction: number; readonly min: number; readonly max: number }
type ScrollRequest = { readonly anchor: string; readonly sequence: number }
// A true entry specifies eligibility only; these node props carry different wire types.
// Older kinds own their `value` by hand; x-node-props lists only the kinds whose value is a contract prop.
type NodeValues = { disabled: boolean; labelsHidden: boolean; isExpanded: boolean; isPresented: boolean; title: string; message: string; lineLimit: number | null; currentValueLabel: string; boundsLabels: GaugeBoundsLabels; placeholder: string; value: string
  bounds: GaugeBounds; step: number
  accessibilityLabel: string; accessibilityAction: string
  accessibilityHeading: boolean; textSelectable: boolean; fontSize: number; fontFamily: string
  horizontalSpacing: number; verticalSpacing: number; minLength: number
  relativeFrame: RelativeFrame; scrollTo: ScrollRequest; scrollAnchor: string
  contextMenu: ReadonlyArray<{ readonly id: string; readonly title: string }>; help: string
  columns: readonly TableColumn[]; rows: readonly TableRow[]; sort: TableSort; selection: string
  presentationDetents: readonly PresentationDetent[] }
type LabelModifiers = typeof schema["x-label-modifiers"]
type LabelProps = { [K in keyof LabelModifiers]: (LabelModifiers[K] extends { cases: infer Cases } ? keyof Cases :
  LabelModifiers[K] extends { number: unknown } ? number : boolean) | undefined }
type BuiltInProps<Kind extends string, Axis extends StyleAlignment = never> = StyleProps<Kind, Axis> &
  (Kind extends keyof typeof schema["x-text-label-kinds"] ? LabelProps : {}) &
  { [P in keyof NodeProps as Kind extends keyof NodeProps[P] ? P : never]:
    (P extends keyof NodeValues ? NodeValues[P] : keyof NodeProps[P][Kind & keyof NodeProps[P]]) | undefined }
// Enumerated node props: each eligible kind maps to its { value: true } set; undefined clears to the empty wire.
const nodeProps: Record<string, Record<string, unknown>> = { ...schema["x-node-props"], ...buttonControls, ...presentationControls, ...symbolLabelControls, ...layoutControls }
// Generated input values; a prop such as controlSize may also list button, so merge the kinds of a shared key.
for (const [key, kinds] of Object.entries(inputControls)) nodeProps[key] = { ...nodeProps[key], ...kinds }
function enumValues(kind: string, key: string): object | undefined {
  if (!Object.hasOwn(nodeProps, key) || !Object.hasOwn(nodeProps[key]!, kind)) return undefined
  const values = nodeProps[key]![kind]
  return typeof values === "object" && values !== null ? values : undefined
}
/**
 * Button(role:action:label:). Undefined passes a nil role. close and confirm require macOS 26 / iOS 26.
 */
export type ButtonRole = keyof NodeProps["role"]["button"]
/** SwiftUI submitLabel(_:). Clearing selects the stock Return label; the submit event is independent. */
export type SubmitLabel = keyof NodeProps["submitLabel"]["textField"]
/** A stock PresentationDetent. A sheet takes a nonempty set; undefined restores the system's large detent. */
export type PresentationDetent = keyof NodeProps["presentationDetents"]["sheet"]
/**
 * Stepper(_:value:in:step:onEditingChanged:) with a verbatim String title (the StringProtocol overload) and Int values.
 * `range` is the ClosedRange bounds; undefined is the whole safe-integer range, so every value the stepper reports is
 * exact in JavaScript. `step` is a positive integer; undefined is Apple's default step of 1. Range, step and value are
 * checked alone, so a patch may write them in any order; SwiftUI decides what an increment does with a value outside
 * the range.
 */
export type StepperRange = { readonly lower: number; readonly upper: number }
type StepperProps = HintProps & BuiltInProps<"stepper"> & { title: string; value: number; range: StepperRange | undefined; step: number | undefined }
function stepperRange(value: unknown): value is StepperRange {
  return value !== null && typeof value === "object" && "lower" in value && "upper" in value &&
    Number.isSafeInteger(value.lower) && Number.isSafeInteger(value.upper) && Number(value.lower) <= Number(value.upper)
}
// SwiftUI ProgressView(value:total:label:). An undefined value is indeterminate; SwiftUI pins a value above total.
type ProgressProps = HintProps & BuiltInProps<"progress"> & { title: string; value: number | undefined; total: number }
/** Bounds for Gauge(value:in:label:) and Slider(value:in:). Omit to use SwiftUI's default range of 0...1. */
export type GaugeBounds = { readonly lower: number; readonly upper: number }
/**
 * Verbatim minimumValueLabel and maximumValueLabel text. Apple takes both slots together, as one BoundsLabel type, in
 * Gauge(value:in:label:currentValueLabel:minimumValueLabel:maximumValueLabel:) (macOS 13, iOS 16).
 */
export type GaugeBoundsLabels = { readonly minimum: string; readonly maximum: string }
type GaugeProps = HintProps & BuiltInProps<"gauge"> & { title: string; value: number }
function gaugeBounds(value: unknown): value is GaugeBounds {
  return value !== null && typeof value === "object" && "lower" in value && "upper" in value &&
    typeof value.lower === "number" && typeof value.upper === "number" &&
    Number.isFinite(value.lower) && Number.isFinite(value.upper) && value.lower < value.upper
}
/**
 * Slider(value:in:), or Slider(value:in:step:) while `step` is set. `bounds` defaults to SwiftUI's 0...1; `step` is a
 * finite number > 0. Value, bounds and step are checked alone, so a patch may write them in any order. Setting or
 * clearing `step` selects the other initializer.
 */
type SliderProps = FocusProps & HintProps & BuiltInProps<"slider"> & { value: number }
// SwiftUI Label(_:systemImage:) with a verbatim title. systemImage names an SF Symbol, not an asset.
type SymbolLabelProps = HintProps & BuiltInProps<"symbolLabel"> & { title: string; systemImage: string }
// SwiftUI Image(systemName:). accessibilityLabel replaces the label SwiftUI derives from the symbol.
// variableValue selects Image(systemName:variableValue:); Apple documents 0...1. Undefined keeps Image(systemName:).
type SymbolImageProps = HintProps & BuiltInProps<"symbolImage"> &
  { systemName: string; variableValue: number | undefined; resizable: ImageResizable | undefined
    foregroundStyles: SymbolForegroundStyles | undefined }
/**
 * Image.symbolRenderingMode(_:). Undefined leaves the image unmodified, so it inherits the surrounding mode.
 * Set foregroundStyles to request palette rendering without an explicit mode.
 */
export type SymbolRenderingMode = keyof NodeProps["symbolRenderingMode"]["symbolImage"]
export type SymbolForegroundStyles = readonly [StyleColor, StyleColor] | readonly [StyleColor, StyleColor, StyleColor]
// Apple takes any String and the installed OS decides which names exist, so no name grammar is
// enforced: an unknown name draws nothing, as in SwiftUI. "" clears the symbol.
const symbolKeys: Partial<Record<string, string>> = { symbolLabel: "systemImage", symbolImage: "systemName" }
// Stock SwiftUI shapes filled with one solid color, or the inherited foreground style when `fill` is undefined.
// `fill` paints the shape itself; `style.fill` still paints the box behind it, as on every built-in.
// `stroke` is Shape.stroke(_:lineWidth:): centered on the shape's path, so half of it lies outside the shape,
// unlike style.border (an inset strokeBorder of the box). A stroke without a fill draws no fill, as in SwiftUI;
// with both, the fill is drawn first and the stroke over it.
export type ShapeStroke = { color: StyleColor; lineWidth: number; lineCap?: keyof typeof schema["x-shape-stroke"]["lineCap"];
  lineJoin?: keyof typeof schema["x-shape-stroke"]["lineJoin"]; miterLimit?: number; dash?: readonly number[]; dashPhase?: number }
type ShapeProps<K extends ShapeKind> = BuiltInProps<K> & { fill: StyleColor | undefined; stroke: ShapeStroke | undefined; strokeBorder: ShapeStroke | undefined }
// The cases of SwiftUI's RoundedCornerStyle. `style` already names the box style prop.
type CornerStyleProps = { cornerStyle: "circular" | "continuous" | undefined }
const shapeKinds = ["rectangle", "roundedRectangle", "capsule", "circle", "ellipse"] as const
type ShapeKind = typeof shapeKinds[number]
function isShape(kind: Kind): kind is ShapeKind {
  return shapeKinds.some(shape => shape === kind)
}

function encodeShortcut(value: unknown): string {
  if (value === undefined) return ""
  if (value === null || typeof value !== "object" || !("key" in value) ||
      !shortcutKeys.some(key => key === value.key)) {
    throw new TypeError("SwiftUI: shortcut key must be a lowercase letter, digit, return, escape, or space")
  }
  const modifiers = "modifiers" in value ? value.modifiers : undefined
  if (modifiers !== undefined && (!Array.isArray(modifiers) ||
      !modifiers.every(m => shortcutModifiers.some(valid => valid === m)))) {
    throw new TypeError("SwiftUI: shortcut modifiers must be command, option, control, or shift")
  }
  return JSON.stringify({ key: value.key, modifiers: modifiers ?? [] })
}

// Single-line fields use their verbatim placeholder as title and prompt. Even masked entries emit ordinary strings.
const fields = schema["x-single-line-fields"]
type Tags<Msg> = {
  readonly [K in keyof typeof fields.kinds]: Control<Msg, FocusProps & BuiltInProps<K>, Record<keyof typeof fields.stringEvents, string>>
} & {
  readonly [K in PresentationKind]: PresentationBuilder<Msg, K>
} & {
  readonly spacer: Control<Msg, BuiltInProps<"spacer">, {}>
  readonly divider: Control<Msg, BuiltInProps<"divider">, {}>
  readonly stack: Layout<Msg, BuiltInProps<"stack", "leading" | "center" | "trailing">>
  readonly row: Layout<Msg, BuiltInProps<"row", "top" | "center" | "bottom">, {
    mouseenter: undefined; mouseleave: undefined; contextAction: string; drop: readonly LocalFileReference[]
  }>
  readonly zStack: Layout<Msg, BuiltInProps<"zStack", StyleAlignment>>
  readonly grid: Layout<Msg, BuiltInProps<"grid">>
  readonly gridRow: GridRowBuilder<Msg>
  /** Dynamic native columns on macOS 14.4+/iOS 17.4+. Rows are already filtered and sorted by the model. */
  readonly table: Control<Msg, BuiltInProps<"table">, { select: string | null; sort: TableSort }>
  /** First child is the persistent root. Each route has one further keyed child, in path order. */
  readonly navigationStack: Layout<Msg, BuiltInProps<"navigationStack"> & { path: readonly string[] | undefined }, { back: readonly string[] }>
  /** One keyed child per tab, in descriptor order. Only model writes change the selected ID. */
  readonly tabView: Layout<Msg, BuiltInProps<"tabView"> & {
    tabs: ReadonlyArray<{ readonly id: string; readonly title: string; readonly systemImage?: string }> | undefined; selection: string | undefined
  }, { select: string }>
  readonly scroll: Layout<Msg, BuiltInProps<"scroll"> & { followBottom: boolean }>
  /** Without rowIDs, a plain list of rows or sections. For single selection, key each direct row by its corresponding ID. */
  readonly list: Layout<Msg, BuiltInProps<"list"> & { rowIDs: readonly string[] | undefined }, { select: string | null }>
  /** Form(content:): SwiftUI lays out the Effect-owned children with formStyle, or the inherited style when it is undefined. */
  readonly form: Layout<Msg, BuiltInProps<"form">>
  /** GroupBox(_:content:) with a verbatim StringProtocol title and Effect-owned children. */
  readonly groupBox: Layout<Msg, BuiltInProps<"groupBox"> & { title: string }>
  /** GroupBox(content:) with no label. An empty title on groupBox still selects the titled initializer. */
  readonly untitledGroupBox: Layout<Msg, BuiltInProps<"untitledGroupBox">>
  /** A verbatim title, or label: "firstChild" for a composed header followed by detail children. */
  readonly disclosureGroup: Layout<Msg, BuiltInProps<"disclosureGroup"> & { title: string }, { change: boolean }>
  /**
   * Section(_:content:) with a StringProtocol title: a verbatim header over Effect-owned rows. Only directly in a list or form.
   * "" draws an empty header; no footer, collapsing, style or identifier.
   */
  readonly section: SectionBuilder<Msg>
  /** A list or form section with a persistent Text footer. Use section for no footer; an empty string is a present footer. */
  readonly sectionWithFooter: FootedSectionBuilder<Msg>
  readonly textEditor: Control<Msg, FocusProps & BuiltInProps<"textEditor"> & { value: string }, { change: string; submit: string }>
  readonly fileImporter: Control<Msg, BuiltInProps<"fileImporter"> & { title: string }, { select: LocalFileReference }>
  /** Children form the label; title is the fallback and the title of a native dialog action. */
  readonly button: Layout<Msg, ButtonProps & BuiltInProps<"button">, { press: undefined; accessibilityAction: string }>
  readonly checkbox: Control<Msg, ButtonProps & BuiltInProps<"checkbox"> & { checked: boolean }, { change: boolean }>
  readonly stepper: Control<Msg, StepperProps, { change: number }>
  readonly slider: Control<Msg, SliderProps, { change: number }>
  readonly label: Control<Msg, HintProps & BuiltInProps<"label"> & { value: string }, {}>
  readonly markdown: Control<Msg, BuiltInProps<"markdown"> & { source: string | undefined }, {}>
  readonly progress: Control<Msg, ProgressProps, {}>
  readonly gauge: Control<Msg, GaugeProps, {}>
  /**
   * LabeledContent(_:value:) with S1, S2: StringProtocol (macOS 13, iOS 16): a verbatim Text title and value, never
   * localized or Markdown. The LocalizedStringKey and LocalizedStringResource title overloads are not bound.
   * Undefined writes an empty string. SwiftUI's LabeledContentStyle decides the layout.
   */
  readonly labeledContent: Control<Msg, BuiltInProps<"labeledContent"> & { title: string }, {}>
  readonly symbolLabel: Control<Msg, SymbolLabelProps, {}>
  readonly symbolImage: Control<Msg, SymbolImageProps, {}>
  /** Image(_:bundle:) uses the main bundle for both the image and its localized accessibility label. */
  readonly assetImage: Control<Msg, BuiltInProps<"assetImage"> & { name: string | undefined; resizable: ImageResizable | undefined }, {}>
  readonly rectangle: Control<Msg, ShapeProps<"rectangle">, {}>
  /**
   * RoundedRectangle(cornerRadius:style:), or RoundedRectangle(cornerSize:style:) while cornerSize is set.
   * cornerSize takes precedence over cornerRadius whatever order they are written in, so switching forms in one
   * patch never passes through an error. An undefined cornerStyle omits `style:`, keeping SwiftUI's default.
   */
  readonly roundedRectangle: Control<Msg, ShapeProps<"roundedRectangle"> & CornerStyleProps &
    { cornerRadius: number; cornerSize: { width: number; height: number } | undefined }, {}>
  /** Capsule(style:). An undefined cornerStyle omits `style:`, keeping SwiftUI's default. */
  readonly capsule: Control<Msg, ShapeProps<"capsule"> & CornerStyleProps, {}>
  readonly circle: Control<Msg, ShapeProps<"circle">, {}>
  readonly ellipse: Control<Msg, ShapeProps<"ellipse">, {}>
}
export interface Elements extends View.Elements {
  readonly Tags: Tags<this["Msg"]>
  readonly Host: SwiftUI
}
export const vocabulary: View.Vocabulary<Elements> = {
  name: "swiftui",
  tags: {
    ...Object.fromEntries(Object.keys(schema["x-containers"]).filter(kind => kind !== "root")
      .map(kind => [kind, new View.ContainerBuilder(kind)])),
    spacer: new View.ElementBuilder("spacer"),
    divider: new View.ElementBuilder("divider"),
    table: new View.ElementBuilder("table"),
    ...Object.fromEntries(Object.keys(fields.kinds).map(kind => [kind, new View.ElementBuilder(kind)])),
    textEditor: new View.ElementBuilder("textEditor"),
    fileImporter: new View.ElementBuilder("fileImporter"),
    checkbox: new View.ElementBuilder("checkbox"),
    slider: new View.ElementBuilder("slider"),
    stepper: new View.ElementBuilder("stepper"),
    label: new View.ElementBuilder("label"),
    markdown: new View.ElementBuilder("markdown"),
    progress: new View.ElementBuilder("progress"),
    gauge: new View.ElementBuilder("gauge"),
    labeledContent: new View.ElementBuilder("labeledContent"),
    symbolLabel: new View.ElementBuilder("symbolLabel"),
    symbolImage: new View.ElementBuilder("symbolImage"),
    assetImage: new View.ElementBuilder("assetImage"),
    rectangle: new View.ElementBuilder("rectangle"),
    roundedRectangle: new View.ElementBuilder("roundedRectangle"),
    capsule: new View.ElementBuilder("capsule"),
    circle: new View.ElementBuilder("circle"),
    ellipse: new View.ElementBuilder("ellipse")
  },
  textParents: Object.entries(schema["x-containers"]).filter(([, acceptsText]) => acceptsText).map(([kind]) => kind)
}
/** Defines an Effect UI component with the SwiftUI element and event vocabulary. */
export const component = Component.withElements(vocabulary)

/** A leaf supplied by the embedding app. Props and native events must be JSON values. */
export function defineNativeView<Props, Event = never>(name: string) {
  if (!name) throw new Error("SwiftUI: a custom view needs a name")
  const base = new View.ElementBuilder<never, never, { event: Event }, NativeNode>(`custom:${name}`)
  return <Msg = never>(props: Props, onEvent?: (event: Event) => Msg | undefined): Control<Msg, { props: Props }, { event: Event }> =>
    View.withFields(base, { props: { props }, handlers: onEvent === undefined ? base.handlers : { event: onEvent } })
}

/** A native layout whose child views and their lifetimes belong to the Effect renderer. */
export function defineNativeContainer<Props, Event = never>(name: string) {
  if (!name) throw new Error("SwiftUI: a custom container needs a name")
  const base = new View.ContainerBuilder<never, never, { event: Event }, NativeNode>(`custom:${name}`)
  return <Msg = never>(props: Props, onEvent?: (event: Event) => Msg | undefined): View.ContainerBuilder<Msg, never, { event: Event }, NativeNode> =>
    View.withFields(base, { props: { props }, handlers: onEvent === undefined ? base.handlers : { event: onEvent } })
}

// One props write carries the selection and all options. Swift never observes a partial update.
type ChromeProps<P> = Omit<P, "items"> & { readonly items: readonly ChromeItem[] }
function chromeProps<P extends ChromeProps<ChromeToolbar>>(props: P): P {
  const ids = new Set<string>()
  for (const { id, title } of props.items) {
    if (!isPageID(id) || ids.has(id) || !title.trim()) throw new TypeError("SwiftUI: chrome items need unique NFC IDs and nonblank titles")
    ids.add(id)
  }
  if ("title" in props && (typeof props.title !== "string" || !props.title.trim())) throw new TypeError("SwiftUI: chrome needs a title")
  if ("selection" in props && (typeof props.selection !== "string" || !ids.has(props.selection))) throw new TypeError("SwiftUI: picker selection must match an item ID")
  return props
}
type ChromeHandler<Msg> = (id: string) => Msg | undefined
const nativePicker = defineNativeView<ChromeProps<ChromePicker>, string>("EffectSwiftUI.Picker")
const nativeMenu = defineNativeView<ChromeProps<ChromeMenu>, string>("EffectSwiftUI.Menu")
const nativeToolbar = defineNativeContainer<ChromeProps<ChromeToolbar>, string>("EffectSwiftUI.Toolbar")
const nativeCommands = defineNativeContainer<ChromeProps<ChromeMenu>, string>("EffectSwiftUI.WindowCommands")

export const Picker = <Msg>(props: ChromeProps<ChromePicker>, choose: ChromeHandler<Msg>) => nativePicker(chromeProps(props), choose)
export const Menu = <Msg>(props: ChromeProps<ChromeMenu>, perform: ChromeHandler<Msg>) => nativeMenu(chromeProps(props), perform)
export const Toolbar = <Msg>(props: ChromeProps<ChromeToolbar>, perform: ChromeHandler<Msg>) => nativeToolbar(chromeProps(props), perform)
export const WindowCommands = <Msg>(props: ChromeProps<ChromeMenu>, perform: ChromeHandler<Msg>) => nativeCommands(chromeProps(props), perform)

function encodeProps(kind: CustomKind, props: unknown): string {
  return JSON.stringify(props, function(key, value: unknown) {
    // stringify runs toJSON before the replacer. Only accept the original data value.
    if (Object.getOwnPropertyDescriptor(this, key)?.value === value) {
      if (value === null || typeof value === "boolean" || typeof value === "string" ||
        typeof value === "number" && Number.isFinite(value)) return value
      if (Array.isArray(value)) {
        // Dense indices plus length; reject extra fields that JSON would omit.
        if (Reflect.ownKeys(value).length === value.length + 1) return value
      } else if (typeof value === "object") {
        const proto = Object.getPrototypeOf(value)
        if ((proto === null || proto === Object.prototype) &&
          Reflect.ownKeys(value).length === Object.keys(value).length) return value
      }
    }
    throw new TypeError(`SwiftUI: 'props' on <${kind}> must be plain JSON data`)
  })
}

type ControlValue = boolean | number | string
type State = {
  kind: Kind
  children: NativeNode[]
  parent?: NativeNode
  listening: boolean
  send?: (event: string, payload?: unknown) => void
  wanted?: ControlValue
  actual?: ControlValue
  // sectionWithFooter: the footer was written. An empty string is a present, empty footer.
  footer?: true
}

function isNormalized(value: unknown): value is number {
  return typeof value === "number" && value >= 0 && value <= 1
}

function isTextInput(kind: Kind) {
  return kind === "textEditor" || Object.hasOwn(fields.kinds, kind)
}

function isControlValue(kind: Kind, value: unknown): value is ControlValue {
  return isTextInput(kind) && typeof value === "string" ||
    kind === "checkbox" && typeof value === "boolean" || kind === "slider" && typeof value === "number" && Number.isFinite(value) ||
    kind === "stepper" && Number.isSafeInteger(value)
}

function isSection(kind: Kind) {
  return kind === "section" || kind === "sectionWithFooter"
}

function isPresentation(kind: Kind) {
  return Object.hasOwn(schema["x-node-props"].isPresented, kind)
}

// Swift String compares canonically. Use one spelling for IDs on both sides.
function isPageID(id: unknown): id is string {
  return typeof id === "string" && id.length > 0 && !/[\uD800-\uDFFF]/u.test(id) && id === id.normalize()
}

function isTableSort(value: unknown): value is TableSort {
  return value != null && typeof value === "object" && "column" in value && isPageID(value.column) &&
    "ascending" in value && typeof value.ascending === "boolean"
}

function isBuiltin(tag: string): tag is keyof Tags<never> {
  return Object.hasOwn(vocabulary.tags, tag)
}

/** Build one host per native root; all hierarchy mutations go through it. */
export function makeHost(bridge: Bridge): Renderer.Host<NativeNode> {
  const states = new WeakMap<NativeNode, State>()
  function register(native: NativeNode, kind: Kind) {
    states.set(native, { kind, children: [], listening: false })
    return native
  }
  register(bridge.__suRoot, "root")
  function state(node: NativeNode) {
    const s = states.get(node)
    if (!s) throw new Error("SwiftUI: node belongs to a different host")
    return s
  }
  function unlink(node: NativeNode, s: State) {
    if (!s.parent) return
    const siblings = state(s.parent).children
    siblings.splice(siblings.indexOf(node), 1)
    delete s.parent
  }
  function writeControl(node: NativeNode, s: State, value: ControlValue) {
    if (s.actual === value) return
    bridge.__suSet(node, s.kind === "checkbox" ? "checked" : "value", String(value))
    s.actual = value
  }
  function updateListener(node: NativeNode, s: State) {
    const listen = s.send !== undefined || s.wanted !== undefined
    if (s.listening === listen) return
    bridge.__suListen(node, !listen ? null : (payload, channel) => {
      if (isCustom(s.kind)) {
        if (channel === true) {
          s.send?.("event", payload)
          return
        }
        if (typeof payload !== "string") throw new TypeError(`SwiftUI: expected a JSON event from <${s.kind}>`)
        s.send?.("event", JSON.parse(payload))
        return
      }
      if (channel === "accessibilityAction") {
        if (!Object.hasOwn(nodeProps[channel]!, s.kind) || typeof payload !== "string") throw new TypeError("SwiftUI: invalid accessibility action")
        s.send?.(channel, payload)
        return
      }
      if (s.kind === "button" || isPresentation(s.kind)) {
        const event = s.kind === "button" ? "press" : "dismissed"
        if (payload !== undefined) throw new TypeError(`SwiftUI: ${s.kind} ${event} takes no payload`)
        s.send?.(event)
        return
      }
      if (s.kind === "row") {
        if (typeof payload === "boolean") s.send?.(payload ? "mouseenter" : "mouseleave")
        else if (isPageID(payload)) s.send?.("contextAction", payload)
        else if (Array.isArray(payload) && payload.length && payload.every(isLocalFileReference)) s.send?.("drop", payload)
        else throw new TypeError("SwiftUI: expected a hover state, context action ID or dropped files")
        return
      }
      if (s.kind === "disclosureGroup") {
        if (typeof payload !== "boolean") throw new TypeError("SwiftUI: expected a boolean expansion request")
        s.send?.("change", payload)
        return
      }
      if (s.kind === "fileImporter") {
        if (!isLocalFileReference(payload)) throw new TypeError("SwiftUI: expected a selected file")
        s.send?.("select", payload)
        return
      }
      if (s.kind === "navigationStack") {
        if (!Array.isArray(payload) || !payload.every(id => typeof id === "string")) throw new TypeError("SwiftUI: expected a route path")
        s.send?.("back", payload)
        return
      }
      if (s.kind === "tabView") {
        if (!isPageID(payload)) throw new TypeError("SwiftUI: expected a tab ID")
        s.send?.("select", payload)
        return
      }
      if (s.kind === "table" || s.kind === "list") {
        if (s.kind === "table" && channel === "sort" && isTableSort(payload)) s.send?.("sort", payload)
        else if (channel === undefined && (payload === null || isPageID(payload))) s.send?.("select", payload)
        else throw new TypeError(`SwiftUI: invalid ${s.kind} event`)
        return
      }
      if (isTextInput(s.kind) && channel === "submit") {
        if (typeof payload !== "string") throw new TypeError(`SwiftUI: invalid submit payload on <${s.kind}>`)
        s.send?.("submit", payload)
        return
      }
      if (!isControlValue(s.kind, payload)) {
        throw new TypeError(`SwiftUI: invalid change payload on <${s.kind}>`)
      }
      s.actual = payload
      try {
        s.send?.("change", payload)
      } finally {
        // Let the renderer's queued patch adopt the input before restoring a rejected edit.
        if (s.wanted !== undefined && s.wanted !== s.actual) queueMicrotask(() => {
          if (s.listening && s.wanted !== undefined) writeControl(node, s, s.wanted)
        })
      }
    })
    s.listening = listen
    if (!listen) delete s.actual
  }
  function clearListeners(node: NativeNode) {
    const s = state(node)
    delete s.send
    if (s.listening) {
      bridge.__suListen(node, null)
      s.listening = false
    }
    for (const child of s.children) clearListeners(child)
  }
  return {
    elements: [vocabulary.name], controlled: new Set(["checked", "value"]), runsMounts: true,
    createElement(tag) {
      if (!isCustom(tag) && !isBuiltin(tag)) {
        throw new Error(`SwiftUI: unsupported element <${tag}>`)
      }
      return register(bridge.__suCreate(tag, ""), tag)
    },
    createText: value => register(bridge.__suCreate("text", value), "text"),
    setText(node, value) {
      if (state(node).kind !== "text") throw new Error("SwiftUI: expected a text node")
      bridge.__suSet(node, "value", value)
    },
    setAttr(node, key) {
      throw new Error(`SwiftUI: <${state(node).kind}> does not support attribute '${key}'; use prop()`)
    },
    setProp(node, key, value) {
      const s = state(node), { kind } = s
      if (kind === "gridRow" && key !== "alignment") throw new Error(`SwiftUI: unsupported property '${key}' on <gridRow>`)
      if (Object.hasOwn(layoutControls, key) && nodeProps[key]?.[kind] === "points") {
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value) && value >= 0)) throw new TypeError(`SwiftUI: invalid '${key}' length`)
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (key === "relativeFrame" && Object.hasOwn(nodeProps.relativeFrame!, kind)) {
        if (value !== undefined && !(value && typeof value === "object" && "axis" in value && (value.axis === "horizontal" || value.axis === "vertical") &&
          "fraction" in value && isNormalized(value.fraction) && "min" in value && typeof value.min === "number" && Number.isFinite(value.min) && value.min >= 0 &&
          "max" in value && typeof value.max === "number" && Number.isFinite(value.max) && value.max >= value.min)) throw new TypeError("SwiftUI: invalid relative frame")
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify({ axis: value.axis, fraction: value.fraction, min: value.min, max: value.max }))
        return
      }
      if (key === "scrollTo" && kind === "scroll") {
        if (value !== undefined && !(value && typeof value === "object" && "anchor" in value && isPageID(value.anchor) && "sequence" in value && Number.isSafeInteger(value.sequence))) throw new TypeError("SwiftUI: invalid scroll request")
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify({ anchor: value.anchor, sequence: value.sequence }))
        return
      }
      if (key === "fontSize" && kind === "label") {
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value) && value > 0)) throw new TypeError("SwiftUI: invalid font size")
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if ((key === "contextMenu" || key === "columns" || key === "rows") && Object.hasOwn(nodeProps[key]!, kind)) {
        const items = value === undefined ? [] : Array.isArray(value) ? [...value] : null
        if (!items || !items.every(item => item && isPageID(item.id)) || new Set(items.map(item => item.id)).size !== items.length) {
          throw new TypeError(`SwiftUI: '${key}' needs distinct nonempty NFC IDs`)
        }
        const wire = items.map(item => {
          if (key !== "rows" && typeof item.title === "string") return { id: item.id, title: item.title }
          if (key === "rows" && item.cells && typeof item.cells === "object" && !Array.isArray(item.cells)) {
            const cells = Object.entries(item.cells)
            if (cells.every(([id, text]) => isPageID(id) && typeof text === "string")) return { id: item.id, cells: Object.fromEntries(cells) }
          }
          throw new TypeError(`SwiftUI: invalid ${kind} ${key} descriptor`)
        })
        bridge.__suSet(node, key, JSON.stringify(wire))
        return
      }
      if (key === "sort" && Object.hasOwn(nodeProps.sort!, kind)) {
        if (value !== undefined && !isTableSort(value)) throw new TypeError("SwiftUI: invalid table sort")
        bridge.__suSet(node, key, value ? JSON.stringify({ column: value.column, ascending: value.ascending }) : "")
        return
      }
      if (key === "selection" && Object.hasOwn(nodeProps.selection!, kind)) {
        if (value !== undefined && !isPageID(value)) throw new TypeError("SwiftUI: invalid selected row ID")
        bridge.__suSet(node, key, value ?? "")
        return
      }
      if (kind === "navigationStack" && key === "path" || kind === "list" && key === "rowIDs") {
        const path = value === undefined ? [] : Array.isArray(value) ? [...value] : null
        if (!path || new Set(path).size !== path.length || !path.every(isPageID)) {
          throw new TypeError(`SwiftUI: '${key}' must contain distinct nonempty NFC ${key === "path" ? "route" : "row"} IDs`)
        }
        bridge.__suSet(node, key, key === "rowIDs" && value === undefined ? "" : JSON.stringify(path))
        return
      }
      if (kind === "tabView" && key === "tabs") {
        const tabs = value === undefined ? [] : Array.isArray(value) ? [...value] : null
        if (!tabs || !tabs.every(t => t && isPageID(t.id) && typeof t.title === "string" &&
          (t.systemImage === undefined || typeof t.systemImage === "string" && t.systemImage !== "")) || new Set(tabs.map(t => t.id)).size !== tabs.length) {
          throw new TypeError("SwiftUI: 'tabs' needs distinct nonempty NFC IDs, string titles and optional nonempty systemImage names")
        }
        bridge.__suSet(node, key, JSON.stringify(tabs.map(({ id, title, systemImage }) => ({ id, title, systemImage }))))
        return
      }
      if (kind === "tabView" && key === "selection") {
        if (value !== undefined && !isPageID(value)) throw new TypeError("SwiftUI: 'selection' must be a tab ID")
        bridge.__suSet(node, key, value ?? "")
        return
      }
      if (key === "style" && isBuiltin(kind) && !isSection(kind) && !isPresentation(kind)) {
        bridge.__suSet(node, key, encodeStyle(kind, value))
        return
      }
      if (isCustom(kind) && key === "props") {
        bridge.__suSet(node, key, encodeProps(kind, value))
        return
      }
      if ((kind === "button" || kind === "checkbox") && key === "keyboardShortcut") {
        bridge.__suSet(node, key, encodeShortcut(value))
        return
      }
      if (key === "focused" && (kind === "button" || kind === "checkbox" || kind === "slider" || isTextInput(kind)) ||
        key === "followBottom" && kind === "scroll" ||
        (key === "disabled" || key === "labelsHidden" || key === "isExpanded" || key === "isPresented" || key === "accessibilityHeading" || key === "textSelectable") && Object.hasOwn(schema["x-node-props"][key], kind)) {
        if (value !== undefined && typeof value !== "boolean") throw new TypeError(`SwiftUI: '${key}' must be a boolean`)
        bridge.__suSet(node, key, String(value ?? false))
        return
      }
      const textValue = kind === "textEditor" || isTextInput(kind) && Object.hasOwn(schema["x-node-props"].value, kind)
      if (kind === "checkbox" && key === "checked" || (kind === "slider" || textValue || kind === "stepper") && key === "value") {
        if (value === undefined) {
          delete s.wanted
        } else if (isControlValue(kind, value)) {
          s.wanted = value
        } else {
          throw new TypeError(`SwiftUI: '${key}' must be ${kind === "checkbox" ? "a boolean" : textValue ? "a string" :
            kind === "stepper" ? "a safe integer" : "a finite number"}`)
        }
        writeControl(node, s, s.wanted ?? (kind === "checkbox" ? false : textValue ? "" : 0))
        updateListener(node, s)
        return
      }
      if (kind === "stepper" && key === "range") {
        if (value !== undefined && !stepperRange(value)) {
          throw new TypeError("SwiftUI: stepper 'range' must be undefined or { lower, upper } of safe integers with lower <= upper")
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify({ lower: value.lower, upper: value.upper }))
        return
      }
      if (key === "lineLimit" && Object.hasOwn(schema["x-node-props"].lineLimit, kind)) {
        if (value !== undefined && value !== null && !(typeof value === "number" && Number.isSafeInteger(value) && value > 0)) {
          throw new TypeError("SwiftUI: 'lineLimit' must be undefined, null, or a positive safe integer")
        }
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (Object.hasOwn(schema["x-text-label-kinds"], kind) && Object.hasOwn(schema["x-label-modifiers"], key)) {
        const rule = schema["x-label-modifiers"][key as keyof LabelModifiers]
        if (value !== undefined && ("number" in rule
          ? typeof value !== "number" || !Number.isFinite(value) || ("minimum" in rule.number && value < rule.number.minimum) ||
            ("maximum" in rule.number && value > rule.number.maximum)
          : "cases" in rule ? typeof value !== "string" || !Object.hasOwn(rule.cases, value) : typeof value !== "boolean")) {
          throw new TypeError(`SwiftUI: invalid '${key}' value`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (kind === "stepper" && key === "step") {
        if (value !== undefined && !(Number.isSafeInteger(value) && Number(value) >= 1)) {
          throw new TypeError("SwiftUI: stepper 'step' must be undefined or a safe integer >= 1")
        }
        bridge.__suSet(node, key, String(value ?? 1))
        return
      }
      if (key === "step" && Object.hasOwn(nodeProps.step!, kind)) {
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value) && value > 0)) {
          throw new TypeError("SwiftUI: slider 'step' must be undefined or a finite number > 0")
        }
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (kind === "gauge" && key === "value") {
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value))) {
          throw new TypeError("SwiftUI: gauge 'value' must be a finite number")
        }
        const wire = String(value ?? 0)
        // The renderer sets a controlled `value` again after every patch.
        if (s.actual === wire) return
        s.actual = wire
        bridge.__suSet(node, key, wire)
        return
      }
      if (key === "bounds" && Object.hasOwn(nodeProps.bounds!, kind)) {
        if (value !== undefined && (!gaugeBounds(value) || kind === "slider" && !Number.isFinite(value.upper - value.lower))) {
          throw new TypeError(`SwiftUI: ${kind} 'bounds' must be undefined or { lower, upper } of finite numbers with lower < upper`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify({ lower: value.lower, upper: value.upper }))
        return
      }
      // The wire is "" for an absent slot, otherwise JSON, so an empty string stays a present, empty label.
      if (key === "currentValueLabel" && Object.hasOwn(schema["x-node-props"].currentValueLabel, kind)) {
        if (value !== undefined && typeof value !== "string") throw new TypeError("SwiftUI: 'currentValueLabel' must be undefined or a string")
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if (key === "boundsLabels" && Object.hasOwn(schema["x-node-props"].boundsLabels, kind)) {
        if (value !== undefined && !(value !== null && typeof value === "object" && "minimum" in value && "maximum" in value &&
          typeof value.minimum === "string" && typeof value.maximum === "string")) {
          throw new TypeError("SwiftUI: 'boundsLabels' must be undefined or { minimum, maximum } strings")
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify({ minimum: value.minimum, maximum: value.maximum }))
        return
      }
      if (kind === "progress" && (key === "value" || key === "total")) {
        // Each prop is checked alone: a patch may set value before or after the total it belongs to.
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value) && (key === "value" ? value >= 0 : value > 0))) {
          throw new TypeError(`SwiftUI: progress '${key}' must be ${key === "value" ? "undefined or a finite number >= 0" : "a finite number > 0"}`)
        }
        const wire = value === undefined ? key === "value" ? "" : "1" : String(value)
        if (key === "value") {
          // The renderer sets a controlled `value` again after every patch.
          if (s.actual === wire) return
          s.actual = wire
        }
        bridge.__suSet(node, key, wire)
        return
      }
      if (key === "presentationDetents" && Object.hasOwn(nodeProps[key]!, kind)) {
        // A set: order and repeats carry no meaning, so the wire is sorted and distinct.
        const allowed = enumValues(kind, key)!
        if (value !== undefined && !(Array.isArray(value) && value.length > 0 && new Set(value).size === value.length &&
          [...value].every(v => typeof v === "string" && Object.hasOwn(allowed, v)))) {
          throw new TypeError(`SwiftUI: ${kind} 'presentationDetents' must be undefined or distinct ${Object.keys(allowed).map(n => JSON.stringify(n)).join(" or ")} values`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify([...value].sort()))
        return
      }
      const allowed = enumValues(kind, key)
      if (allowed) {
        if (value !== undefined && !(typeof value === "string" && Object.hasOwn(allowed, value))) {
          const names = Object.keys(allowed).map(name => JSON.stringify(name))
          throw new TypeError(`SwiftUI: ${kind} '${key}' must be undefined, ${names.slice(0, -1).join(", ")} or ${names.at(-1)}`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if ((kind === "symbolImage" || kind === "assetImage") && key === "resizable") {
        bridge.__suSet(node, key, encodeResizable(value))
        return
      }
      if (kind === "symbolImage" && key === "foregroundStyles") {
        // A dense plain array of 2 or 3 colors, with no extra fields that JSON would drop.
        if (value !== undefined && !(Array.isArray(value) && Object.getPrototypeOf(value) === Array.prototype &&
          (value.length === 2 || value.length === 3) && Reflect.ownKeys(value).length === value.length + 1 &&
          value.every((_, i) => Object.hasOwn(value, i) && isStyleColor(value[i])))) {
          throw new TypeError("SwiftUI: 'foregroundStyles' must be undefined or 2 or 3 style roles or light/dark hex pairs")
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if (kind === "symbolImage" && key === "variableValue") {
        if (value !== undefined && !(Number.isFinite(value) && isNormalized(value))) {
          throw new TypeError("SwiftUI: 'variableValue' must be undefined or a finite number in [0, 1]")
        }
        bridge.__suSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (key === "fill" && isShape(kind)) {
        if (value !== undefined && !isStyleColor(value)) {
          throw new TypeError(`SwiftUI: 'fill' on <${kind}> must be undefined, a style role or a light/dark hex pair`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if ((key === "stroke" || key === "strokeBorder") && isShape(kind)) {
        if (value !== undefined && !shapeStroke(value)) {
          throw new TypeError(`SwiftUI: invalid '${key}' paint on <${kind}>`)
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if (key === "cornerStyle" && (kind === "roundedRectangle" || kind === "capsule")) {
        if (value !== undefined && value !== "circular" && value !== "continuous") {
          throw new TypeError(`SwiftUI: ${kind} 'cornerStyle' must be undefined, "circular" or "continuous"`)
        }
        bridge.__suSet(node, key, value ?? "")
        return
      }
      if (key === "cornerSize" && kind === "roundedRectangle") {
        if (value !== undefined && !cornerSize(value)) {
          throw new TypeError("SwiftUI: roundedRectangle 'cornerSize' must be undefined or { width, height } of finite numbers >= 0")
        }
        bridge.__suSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if (key === "footer" && kind === "sectionWithFooter") {
        if (typeof value !== "string") {
          throw new TypeError("SwiftUI: sectionWithFooter 'footer' must be a string; use <section> for a section without a footer")
        }
        bridge.__suSet(node, key, value)
        s.footer = true
        return
      }
      if (key === "cornerRadius" && kind === "roundedRectangle") {
        if (value !== undefined && !(typeof value === "number" && Number.isFinite(value) && value >= 0)) {
          throw new TypeError("SwiftUI: roundedRectangle 'cornerRadius' must be a finite number >= 0")
        }
        bridge.__suSet(node, key, String(value ?? 0))
        return
      }
      if (!(key === "accessibilityIdentifier" && !isSection(kind) && !isPresentation(kind) ||
        key === "help" && Object.hasOwn(nodeProps.help!, kind) ||
        key === "scrollAnchor" && Object.hasOwn(nodeProps.scrollAnchor!, kind) ||
        (key === "title" || key === "message") && Object.hasOwn(schema["x-node-props"][key], kind) ||
        key === "placeholder" && Object.hasOwn(schema["x-node-props"].placeholder, kind) ||
        key === "accessibilityHint" && (kind === "button" || kind === "checkbox" || kind === "slider" || kind === "stepper" || kind === "label" || kind === "progress" || kind === "gauge" || kind === "symbolLabel" || kind === "symbolImage") ||
        (kind === "fileImporter" || kind === "button" || kind === "checkbox" || kind === "stepper" || kind === "progress" || kind === "gauge" || kind === "labeledContent" || kind === "symbolLabel" || kind === "groupBox" || kind === "disclosureGroup" || isSection(kind)) && key === "title" ||
        kind === "label" && (key === "value" || key === "fontFamily") || key === "value" && Object.hasOwn(schema["x-node-props"].value, kind) || symbolKeys[kind] === key ||
        kind === "assetImage" && key === "name" || kind === "markdown" && key === "source" ||
        (key === "accessibilityLabel" || key === "accessibilityAction") && Object.hasOwn(nodeProps[key]!, kind))) {
        throw new Error(`SwiftUI: unsupported property '${key}' on <${kind}>`)
      }
      if (value !== undefined && typeof value !== "string") {
        throw new TypeError(`SwiftUI: '${key}' must be a string`)
      }
      bridge.__suSet(node, key, value ?? "")
    },
    insertBefore(parent, node, before) {
      const p = state(parent), s = state(node)
      if (!Object.hasOwn(schema["x-containers"], p.kind) && !isCustom(p.kind)) throw new Error(`SwiftUI: <${p.kind}> cannot contain children`)
      if ((s.kind === "gridRow") !== (p.kind === "grid")) throw new Error("SwiftUI: <grid> takes only <gridRow> children, and <gridRow> requires <grid>")
      if (s.kind === "sheet" && p.kind !== "zStack") throw new Error("SwiftUI: <sheet> must be a direct child of <zStack>")
      // List and Form supply the platform-specific presentation for sections.
      if (isSection(s.kind) && p.kind !== "list" && p.kind !== "form") throw new Error(`SwiftUI: <${s.kind}> must be a direct child of <list> or <form>`)
      if (s.kind === "sectionWithFooter" && !s.footer) throw new Error("SwiftUI: <sectionWithFooter> needs its 'footer' before insertion; use <section> for no footer")
      if (before && state(before).parent !== parent) throw new Error("SwiftUI: insertion reference is not a child of the parent")
      if (before === node) return
      if (s.kind === "root") throw new Error("SwiftUI: cannot insert the root")
      for (let ancestor: NativeNode | undefined = parent; ancestor; ancestor = state(ancestor).parent) {
        if (ancestor === node) throw new Error("SwiftUI: cannot insert an ancestor into its descendant")
      }
      bridge.__suInsert(parent, node, before ?? null)
      unlink(node, s)
      p.children.splice(before ? p.children.indexOf(before) : p.children.length, 0, node)
      s.parent = parent
    },
    remove(node) {
      const s = state(node)
      if (s.kind === "root") throw new Error("SwiftUI: cannot remove the root")
      clearListeners(node)
      bridge.__suRemove(node)
      unlink(node, s)
    },
    parentOf: node => state(node).parent,
    nextOf(node) {
      const parent = state(node).parent
      if (!parent) return undefined
      const siblings = state(parent).children
      return siblings[siblings.indexOf(node) + 1]
    },
    setEvents(node, handlers, dispatch, options) {
      const s = state(node)
      const event = isCustom(s.kind) ? "event" : s.kind === "button" ? "press" : isPresentation(s.kind) ? "dismissed" : s.kind === "navigationStack" ? "back" : s.kind === "tabView" ? "select" :
        s.kind === "fileImporter" ? "select" : s.kind === "row" ? "drop" :
        s.kind === "disclosureGroup" || s.kind === "checkbox" || s.kind === "slider" || s.kind === "stepper" || s.kind === "textEditor" ? "change" : undefined
      const singleLine = Object.hasOwn(fields.kinds, s.kind)
      let listening = false
      for (const name in handlers) {
        const supported = singleLine ? Object.hasOwn(fields.stringEvents, name) : name === event || (s.kind === "textEditor" && name === "submit") ||
          (s.kind === "table" && (name === "select" || name === "sort")) ||
          (s.kind === "list" && name === "select") ||
          (s.kind === "row" && (name === "contextAction" || name === "mouseenter" || name === "mouseleave")) ||
          (name === "accessibilityAction" && Object.hasOwn(nodeProps[name]!, s.kind))
        if (!supported) throw new Error(`SwiftUI: unsupported '${name}' event on <${s.kind}>`)
        if (options[name]?.preventDefault) throw new Error(`SwiftUI: ${s.kind} ${name} is not cancellable`)
        if (handlers[name]) listening = true
      }
      if (s.kind === "row") {
        bridge.__suSet(node, "acceptsFileDrops", String(handlers.drop !== undefined))
        bridge.__suSet(node, "listensForHover", String(handlers.mouseenter !== undefined || handlers.mouseleave !== undefined))
      }
      if (listening) s.send = (name, payload) => {
        const handler = handlers[name]
        if (handler !== undefined) dispatch(name, handler, payload)
      }
      else delete s.send
      updateListener(node, s)
    }
  }
}

function renderRoot<Name extends string, Props, Model, Msg, Events, R>(
  bridge: Bridge,
  root: Component.Members<Name, Props, Model, Msg, Events, R, Elements, any>,
  props: NoInfer<Props>
) {
  const hot = (bridge as Bridge & { __suHot?: true }).__suHot === true
  const run = (commit?: () => void) => {
    const host = makeHost(bridge)
    return Renderer.mount(root, props, bridge.__suRoot, {
      fallback: (failure, h) => h.label.prop("value",
        `EffectSwiftUI: ${root.definition.name} failed\n${String(Cause.squash(failure.cause))}`)
    }).pipe(
      Effect.provideService(Renderer.Renderer, { host: hot || commit ? { ...host, hot, commit } : host }),
      Effect.provideService(SwiftUI, bridge)
    )
  }
  return hasDevTools(bridge) ? withDevTools(bridge, run) : run()
}

/** The caller's scope or the native surface can end this mount, but neither owns the other's resources. */
export function mount<Name extends string, Props, Model, Msg, Events, R>(
  bridge: Bridge,
  root: Component.Members<Name, Props, Model, Msg, Events, R, Elements, any>,
  props: NoInfer<Props>
) {
  const tree = renderRoot(bridge, root, props)
  const onClose = bridge.__suOnClose
  if (!onClose) return tree
  return Effect.gen(function*() {
    const scope = Scope.makeUnsafe()
    let reason: Exit.Exit<unknown, unknown> = Exit.void
    // Closing an already-closing Scope is a no-op. Both owners must join the first release.
    const release = yield* Effect.cached(Effect.suspend(() => Scope.close(scope, reason)))
    yield* Effect.acquireRelease(
      Effect.sync(() => onClose(() => Effect.runPromise(release))),
      (unsubscribe, exit) => {
        reason = exit
        return Effect.ensuring(release, Effect.sync(unsubscribe))
      }
    )
    return yield* Scope.provide(tree, scope)
  })
}

/**
 * Mounts a root in the current EffectSwiftUISurface and replaces its previous root.
 * The returned stop function resolves after the root's scoped resources have been released.
 * Provide application-specific services on the component or use scoped `mount`.
 */
export function start<Name extends string, Props, Model, Msg, Events>(
  root: Component.Members<Name, Props, Model, Msg, Events, SwiftUI | Renderer.Renderer | Scope.Scope, Elements, any>,
  props: NoInfer<Props>
): () => Promise<void> {
  const bridge = globalThis as typeof globalThis & Bridge & { __suUnmount?: () => Promise<void> | void }
  if (!bridge.__suRoot) throw new Error("effect-swiftui: start() requires an EffectSwiftUISurface")
  const previous = bridge.__suUnmount?.()
  const lifetime = Effect.scoped(Effect.andThen(renderRoot(bridge, root, props), Effect.never))
  // Even a replacement cancelled before it mounts must wait for its predecessor's release.
  const fiber = Effect.runFork(previous === undefined ? lifetime :
    Effect.andThen(Effect.uninterruptible(Effect.promise(() => previous)), lifetime))
  const exit = fiber.pollUnsafe()
  if (exit?._tag === "Failure") throw Cause.squash(exit.cause)
  fiber.addObserver(exit => {
    if (exit._tag === "Failure" && !Cause.hasInterruptsOnly(exit.cause)) console.error(Cause.pretty(exit.cause))
  })
  let closing: Promise<void> | undefined
  const unmount = () => closing ??= Effect.runPromise(Fiber.interrupt(fiber)).finally(() => {
    if (bridge.__suUnmount === unmount) delete bridge.__suUnmount
  })
  bridge.__suUnmount = unmount
  return unmount
}
