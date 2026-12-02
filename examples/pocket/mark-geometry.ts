import type { VectorLayer } from "effect-swiftui/drawing"

// Shared data only: the live notebook and offline WidgetKit resource use identical paths.
const ramp = (start: number, end: number, from = 0, to = 1) => ({ start, end, from, to })
const check = [{ x: 0.27, y: 0.53 }, { x: 0.44, y: 0.69 }, { x: 0.75, y: 0.34 }]
export const dial: readonly VectorLayer[] = [
  { shape: "ellipse", radius: 0.45, color: "blue", stroke: 0.095, dash: [0.0005, 0.18], opacity: ramp(0, 1 / 30, 1, 0) },
  { shape: "ellipse", radius: 0.45, color: "blue", stroke: 0.095, opacity: ramp(0, 1 / 30) },
  { shape: "sector", radius: ramp(1, 1.09, 0.3, 0.5), turns: ramp(0, 1), color: "blue" },
  { shape: "polyline", points: check, trim: ramp(1, 1.09), color: "white", stroke: 0.13 }
]
export const box: readonly VectorLayer[] = [
  { shape: "roundedRect", width: 1 - 1.35 / 16, corner: (5.7 - 0.675) / (16 - 1.35), color: "primary", stroke: 1.35 / 16, opacity: ramp(0, 0.25, 0.5, 0) },
  { shape: "roundedRect", width: { ...ramp(0.2, 1, 0.68, 1), easeOut: true }, corner: 5.7 / 16, color: "blue", opacity: ramp(0, 0.2) },
  { shape: "polyline", points: check, trim: ramp(0.27, 0.95), color: "white", stroke: 1.95 / 16 }
]

export function dialPhase(fraction: number) {
  const clamped = Math.max(0, Math.min(1, fraction))
  return clamped === 1 ? 1.09 : clamped
}
