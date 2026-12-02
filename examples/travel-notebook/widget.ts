// Build-time only: `bun examples/travel-notebook/widget.ts > NextStopViews.json`.
// Bundle that resource in NextStop.appex. The extension binds trip.json values natively.
import { box, dial, dialPhase } from "../pocket/mark-geometry"
import type { DrawingProps } from "effect-swiftui/drawing"

type Slot = { slot: "title" | "completed" | "total" | `task${number}` }
type Message = (string | Slot)[]
type Font = "caption" | "subheadline" | "boldSubheadline" | "headline"
type Node = { column: { spacing: number; children: Node[] } }
  | { row: { children: Node[]; spacing?: number; accentable?: boolean } } | { spacer: Record<string, never> }
  | { text: { value: Message; font: Font; secondary?: boolean; monospacedDigits?: boolean; lineLimit?: number; fixedTextHeight?: boolean } }
  | { symbol: { name: string } } | { vector: { drawing: DrawingProps; percentSlot?: "progress" } }
type Card = { root: Node; accessibilityLabel: Message; fillHeight: boolean }

const slot = (slot: Slot["slot"]): Slot => ({ slot })
const title = slot("title")
const progress: Message = [slot("completed"), " of ", slot("total"), " done"]

function ready(compact: boolean, upcoming: number, empty = false): Card {
  const status = upcoming === 0 ? "Checklist" : upcoming === 1 ? "Next stop" : "Next stops"
  const emptyMessage = empty ? "No stops planned" : "All stops ready"
  const children: Node[] = [{ row: { spacing: 9, accentable: true, children: [
    { vector: { drawing: { layers: dial, size: compact ? 16 : 22, phase: dialPhase(!empty && !upcoming ? 1 : 0) },
      ...(upcoming ? { percentSlot: "progress" as const } : {}) } },
    { text: { value: [compact ? status : title], font: compact ? "boldSubheadline" : "headline" } }
  ] } }]
  if (!compact) {
    const row: Node[] = [{ text: { value: [status], font: "caption", secondary: true } }, { spacer: {} }]
    if (!empty) row.push({ text: { value: progress, font: "caption", secondary: true, monospacedDigits: true } })
    children.push({ row: { children: row } })
  }
  const details: Message = []
  for (let index = 0; index < upcoming; index++) {
    const item = slot(`task${index}`)
    children.push({ row: { spacing: 12, children: [
      { vector: { drawing: { layers: box, size: 16, phase: 0 } } },
      { text: { value: [item], font: compact ? "caption" : "subheadline", lineLimit: compact ? 2 : 1, fixedTextHeight: true } }
    ] } })
    if (index > 0) details.push("; ")
    details.push(item)
  }
  if (!upcoming) {
    children.push({ text: { value: [emptyMessage], font: "subheadline" } })
    details.push(emptyMessage)
  }
  return { root: { column: { spacing: 5, children } }, fillHeight: true,
    accessibilityLabel: [title, `. ${status}: `, ...details, ".", ...(empty ? [] : [" ", ...progress, "."])] }
}

function family(id: "systemSmall" | "systemMedium", limit: number) {
  const compact = id === "systemSmall"
  return { id, accessibilityLimit: 1, empty: ready(compact, 0, true),
    // Indexed by the number of visible incomplete tasks, capped at the last authored layout.
    upcoming: Array.from({ length: limit + 1 }, (_, count) => ready(compact, count)) }
}

function notice(title: string, message: string, symbol: string): Card {
  return { root: { column: { spacing: 5, children: [
    { symbol: { name: symbol } }, { text: { value: [title], font: "headline" } },
    { text: { value: [message], font: "caption", secondary: true } }
  ] } }, fillHeight: false, accessibilityLabel: [title, ". ", message] }
}

export const nextStop = {
  displayName: "Next Stop", description: "See upcoming items on your Travel Notebook checklist.",
  families: [family("systemSmall", 2), family("systemMedium", 3)],
  notStarted: notice("No itinerary yet", "Open Travel Notebook to start.", "map"),
  unreadable: notice("Can’t read itinerary", "Open Travel Notebook to check it.", "exclamationmark.triangle"),
  example: { title: "From Naples to the Alps", tasks: [
    { id: "levanto", title: "Book a room in Levanto", done: true },
    { id: "turin-train", title: "Choose the train to Turin", done: false },
    { id: "hut", title: "Reserve a bunk near Courmayeur", done: false }
  ] }
}

if (import.meta.main) console.log(JSON.stringify(nextStop))
