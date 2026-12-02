import { expect, test } from "bun:test"
import * as View from "@effect/ui/View"
import { vocabulary, type Elements } from "effect-swiftui"
import { VectorDrawing, type DrawingProps } from "effect-swiftui/drawing"
import { notebookTaskRow, notebookTitle } from "../../examples/pocket/marks"

const h = vocabulary.tags as unknown as View.Tags<Elements, string>

test("a completed heading announces 100%, not its delayed seal phase", () => {
  const title = View.build(notebookTitle(h, { title: "The route", fraction: 1, delay: 0.16 }), [])
  expect(title.props.props).toEqual({ label: "The route", heading: true, percent: 1 })
  const row = title.children[0]
  const mark = row._tag === "Element" && row.children[0]
  expect(mark && mark._tag === "Element" && mark.props.props).toMatchObject({ phase: 1.09, animation: { delay: 0.16 } })
})

test("queue checkbox and open document dispatch independent actions", () => {
  const props = { title: "Pack map", done: true, due: "Today", change: (done: boolean) => String(done) }
  const wholeRow = View.build(notebookTaskRow(h, { ...props, large: true }), [])
  expect(wholeRow.props.props).toMatchObject({ checked: true, minHeight: 44, fillWidth: true, hint: "Today" })
  const queue = View.build(notebookTaskRow(h, { ...props, open: () => "open" }), [])
  const events = queue.children.map(c => c._tag === "Element" && typeof c.handlers.event === "function" && c.handlers.event(false))
  expect(events).toEqual(["false", "open"])
})

test("drawing bounds reject excessive work, degenerate tracks and invalid geometry", () => {
  const draw = (props: Partial<DrawingProps>) => VectorDrawing({ size: 16, phase: 0, layers: [], ...props })
  for (const bad of [
    { size: 257 }, { phase: NaN }, { animation: { curve: "linear", seconds: -1 } },
    { layers: Array(33).fill({ shape: "ellipse", color: "primary", radius: 0.25 }) },
    { layers: [{ shape: "sector", color: "blue", radius: 1, turns: 0.5 }] },
    { layers: [{ shape: "roundedRect", color: "accent", width: { start: 1, end: 1, from: 0, to: 1 }, corner: 0.1 }] },
    { layers: [{ shape: "polyline", color: "primary", points: Array(65).fill({ x: 0, y: 0 }) }] }
  ] satisfies Partial<DrawingProps>[]) expect(() => draw(bad)).toThrow(RangeError)
})
