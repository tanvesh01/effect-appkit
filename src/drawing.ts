import { defineNativeContainer, defineNativeView } from "./swiftui.js"

/** All geometry is in a unit square. Tracks clamp outside their phase interval. */
export type VectorScalar = number | {
  readonly start: number; readonly end: number; readonly from: number; readonly to: number; readonly easeOut?: boolean
}
export type VectorInk = "primary" | "secondary" | "blue" | "white" | "accent"
type Paint = {
  readonly color: VectorInk; readonly opacity?: VectorScalar
  /** Width and dash lengths are fractions of the mark size. No stroke means fill. */
  readonly stroke?: number; readonly dash?: readonly number[]
}
export type VectorLayer = Paint & (
  | { readonly shape: "ellipse"; readonly radius: VectorScalar }
  | { readonly shape: "sector"; readonly radius: VectorScalar; readonly turns: VectorScalar }
  | { readonly shape: "roundedRect"; readonly width: VectorScalar; readonly corner: number }
  | { readonly shape: "polyline"; readonly points: readonly { readonly x: number; readonly y: number }[]; readonly trim?: VectorScalar }
)
export type DrawingProps = {
  readonly size: number; readonly scaled?: boolean; readonly phase: number; readonly layers: readonly VectorLayer[]
  readonly animation?: { readonly curve: "linear" | "easeInOut"; readonly seconds: number; readonly delay?: number }
}
const nativeDrawing = defineNativeView<DrawingProps>("EffectSwiftUI.VectorDrawing")
function bounded(n: number, max = 1, min = 0) {
  if (!Number.isFinite(n) || n < min || n > max) throw new RangeError(`VectorDrawing: expected ${min}…${max}`)
}
function scalar(s: VectorScalar, max = 1) {
  if (typeof s === "number") return bounded(s, max)
  bounded(s.start, 2); bounded(s.end, 2)
  if (s.start >= s.end) throw new RangeError("VectorDrawing: empty track interval")
  bounded(s.from, max); bounded(s.to, max)
}
/** Decorative, noninteractive drawing. Reduce Motion disables phase interpolation and delay. */
export function VectorDrawing<Msg = never>(props: DrawingProps) {
  bounded(props.size, 256, 1); bounded(props.phase, 2); bounded(props.layers.length, 32)
  if (props.animation) {
    if (!["linear", "easeInOut"].includes(props.animation.curve)) throw new TypeError("VectorDrawing: unknown curve")
    bounded(props.animation.seconds, 2); bounded(props.animation.delay ?? 0, 2)
  }
  for (const l of props.layers) {
    if (!["primary", "secondary", "blue", "white", "accent"].includes(l.color)) throw new TypeError("VectorDrawing: unknown ink")
    scalar(l.opacity ?? 1)
    if (l.stroke !== undefined) bounded(l.stroke, 1, 0.001)
    if (l.dash) { bounded(l.dash.length, 8, 1); l.dash.forEach(n => bounded(n, 1, 0.0001)) }
    switch (l.shape) {
      case "ellipse": scalar(l.radius, 0.5); break
      case "sector": scalar(l.radius, 0.5); scalar(l.turns); break
      case "roundedRect": scalar(l.width); bounded(l.corner, 0.5); break
      case "polyline":
        bounded(l.points.length, 64, 2); l.points.forEach(p => { bounded(p.x); bounded(p.y) }); scalar(l.trim ?? 1); break
      default: throw new TypeError("VectorDrawing: unknown shape")
    }
  }
  return nativeDrawing<Msg>(props)
}

export type SemanticLabelProps = {
  readonly label: string; readonly hint?: string; readonly identifier?: string; readonly heading?: boolean
  readonly selected?: boolean; readonly percent?: number; readonly value?: string; readonly disabled?: boolean
  readonly minHeight?: number; readonly fillWidth?: boolean
}
/** Combine Effect children as a single heading/value, or use them as the label of a native button/toggle. */
export const SemanticGroup = defineNativeContainer<SemanticLabelProps>("EffectSwiftUI.SemanticGroup")
export const ActionLabel = defineNativeContainer<SemanticLabelProps, boolean>("EffectSwiftUI.ActionLabel")
export const ToggleLabel = defineNativeContainer<SemanticLabelProps & { readonly checked: boolean }, boolean>("EffectSwiftUI.ToggleLabel")
/** Lay out label and accessory horizontally at the baseline; stack at accessibility sizes. */
export const AdaptiveLabelRow = defineNativeContainer<{ readonly spacing: number }>("EffectSwiftUI.AdaptiveLabelRow")
/** Text decoration inherited by this container's label. */
export const StrikeLabel = defineNativeContainer<{ readonly active: boolean }>("EffectSwiftUI.StrikeLabel")
