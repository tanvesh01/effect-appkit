import "./runtime.js"
import * as Component from "@effect/ui/Component"
import * as Renderer from "@effect/ui/Renderer"
import * as View from "@effect/ui/View"
import * as Context from "effect/Context"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Scope from "effect/Scope"

/** JavaScriptCore exports native objects, not indexes into a node registry. */
export interface NativeNode { readonly _nativeNode: unique symbol }
type Kind = "root" | "stack" | "button" | "label" | "text"

export interface Bridge {
  readonly __akRoot: NativeNode
  __akCreate(kind: Kind, value: string): NativeNode
  __akInsert(parent: NativeNode, node: NativeNode, before: NativeNode | null): void
  __akRemove(node: NativeNode): void
  __akSet(node: NativeNode, key: string, value: string): void
  __akListen(node: NativeNode, callback: (() => void) | null): void
}

export class AppKit extends Context.Service<AppKit, Bridge>()("effect-appkit/AppKit") {}

type Tags<Msg> = {
  readonly stack: View.ContainerBuilder<Msg, never, {}, NativeNode>
  readonly button: View.ElementBuilder<Msg, never, { press: undefined }, NativeNode>
  readonly label: View.ElementBuilder<Msg, never, {}, NativeNode>
}
export interface Elements extends View.Elements {
  readonly Tags: Tags<this["Msg"]>
  readonly Host: AppKit
}
export const vocabulary: View.Vocabulary<Elements> = {
  name: "appkit",
  tags: {
    stack: new View.ContainerBuilder("stack"),
    button: new View.ElementBuilder("button"),
    label: new View.ElementBuilder("label")
  },
  textParents: ["stack"]
}
/** Defines an Effect UI component with the AppKit element and event vocabulary. */
export const component = Component.withElements(vocabulary)

type State = {
  kind: Kind
  children: NativeNode[]
  parent?: NativeNode
  listening: boolean
}

/** Build one host per native root; all hierarchy mutations go through it. */
export function makeHost(bridge: Bridge): Renderer.Host<NativeNode> {
  const states = new WeakMap<NativeNode, State>()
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
  function clearListeners(node: NativeNode) {
    const s = state(node)
    if (s.listening) {
      bridge.__akListen(node, null)
      s.listening = false
    }
    for (const child of s.children) clearListeners(child)
  }
  return {
    elements: [vocabulary.name], controlled: new Set(), runsMounts: true,
    createElement(tag) {
      if (tag !== "stack" && tag !== "button" && tag !== "label") {
        throw new Error(`AppKit: unsupported element <${tag}>`)
      }
      return register(bridge.__akCreate(tag, ""), tag)
    },
    createText: value => register(bridge.__akCreate("text", value), "text"),
    setText(node, value) {
      if (state(node).kind !== "text") throw new Error("AppKit: expected a text node")
      bridge.__akSet(node, "value", value)
    },
    setAttr(node, key) {
      throw new Error(`AppKit: <${state(node).kind}> does not support attribute '${key}'; use prop()`)
    },
    setProp(node, key, value) {
      const { kind } = state(node)
      if (!(kind === "button" && key === "title" || kind === "label" && key === "value")) {
        throw new Error(`AppKit: unsupported property '${key}' on <${kind}>`)
      }
      if (value !== undefined && typeof value !== "string") {
        throw new TypeError(`AppKit: '${key}' must be a string`)
      }
      bridge.__akSet(node, key, value ?? "")
    },
    insertBefore(parent, node, before) {
      const p = state(parent), s = state(node)
      if (p.kind !== "root" && p.kind !== "stack") throw new Error(`AppKit: <${p.kind}> cannot contain children`)
      if (before && state(before).parent !== parent) throw new Error("AppKit: insertion reference is not a child of the parent")
      if (before === node) return
      if (s.kind === "root") throw new Error("AppKit: cannot insert the root")
      for (let ancestor: NativeNode | undefined = parent; ancestor; ancestor = state(ancestor).parent) {
        if (ancestor === node) throw new Error("AppKit: cannot insert an ancestor into its descendant")
      }
      bridge.__akInsert(parent, node, before ?? null)
      unlink(node, s)
      p.children.splice(before ? p.children.indexOf(before) : p.children.length, 0, node)
      s.parent = parent
    },
    remove(node) {
      const s = state(node)
      if (s.kind === "root") throw new Error("AppKit: cannot remove the root")
      clearListeners(node)
      bridge.__akRemove(node)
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
      for (const event in handlers) {
        if (s.kind !== "button" || event !== "press") throw new Error(`AppKit: unsupported '${event}' event on <${s.kind}>`)
        if (options[event]?.preventDefault) throw new Error("AppKit: button press is not cancellable")
      }
      const handler = handlers.press
      if (handler !== undefined) {
        bridge.__akListen(node, () => { dispatch("press", handler, undefined) })
        s.listening = true
      } else if (s.listening) {
        bridge.__akListen(node, null)
        s.listening = false
      }
    }
  }
}

/** Closing the caller's Effect Scope unmounts its views and releases their targets. */
export function mount<Name extends string, Props, Model, Msg, Events, R>(
  bridge: Bridge,
  root: Component.Members<Name, Props, Model, Msg, Events, R, Elements, any>,
  props: NoInfer<Props>
) {
  return Renderer.mount(root, props, bridge.__akRoot).pipe(
    Effect.provideService(Renderer.Renderer, { host: makeHost(bridge) }),
    Effect.provideService(AppKit, bridge)
  )
}

/**
 * Mounts a root in the current EffectAppKitView and replaces its previous root.
 * The view calls the returned unmount function on close; callers can also stop early.
 * Provide application-specific services on the component or use scoped `mount`.
 */
export function start<Name extends string, Props, Model, Msg, Events>(
  root: Component.Members<Name, Props, Model, Msg, Events, AppKit | Renderer.Renderer | Scope.Scope, Elements, any>,
  props: NoInfer<Props>
): () => void {
  const bridge = globalThis as typeof globalThis & Bridge & { __akUnmount?: () => void }
  if (!bridge.__akRoot) throw new Error("effect-appkit: start() requires an EffectAppKitView")
  bridge.__akUnmount?.()
  const scope = Scope.makeUnsafe()
  const unmount = () => {
    if (bridge.__akUnmount !== unmount) return
    delete bridge.__akUnmount
    Effect.runSync(Scope.close(scope, Exit.void))
  }
  bridge.__akUnmount = unmount
  try {
    Effect.runSync(mount(bridge, root, props).pipe(Scope.provide(scope)))
  } catch (error) {
    unmount()
    throw error
  }
  return unmount
}
