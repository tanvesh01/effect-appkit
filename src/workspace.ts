import * as View from "@effect/ui/View"
import type * as Renderer from "@effect/ui/Renderer"
import type { NativeNode } from "./appkit.js"
import type { UserFile } from "./services.js"

/** Sizes are AppKit points, not pixels. Omitted constraints are removed. */
export type ViewSize = { width?: number; height?: number; minWidth?: number; minHeight?: number }
export type StackProps = { size: ViewSize; spacing: number; padding: number; alignment: "leading" | "center" | "trailing" | "fill" }
export type TextStyle = { font?: "body" | "headline" | "title" | "caption" | "monospaced" | "display" | "eyebrow"; color?: "label" | "secondary" | "accent" | "red"; wrap?: boolean }
export type CollectionRow = { readonly id: string; readonly title: string; readonly cells?: Readonly<Record<string, string>>; readonly children?: readonly CollectionRow[] }
export type WorkspaceAction = { readonly id: string; readonly title: string; readonly symbol?: string; readonly key?: string }
export type InputModifiers = { shift: boolean; command: boolean; option: boolean; control: boolean }
export type PointerInput = InputModifiers & { phase: "down" | "up" | "move" | "drag"; x: number; y: number; button: number; clicks: number }
export type KeyInput = InputModifiers & { phase: "down" | "up"; characters: string; code: number; repeat: boolean }

type Sized = { size: ViewSize; accessibilityLabel: string; accessibilityHelp: string; accessibilityIdentifier: string }
type Rows = { rows: readonly CollectionRow[]; selection: string | null }
type Columns = { columns: readonly { id: string; title: string; width?: number }[] }
type Actions = { action: string }
type Dismiss = { dismiss: null }
type Selection = { select: string | null }
interface Leaf<M, P, E = {}> extends View.ElementBuilder<M, never, E, NativeNode> {
  prop<K extends keyof (P & Sized) & string>(key: K, value: (P & Sized)[K]): this
}
interface Box<M, P, E = {}> extends View.ContainerBuilder<M, never, E, NativeNode> {
  prop<K extends keyof (P & Sized) & string>(key: K, value: (P & Sized)[K]): this
}

export type WorkspaceTags<M> = {
  grid: Box<M, { columns: number; spacing: number }>
  split: Box<M, { axis: "horizontal" | "vertical" }>
  scroll: Box<M, {}, { scroll: { x: number; y: number } }>
  material: Box<M, { material: "sidebar" | "content" | "header" | "popover" }>
  glass: Box<M, {}>
  image: Leaf<M, { source: ({ symbol: string } | { fileURL: string }) & { description: string } }>
  list: Leaf<M, Rows, Selection>
  table: Leaf<M, Rows & Columns, Selection>
  outline: Leaf<M, Rows & Columns, Selection>
  desktop: Box<M, { title: string; toolbar: readonly WorkspaceAction[]; commands: readonly WorkspaceAction[]; contextMenu: readonly WorkspaceAction[]; windowAction: {id: string; action: "minimize" | "zoom" | "close"} }, Actions>
  navigation: Box<M, { page: number }>
  menuButton: Leaf<M, { title: string; items: readonly WorkspaceAction[]; controlStyle: "glass" }, Actions>
  popover: Box<M, { title: string }, Dismiss>
  sheet: Box<M, { title: string; controlStyle: "glass" | "glassProminent" }, Dismiss>
  alert: Leaf<M, { title: string; message: string; detail: string; items: readonly WorkspaceAction[] }, Actions>
  inputArea: Box<M, { label: string; dragText: string }, {
    hover: boolean; pointer: PointerInput; key: KeyInput; resize: { width: number; height: number }; drop: { files: readonly string[]; text: string | null }
    fileDrop: UserFile
  }>
}
export const workspaceTags = {
  grid: new View.ContainerBuilder("grid"), split: new View.ContainerBuilder("split"), scroll: new View.ContainerBuilder("scroll"),
  material: new View.ContainerBuilder("material"), image: new View.ElementBuilder("image"),
  glass: new View.ContainerBuilder("glass"),
  list: new View.ElementBuilder("list"), table: new View.ElementBuilder("table"), outline: new View.ElementBuilder("outline"),
  desktop: new View.ContainerBuilder("desktop"), navigation: new View.ContainerBuilder("navigation"), menuButton: new View.ElementBuilder("menuButton"),
  popover: new View.ContainerBuilder("popover"), sheet: new View.ContainerBuilder("sheet"), alert: new View.ElementBuilder("alert"),
  inputArea: new View.ContainerBuilder("inputArea")
}
type Tag = keyof typeof workspaceTags
export function workspaceTag(name: string): name is Tag { return Object.hasOwn(workspaceTags, name) }
export function workspaceContainer(name: string) { return workspaceTag(name) && workspaceTags[name] instanceof View.ContainerBuilder }
export function workspaceProp(kind: string, key: string) {
  return workspaceTag(kind) || key === "size" && !kind.startsWith("custom:") ||
    (kind === "row" || kind === "stack") && ["spacing", "alignment", "padding"].includes(key) || kind === "label" && key === "textStyle"
}
const events: Partial<Record<Tag, readonly string[]>> = {
  list: ["select"], table: ["select"], outline: ["select"], desktop: ["action"], menuButton: ["action"],
  popover: ["dismiss"], sheet: ["dismiss"], alert: ["action"], scroll: ["scroll"], inputArea: ["pointer", "key", "hover", "resize", "drop", "fileDrop"]
}
export interface WorkspaceBridge {
  __akWorkspaceEvents(node: NativeNode, names: string, callback: ((name: string, value: unknown) => void) | null): void
  __akSet(node: NativeNode, key: string, value: string): void
}
export type WorkspaceState = { selection?: string | null; names?: string; wanted?: string; receive?: (name: string, value: unknown) => void }
export function workspaceEvents(bridge: WorkspaceBridge, node: NativeNode, kind: Tag, state: WorkspaceState,
  handlers: Readonly<Record<string, View.Handler<unknown, any>>>, dispatch: Renderer.Dispatch, options: Readonly<Record<string, View.EventOptions>>) {
  const names = Object.keys(handlers)
  for (const name of names) {
    if (!events[kind]?.includes(name)) throw new Error(`AppKit: unsupported '${name}' event on <${kind}>`)
    if (options[name]?.preventDefault) throw new Error(`AppKit: ${kind} ${name} is not cancellable`)
  }
  state.wanted = names.sort().join(",")
  state.receive = (name, value) => {
    const handler = handlers[name]
    if (handler !== undefined) dispatch(name, handler, value)
  }
  updateWorkspaceListener(bridge, node, state)
}
export function updateWorkspaceListener(bridge: WorkspaceBridge, node: NativeNode, state: WorkspaceState) {
  const mask = state.wanted || (state.selection !== undefined ? "select" : "")
  if (mask === (state.names ?? "")) return
  state.names = mask
  bridge.__akWorkspaceEvents(node, mask, mask ? (name, value) => {
    state.receive?.(name, value)
    if (name === "select" && state.selection !== undefined && state.selection !== value) queueMicrotask(() => {
      if (state.names && state.selection !== undefined && state.selection !== value) bridge.__akSet(node, "selection", JSON.stringify(state.selection))
    })
  } : null)
}
