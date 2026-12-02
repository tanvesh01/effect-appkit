import type * as View from "@effect/ui/View"
import type { Elements } from "effect-swiftui"
import {
  ActionLabel, AdaptiveLabelRow, SemanticGroup, StrikeLabel, ToggleLabel, VectorDrawing
} from "effect-swiftui/drawing"
import { box, dial, dialPhase } from "./mark-geometry"

type Tags<M> = Pick<View.Tags<Elements, M>, "row" | "label">
export function completionDial<M = never>(fraction: number, size = 24, delay = 0) {
  return VectorDrawing<M>({ phase: dialPhase(fraction), size, layers: dial,
    animation: { curve: "easeInOut", seconds: fraction >= 1 ? 0.38 : 0.23, delay } })
}
export function checkboxGlyph<M = never>(done: boolean, large = false, delay = 0) {
  return VectorDrawing<M>({ phase: done ? 1 : 0, size: large ? 22 : 16, scaled: large, layers: box,
    animation: { curve: "linear", seconds: done ? 0.18 : 0.05, delay } })
}

export interface NotebookHeadingOptions<M> {
  readonly title: string; readonly fraction: number; readonly selected?: boolean
  readonly open?: () => M; readonly delay?: number
}
/** A heading announces committed progress; the decorative dial can lag behind it. */
export function notebookTitle<M>(h: Tags<M>, p: NotebookHeadingOptions<M>) {
  const percent = Math.max(0, Math.min(1, p.fraction))
  const props = { label: p.title, percent, heading: true }
  const group = p.open ? ActionLabel<M>({ ...props, selected: p.selected ?? false, minHeight: 30, fillWidth: true }, p.open) : SemanticGroup<M>(props)
  return group.children(h.row.prop("style", { spacing: p.open ? 12 : 9 }).children(
    completionDial<M>(percent, p.open ? 16 : 24, p.delay),
    h.label.prop("value", p.title).prop("style", { textStyle: p.open ? "headline" : "title" }).prop("bold", true)
      .prop("lineLimit", p.open ? 1 : undefined)
  ))
}

export interface NotebookRowOptions<M> {
  readonly title: string; readonly done: boolean; readonly due?: string; readonly identifier?: string
  readonly disabled?: boolean; readonly large?: boolean; readonly delay?: number
  readonly change: (done: boolean) => M; readonly open?: () => M
}
/** With `open`, the checkbox and document are independent native actions. Otherwise the entire row toggles. */
export function notebookTaskRow<M>(h: Tags<M>, p: NotebookRowOptions<M>) {
  const toggle = ToggleLabel<M>({ label: p.title, checked: p.done, hint: p.due ?? "", disabled: p.disabled ?? false,
    ...(p.identifier ? { identifier: p.identifier } : {}), minHeight: p.large ? 44 : 27, fillWidth: !p.open }, p.change)
  const glyph = checkboxGlyph<M>(p.done, p.large, p.delay)
  const text = AdaptiveLabelRow<M>({ spacing: p.open ? 7 : 10 }).children(
    StrikeLabel<M>({ active: p.done }).children(h.label.prop("value", p.title)
      .prop("lineLimit", p.open ? 1 : undefined)
      .prop("style", { textStyle: p.large ? "title3" : "body", opacity: p.done && !p.large ? (p.open ? 0.42 : 0.28) : 1,
        foreground: p.large && p.done ? "secondary" : "primary" })),
    !!p.due && h.label.prop("value", p.due).prop("style", { textStyle: "caption", foreground: "secondary", padding: 3, cornerRadius: 5,
      fill: { light: "#ECEEF0", dark: "#383A3C" }, opacity: p.done ? 0.48 : 1 })
  )
  const row = h.row.prop("style", { spacing: 12 })
  return p.open ? row.children(toggle.children(glyph),
    ActionLabel<M>({ label: p.title, hint: "Open document", fillWidth: true, minHeight: 40.5, disabled: p.disabled ?? false }, p.open).children(text)) :
    toggle.children(row.children(glyph, text))
}
