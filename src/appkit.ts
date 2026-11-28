import "./runtime.js"
import * as Component from "@effect/ui/Component"
import * as Command from "@effect/ui/Command"
import * as Renderer from "@effect/ui/Renderer"
import * as View from "@effect/ui/View"
import * as Context from "effect/Context"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Layer from "effect/Layer"
import * as Option from "effect/Option"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"
import { type DevToolsBridge, hasDevTools, withDevTools } from "./devtools.js"
import { type WorkspaceTags, type WorkspaceState, type WorkspaceBridge, type ViewSize, type StackProps, type TextStyle,
  workspaceTags, workspaceTag, workspaceProp, workspaceContainer, workspaceEvents, updateWorkspaceListener } from "./workspace.js"
export type { ViewSize, StackProps, TextStyle, CollectionRow, WorkspaceAction, PointerInput, KeyInput } from "./workspace.js"

/** JavaScriptCore exports native objects, not indexes into a node registry. */
export interface NativeNode { readonly _nativeNode: unique symbol }
type CustomKind = `custom:${string}` | `container:${string}`
type Kind = "root" | "text" | keyof Tags<never> | CustomKind

function isCustom(tag: string): tag is CustomKind {
  return tag.startsWith("custom:") || tag.startsWith("container:")
}

export interface Bridge extends Partial<DevToolsBridge>, WorkspaceBridge {
  readonly __akRoot: NativeNode
  __akCreate(kind: Kind, value: string): NativeNode
  __akInsert(parent: NativeNode, node: NativeNode, before: NativeNode | null): void
  __akDetach(node: NativeNode): void
  __akAttribute(node: NativeNode, name: string, value: string | null): void
  __akWindowTitle(title: string | null): void
  __akTransition(update: () => void): void
  __akMeasure(node: NativeNode): NativeRect | null
  __akAction(node: NativeNode, action: "focus" | "blur" | "scrollIntoView"): boolean
  __akScrollTo(node: NativeNode, x: number, y: number): boolean
  __akRemove(node: NativeNode): void
  __akSet(node: NativeNode, key: string, value: string): void
  __akListen(node: NativeNode, callback: ((payload?: unknown, event?: string) => void) | null): void
  __akObserveFocus(node: NativeNode, enabled: boolean): void
}

export class AppKit extends Context.Service<AppKit, Bridge>()("effect-appkit/AppKit") {}

declare module "@effect/ui/Command" {
  interface FrameworkServices { readonly AppKit: AppKit }
}

export interface NativeRect {
  readonly x: number
  readonly y: number
  readonly width: number
  readonly height: number
}

/** Instance-local ref, resolved after the issuing update commits. */
export const ref = (name: string) => Renderer.ref<NativeNode>(name)
const withRef = <A>(ref: Renderer.Ref<NativeNode>, missing: A, run: (bridge: Bridge, node: NativeNode) => A) =>
  Renderer.Refs.use(refs => Effect.flatMap(refs.lookup(ref), node =>
    Option.isSome(node) ? AppKit.useSync(bridge => run(bridge, node.value)) : Effect.succeed(missing)))

const refArgs = { args: { ref: Renderer.Ref } }
const action = (name: "focus" | "blur" | "scrollIntoView"): Command.Factory<{ readonly ref: Renderer.Ref<NativeNode> }, boolean> =>
  Command.make(`AppKit.${name}`, refArgs, ({ ref }) => withRef(ref, false, (bridge, node) => bridge.__akAction(node, name)))
export const Focus = action("focus")
export const Blur = action("blur")
export const ScrollIntoView = action("scrollIntoView")
/** Scrolls a viewport to a document offset in AppKit points, without a mounted target row. */
export const ScrollTo: Command.Factory<{ readonly ref: Renderer.Ref<NativeNode>; readonly x: number; readonly y: number }, boolean> =
  Command.make("AppKit.scrollTo", { args: { ref: Renderer.Ref, x: Schema.Number, y: Schema.Number } },
    ({ ref, x, y }) => withRef(ref, false, (bridge, node) => bridge.__akScrollTo(node, x, y)))
export const Measure: Command.Factory<{ readonly ref: Renderer.Ref<NativeNode> }, NativeRect | null> =
  Command.make("AppKit.measure", refArgs, ({ ref }) => withRef(ref, null, (bridge, node) => bridge.__akMeasure(node) ?? null))

interface Control<Msg, Props, Events> extends View.ElementBuilder<Msg, never, Events, NativeNode> {
  prop<K extends keyof Props & string>(key: K, value: Props[K]): this
}
interface Layout<Msg> extends View.ContainerBuilder<Msg, never, {}, NativeNode> {
  prop<K extends keyof LayoutProps>(key: K, value: LayoutProps[K]): this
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
type AccessibilityProps = { accessibilityLabel: string; accessibilityHelp: string; accessibilityIdentifier: string }
type LayoutProps = StackProps & AccessibilityProps & { accessibilityGroup: boolean }
type FocusProps = AccessibilityProps & { focused: boolean; disabled: boolean; tabOrder: number }
type FocusEvents = { focusChange: boolean }
/** UTF-16 offsets, start inclusive and end exclusive (the same units as JS string.slice). */
export type TextSelection = { readonly start: number; readonly end: number }
export type TextEdit = { readonly value: string; readonly selection: TextSelection; readonly composing: boolean }
type Glass = { controlStyle: "glass" }
type Input<Msg, Style = Glass> = SizedControl<Msg, FocusProps & Style & {
  value: string; placeholder: string; selection: TextSelection; readOnly: boolean
}, FocusEvents & { edit: TextEdit; selectionChange: TextSelection; submit: string }>
function isInput(tag: string): tag is "textField" | "searchField" | "secureField" | "textArea" {
  return tag === "textField" || tag === "searchField" || tag === "secureField" || tag === "textArea"
}
function isFocusable(tag: string) {
  return tag === "button" || tag === "checkbox" || tag === "slider" || tag === "picker" || isInput(tag)
}
type ButtonProps = FocusProps & { title: string; keyboardShortcut: KeyboardShortcut }

function encodeShortcut(value: unknown): string {
  if (value === undefined) return ""
  if (value === null || typeof value !== "object" || !("key" in value) ||
      !shortcutKeys.some(key => key === value.key)) {
    throw new TypeError("AppKit: shortcut key must be a lowercase letter, digit, return, escape, or space")
  }
  const modifiers = "modifiers" in value ? value.modifiers : undefined
  if (modifiers !== undefined && (!Array.isArray(modifiers) ||
      !modifiers.every(m => shortcutModifiers.some(valid => valid === m)))) {
    throw new TypeError("AppKit: shortcut modifiers must be command, option, control, or shift")
  }
  return JSON.stringify({ key: value.key, modifiers: modifiers ?? [] })
}

type SizedControl<Msg, Props, Events> = Control<Msg, Props & { size: ViewSize }, Events>
type Tags<Msg> = WorkspaceTags<Msg> & {
  readonly stack: Layout<Msg>
  readonly row: Layout<Msg>
  readonly button: SizedControl<Msg, ButtonProps & { controlStyle: "glass" | "glassProminent" }, FocusEvents & { press: undefined }>
  readonly checkbox: SizedControl<Msg, ButtonProps & Glass & { checked: boolean }, FocusEvents & { change: boolean }>
  readonly slider: SizedControl<Msg, FocusProps & { value: number }, FocusEvents & { change: number }>
  readonly picker: SizedControl<Msg, FocusProps & Glass & {
    options: ReadonlyArray<{ readonly value: string; readonly title: string }>; value: string
  }, FocusEvents & { change: string }>
  readonly label: SizedControl<Msg, AccessibilityProps & { value: string; textStyle: TextStyle }, {}>
  readonly textField: Input<Msg>
  readonly searchField: Input<Msg>
  readonly secureField: Input<Msg>
  readonly textArea: Input<Msg, {}>
}
export interface Elements extends View.Elements {
  readonly Tags: Tags<this["Msg"]>
  readonly Host: AppKit
}
export const vocabulary: View.Vocabulary<Elements> = {
  name: "appkit",
  tags: {
    ...workspaceTags,
    stack: new View.ContainerBuilder("stack"),
    row: new View.ContainerBuilder("row"),
    textField: new View.ElementBuilder("textField"),
    searchField: new View.ElementBuilder("searchField"),
    secureField: new View.ElementBuilder("secureField"),
    textArea: new View.ElementBuilder("textArea"),
    button: new View.ElementBuilder("button"),
    checkbox: new View.ElementBuilder("checkbox"),
    slider: new View.ElementBuilder("slider"),
    picker: new View.ElementBuilder("picker"),
    label: new View.ElementBuilder("label")
  },
  textParents: ["stack", "row"]
}
/** Defines an Effect UI component with the AppKit element and event vocabulary. */
export const component = Component.withElements(vocabulary)

/** A leaf supplied by the embedding app. Props and native events must be JSON values. */
export function defineNativeView<Props, Event = never>(name: string) {
  if (!name) throw new Error("AppKit: a custom view needs a name")
  const base = new View.ElementBuilder<never, never, { event: Event }, NativeNode>(`custom:${name}`)
  return <Msg = never>(props: Props, onEvent?: (event: Event) => Msg | undefined) => {
    const view: Control<Msg, { props: Props }, { event: Event }> = base.prop("props", props)
    return onEvent === undefined ? view : view.on("event", onEvent)
  }
}

/** A registered native shell around a stack of renderer-managed children. */
export function defineNativeContainer<Props, Event = never>(name: string) {
  if (!name) throw new Error("AppKit: a native container needs a name")
  const base = new View.ContainerBuilder<never, never, { event: Event }, NativeNode>(`container:${name}`)
  return <Msg>(h: View.HelperBase<Msg, unknown>, props: Props) => {
    const container: View.ContainerBuilder<Msg, never, { event: Event }, NativeNode> = base.prop("props", props)
    return container
  }
}

function encodeProps(kind: string, props: unknown): string {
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
    throw new TypeError(`AppKit: 'props' on <${kind}> must be plain JSON data`)
  })
}

type State = {
  kind: Kind
  workspace?: WorkspaceState
  children: NativeNode[]
  parent?: NativeNode
  listening: boolean
  observingFocus?: boolean
  send?: (name: string, payload?: unknown) => void
  textValue?: string
  wanted?: ControlValue
  actual?: ControlValue
}
type ControlValue = boolean | number | string

function isNormalized(value: unknown): value is number {
  return typeof value === "number" && value >= 0 && value <= 1
}

function validControlValue(kind: Kind, value: unknown): value is ControlValue {
  return kind === "checkbox" ? typeof value === "boolean" : kind === "picker" ? typeof value === "string" : isNormalized(value)
}

/** Build one host per native root; all hierarchy mutations go through it. */
export function makeHost(bridge: Bridge): Renderer.Host<NativeNode> {
  const states = new WeakMap<NativeNode, State>()
  // A remove is provisional until commit: upstream can still park this node
  // (or extract a kept descendant from it) in the same flush.
  const detached = new Set<NativeNode>()
  function register(native: NativeNode, kind: Kind) {
    states.set(native, { kind, children: [], listening: false })
    return native
  }
  register(bridge.__akRoot, "root")
  function state(node: NativeNode) {
    const s = states.get(node)
    if (!s) throw new Error("AppKit: node belongs to a different host")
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
    bridge.__akSet(node, s.kind === "checkbox" ? "checked" : "value", String(value))
    s.actual = value
  }
  function updateListener(node: NativeNode, s: State) {
    const listen = s.send !== undefined || s.wanted !== undefined || s.textValue !== undefined
    if (s.listening === listen) return
    bridge.__akListen(node, !listen ? null : (payload, event) => {
      if (event !== undefined) {
        try {
          s.send?.(event, payload)
        } finally {
          if (event === "edit" && !(payload as TextEdit).composing && s.textValue !== undefined) {
            queueMicrotask(() => {
              if (s.listening && s.textValue !== undefined) bridge.__akSet(node, "value", s.textValue)
            })
          }
        }
        return
      }
      if (isCustom(s.kind)) {
        if (typeof payload !== "string") throw new TypeError(`AppKit: expected a JSON event from <${s.kind}>`)
        s.send?.("event", JSON.parse(payload))
        return
      }
      if (s.kind === "button") {
        if (payload !== undefined) throw new TypeError("AppKit: button press takes no payload")
        s.send?.("press")
        return
      }
      if (!validControlValue(s.kind, payload)) {
        throw new TypeError(`AppKit: invalid change payload on <${s.kind}>`)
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
    if (s.workspace?.names) {
      bridge.__akWorkspaceEvents(node, "", null)
      delete s.workspace.names
    }
    delete s.send
    if (s.observingFocus) {
      bridge.__akObserveFocus(node, false)
      delete s.observingFocus
    }
    if (s.listening) {
      bridge.__akListen(node, null)
      s.listening = false
    }
    for (const child of s.children) clearListeners(child)
  }
  return {
    elements: [vocabulary.name], controlled: new Set(["checked", "value"]), runsMounts: true,
    createContainer: () => register(bridge.__akCreate("stack", ""), "stack"),
    commit() {
      for (const node of detached) {
        detached.delete(node)
        clearListeners(node)
        bridge.__akRemove(node)
      }
    },
    head: ({ title }: { title?: string }) => bridge.__akWindowTitle(title ?? null),
    unmounting: () => bridge.__akWindowTitle(null),
    viewTransition: update => bridge.__akTransition(update),
    createElement(tag) {
      if (!workspaceTag(tag) && !isCustom(tag) && !isInput(tag) && tag !== "stack" && tag !== "row" && tag !== "button" && tag !== "checkbox" && tag !== "slider" && tag !== "picker" && tag !== "label") {
        throw new Error(`AppKit: unsupported element <${tag}>`)
      }
      return register(bridge.__akCreate(tag, ""), tag)
    },
    createText: value => register(bridge.__akCreate("text", value), "text"),
    setText(node, value) {
      if (state(node).kind !== "text") throw new Error("AppKit: expected a text node")
      bridge.__akSet(node, "value", value)
    },
    setAttr(node, key, value) {
      if (key === "data-testid" || key === "accessibilityIdentifier" || key === "toolTip") {
        bridge.__akAttribute(node, key, value ?? null)
        return
      }
      throw new Error(`AppKit: <${state(node).kind}> does not support attribute '${key}'; use prop()`)
    },
    setProp(node, key, value) {
      const s = state(node), { kind } = s
      if (key === "controlStyle" && !isCustom(kind)) {
        const push = kind === "button" || kind === "sheet"
        if (!push && kind !== "menuButton" && kind !== "checkbox" && kind !== "picker" &&
          !(isInput(kind) && kind !== "textArea")) throw new Error(`AppKit: unsupported controlStyle on <${kind}>`)
        if (value !== undefined && value !== "glass" && !(push && value === "glassProminent")) {
          throw new TypeError(`AppKit: invalid controlStyle on <${kind}>`)
        }
        bridge.__akSet(node, key, JSON.stringify(value ?? null))
        return
      }
      if (!isCustom(kind) && !key.startsWith("accessibility") && workspaceProp(kind, key)) {
        if ((kind === "list" || kind === "table" || kind === "outline") && key === "selection") {
          const ws = s.workspace ??= {}
          if (value === undefined) delete ws.selection
          else if (value === null || typeof value === "string") ws.selection = value
          else throw new TypeError("AppKit: selection must be a row ID or null")
          updateWorkspaceListener(bridge, node, ws)
        }
        bridge.__akSet(node, key, value === undefined ? "null" : encodeProps(kind, value))
        return
      }
      if (isCustom(kind) && key === "props") {
        bridge.__akSet(node, key, encodeProps(kind, value))
        return
      }
      if ((kind === "button" || kind === "checkbox") && key === "keyboardShortcut") {
        bridge.__akSet(node, key, encodeShortcut(value))
        return
      }
      if (isInput(kind) && key === "value") {
        if (value === s.textValue) return
        if (value === undefined) delete s.textValue
        else if (typeof value === "string") s.textValue = value
        else throw new TypeError("AppKit: field value must be a string")
        bridge.__akSet(node, key, s.textValue ?? "")
        updateListener(node, s)
        return
      }
      if (isInput(kind) && key === "selection") {
        if (value !== undefined && (value === null || typeof value !== "object" ||
          !("start" in value) || typeof value.start !== "number" || !Number.isSafeInteger(value.start) || value.start < 0 ||
          !("end" in value) || typeof value.end !== "number" || !Number.isSafeInteger(value.end) || value.end < value.start)) {
          throw new TypeError("AppKit: selection requires ordered nonnegative UTF-16 offsets")
        }
        bridge.__akSet(node, key, value === undefined ? "" : JSON.stringify(value))
        return
      }
      if (isFocusable(kind) && key === "tabOrder") {
        if (value !== undefined && (typeof value !== "number" || !Number.isSafeInteger(value))) {
          throw new TypeError("AppKit: tabOrder must be a safe integer")
        }
        bridge.__akSet(node, key, value === undefined ? "" : String(value))
        return
      }
      if (isFocusable(kind) && (key === "focused" || key === "disabled") ||
        isInput(kind) && key === "readOnly" || (kind === "stack" || kind === "row") && key === "accessibilityGroup") {
        if (value !== undefined && typeof value !== "boolean") throw new TypeError(`AppKit: '${key}' must be a boolean`)
        bridge.__akSet(node, key, value ? "true" : "false")
        return
      }
      if (kind === "picker" && key === "options") {
        bridge.__akSet(node, key, value === undefined ? "[]" : encodeProps(kind, value))
        // Rebuilding the menu can change the native selection even when value didn't change.
        delete s.actual
        if (s.wanted !== undefined) writeControl(node, s, s.wanted)
        return
      }
      if (kind === "checkbox" && key === "checked" || (kind === "slider" || kind === "picker") && key === "value") {
        if (value === undefined) {
          delete s.wanted
        } else if (validControlValue(kind, value)) {
          s.wanted = value
        } else {
          throw new TypeError(`AppKit: '${key}' must be ${kind === "checkbox" ? "a boolean" : kind === "picker" ? "a string" : "a number in [0, 1]"}`)
        }
        if (s.wanted !== undefined) writeControl(node, s, s.wanted)
        else if (kind !== "picker") writeControl(node, s, kind === "checkbox" ? false : 0)
        updateListener(node, s)
        return
      }
      if (!((kind === "button" || kind === "checkbox") && key === "title" ||
        kind === "label" && key === "value" || isInput(kind) && key === "placeholder" ||
        !isCustom(kind) && (key === "accessibilityLabel" || key === "accessibilityHelp" || key === "accessibilityIdentifier"))) {
        throw new Error(`AppKit: unsupported property '${key}' on <${kind}>`)
      }
      if (value !== undefined && typeof value !== "string") {
        throw new TypeError(`AppKit: '${key}' must be a string`)
      }
      bridge.__akSet(node, key, value ?? "")
    },
    insertBefore(parent, node, before) {
      const p = state(parent), s = state(node)
      if (p.kind !== "root" && p.kind !== "stack" && p.kind !== "row" && !workspaceContainer(p.kind) && !p.kind.startsWith("container:")) throw new Error(`AppKit: <${p.kind}> cannot contain children`)
      if (before && state(before).parent !== parent) throw new Error("AppKit: insertion reference is not a child of the parent")
      if (before === node) return
      if (s.kind === "root") throw new Error("AppKit: cannot insert the root")
      for (let ancestor: NativeNode | undefined = parent; ancestor; ancestor = state(ancestor).parent) {
        if (ancestor === node) throw new Error("AppKit: cannot insert an ancestor into its descendant")
      }
      bridge.__akInsert(parent, node, before ?? null)
      detached.delete(node)
      unlink(node, s)
      p.children.splice(before ? p.children.indexOf(before) : p.children.length, 0, node)
      s.parent = parent
    },
    remove(node) {
      const s = state(node)
      if (s.kind === "root") throw new Error("AppKit: cannot remove the root")
      bridge.__akDetach(node)
      detached.add(node)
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
      if (workspaceTag(s.kind)) return workspaceEvents(bridge, node, s.kind, s.workspace ??= {}, handlers, dispatch, options)
      const event = isCustom(s.kind) ? "event" : s.kind === "button" ? "press" :
        s.kind === "checkbox" || s.kind === "slider" || s.kind === "picker" ? "change" : undefined
      for (const name in handlers) {
        if (name !== event && !(name === "focusChange" && isFocusable(s.kind)) &&
          !(isInput(s.kind) && (name === "edit" || name === "selectionChange" || name === "submit"))) {
          throw new Error(`AppKit: unsupported '${name}' event on <${s.kind}>`)
        }
        if (options[name]?.preventDefault) throw new Error(`AppKit: ${s.kind} ${name} is not cancellable`)
      }
      if (Object.keys(handlers).length) s.send = (name, payload) => {
        const handler = handlers[name]
        if (handler !== undefined) dispatch(name, handler, payload)
      }
      else delete s.send
      updateListener(node, s)
      const observe = handlers.focusChange !== undefined
      if (observe !== !!s.observingFocus) {
        s.observingFocus = observe
        bridge.__akObserveFocus(node, observe)
      }
    }
  }
}

/** Options are the pinned upstream options, with AppKit tags in the root fallback. */
export type MountOptions<Events, RF = never> = NonNullable<Parameters<
  typeof Renderer.mount<string, unknown, unknown, unknown, Events, never, Elements, RF>
>[3]>

/** Closing the caller's Effect Scope unmounts its views and releases their targets. */
export function mount<Name extends string, Props, Model, Msg, Events, R, RF = never, RP = never>(
  bridge: Bridge,
  root: Component.Members<Name, Props, Model, Msg, Events, R, Elements, any>,
  props: NoInfer<Props> | Effect.Effect<NoInfer<Props>, never, RP>,
  options?: MountOptions<Events, RF>
) {
  const run = (didCommit?: () => void) => {
    const host = makeHost(bridge)
    return Renderer.mount(root, props, bridge.__akRoot, options).pipe(
      Effect.provideService(Renderer.Renderer, { host: didCommit ? {
        ...host, commit() { host.commit?.(); didCommit() }
      } : host }),
      Effect.provideService(AppKit, bridge)
    )
  }
  return hasDevTools(bridge) ? withDevTools(bridge, run) : run()
}

type Framework = AppKit | Renderer.Renderer | Scope.Scope

/**
 * Mounts a root in the current EffectAppKitView and replaces its previous root.
 * The view calls the returned unmount function on close; callers can also stop early.
 * A supplied `layer` is built once in the root scope, before effectful props.
 * Props, the root, its commands and subscriptions all use that same environment.
 */
export function start<Name extends string, Props, Model, Msg, Events>(
  root: Component.Members<Name, Props, Model, Msg, Events, Framework, Elements, any>,
  props: NoInfer<Props> | Effect.Effect<NoInfer<Props>, never, Framework>,
  options?: MountOptions<Events, Framework>
): () => void
export function start<Name extends string, Props, Model, Msg, Events, Services, E>(
  root: Component.Members<Name, Props, Model, Msg, Events, Framework | NoInfer<Services>, Elements, any>,
  props: NoInfer<Props> | Effect.Effect<NoInfer<Props>, never, Framework | NoInfer<Services>>,
  options: MountOptions<Events, Framework | NoInfer<Services>> & { readonly layer: Layer.Layer<Services, E> }
): () => void
export function start<Name extends string, Props, Model, Msg, Events>(
  root: Component.Members<Name, Props, Model, Msg, Events, Framework, Elements, any>,
  props: NoInfer<Props> | Effect.Effect<NoInfer<Props>, never, Framework>,
  options?: MountOptions<Events, Framework> & { readonly layer?: Layer.Layer<never, unknown> }
): () => void {
  const bridge = globalThis as typeof globalThis & Bridge & {
    __akUnmount?: () => void
    __akSetRootProps?: (json: string) => void
  }
  if (!bridge.__akRoot) throw new Error("effect-appkit: start() requires an EffectAppKitView")
  bridge.__akUnmount?.()
  const scope = Scope.makeUnsafe()
  let interrupt: (() => void) | undefined
  const unmount = () => {
    if (bridge.__akUnmount !== unmount) return
    delete bridge.__akUnmount
    delete bridge.__akSetRootProps
    interrupt?.()
    Effect.runSync(Scope.close(scope, Exit.void))
  }
  bridge.__akUnmount = unmount
  try {
    let live: Renderer.Root<Model, Msg, Props> | undefined
    let pending: { value: Props } | undefined
    const decode = Schema.decodeUnknownSync(root.props)
    bridge.__akSetRootProps = json => {
      const value = decode(JSON.parse(json))
      if (live) live.setProps(value)
      else pending = { value }
    }
    const program = mount(bridge, root, props, options)
    const boot = options?.layer === undefined ? program : Effect.flatMap(
      Layer.buildWithScope(options.layer, scope), context => Effect.provideContext(program, context))
    const fiber = Effect.runFork(boot.pipe(Scope.provide(scope)))
    interrupt = () => fiber.interruptUnsafe()
    const immediate = fiber.pollUnsafe()
    if (immediate && Exit.isFailure(immediate)) Effect.runSync(immediate)
    fiber.addObserver(exit => {
      if (bridge.__akUnmount !== unmount) return
      if (Exit.isSuccess(exit)) {
        live = exit.value
        if (pending) { live.setProps(pending.value); pending = undefined }
      } else {
        console.error("AppKit: asynchronous mount failed", String(exit.cause))
        unmount()
      }
    })
  } catch (error) {
    unmount()
    throw error
  }
  return unmount
}
