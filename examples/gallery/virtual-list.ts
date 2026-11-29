import "effect-appkit/runtime"
import * as Command from "@effect/ui/Command"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Virtualizer from "@effect/ui/Virtualizer"
import * as Schema from "effect/Schema"
import { component, ref, ScrollTo, start, type CollectionRow } from "effect-appkit"

const words = [
  "The build finished without warnings.", "Can you take a look at the failing check on the release branch before lunch?",
  "Shipped.", "I moved the meeting to Thursday so everyone from the design team can join, and I attached the notes from last week.",
  "Sounds good to me.", "The new dashboard loads in under a second now, even with the full year of data selected."
]
const textOf = (i: number) => words[i * 7 % words.length]!
const count = 100_000, viewport = 276
const heights = [32, 48, 64] as const
const listProps = { count, itemSize: 48, measure: false, sizes: Array.from({ length: count }, (_, i) => heights[i % 3]!) }
const initial = Virtualizer.init(listProps)
const totalHeight = Virtualizer.plan(initial, listProps).total
function moved(model: Virtualizer.Model, y: number) {
  const start = Math.max(0, Math.min(y, totalHeight - viewport))
  return Virtualizer.update(model, listProps, Virtualizer.Message.MovedViewport({ start, height: viewport, length: totalHeight,
    anchor: null, atStart: start === 0, atEnd: start + viewport >= totalHeight, overflowing: true, scrolled: null })).model
}
const firstWindow = moved(initial, 0)
const landmarks = [0, 50_000, count - 1] as const
const listRef = ref("large-list")
const columns = [{ id: "title", title: "#", width: 60 }, { id: "customer", title: "Customer", width: 112 },
  { id: "note", title: "Note", width: 255 }, { id: "status", title: "Status", width: 85 }, { id: "amount", title: "Amount", width: 80 }]
const statuses = ["Paid", "Pending", "Refunded"]
let invoices: CollectionRow[] | undefined
const invoiceRows = () => invoices ??= Array.from({ length: 10_000 }, (_, i) => ({ id: String(i), title: String(i), cells: {
  customer: `Customer ${i * 37 % 1000}`, note: textOf(i).slice(0, 18 + i % 5 * 6), status: statuses[i % 3]!, amount: `$${(i * 7919 % 100_000 / 100).toFixed(2)}`
} }))
const totals = ["Known total", "Unknown total", "Not specified"]
const resultPages = totals.map((_, mode) => Array.from({ length: 50 }, (_, i) => ({ id: String(i + 201),
  title: `Result ${201 + i}${mode === 0 ? `  ·  ${201 + i} of 10,000` : mode === 1 ? `  ·  Position ${201 + i}` : ""}` })))
const scenarios = ["Large list", "Invoice table", "Paged results"]
const M = UiSchema.TaggedEnum({ Scenario: { id: Schema.Number }, Scroll: { y: Schema.Number }, Jump: { slot: Schema.Number },
  Revealed: { ok: Schema.Boolean }, Total: { mode: Schema.Number }, Select: { id: Schema.NullOr(Schema.String) } })
const Gallery = component({ name: "VirtualCollections", message: M, model: Schema.Struct({ scenario: Schema.Number, list: Virtualizer.Model,
  mode: Schema.Number, selected: Schema.NullOr(Schema.String), jumpFailed: Schema.Boolean }) }).make({
  init: () => ({ scenario: 0, list: firstWindow, mode: 0, selected: null, jumpFailed: false }),
  update: {
    Scenario: ($, { id }) => id === $.model.scenario ? $.model : $.evolve({ scenario: id, selected: null, list: firstWindow, jumpFailed: false }),
    Scroll: ($, { y }) => $.model.scenario === 0 ? $.evolve({ list: moved($.model.list, y) }) : $.model,
    Jump: ($, { slot }) => $.run(Command.map(ScrollTo.make({ ref: listRef, x: 0,
      y: Virtualizer.plan($.model.list, listProps).offsetOf(landmarks[slot]!) }), ok => M.Revealed({ ok }))),
    Revealed: ($, { ok }) => $.evolve({ jumpFailed: !ok }), Total: ($, { mode }) => $.evolve({ mode }), Select: ($, { id }) => $.evolve({ selected: id })
  },
  view: (h, model) => {
    const primary = h.label.prop("textStyle", { font: "headline" })
    const caption = h.label.prop("textStyle", { font: "caption", color: "secondary" })
    const eyebrow = h.label.prop("textStyle", { font: "eyebrow", color: "accent" })
    const button = h.button.prop("controlStyle", "glass")
    const help = ["100,000 rows of three heights. Scroll continuously or jump directly to a landmark.",
      "10,000 invoices. Scroll beneath the fixed column headings, or select an invoice with the arrow keys.",
      "Page five of a search. Change how much of the result position is disclosed."]
    const visible = model.list.announced
    const big = () => {
      const plan = Virtualizer.plan(model.list, listProps)
      return h.scroll.ref(listRef).prop("size", { height: viewport }).prop("accessibilityLabel", "100,000 rows").on("scroll", ({ y }) => M.Scroll({ y })).children(
        h.stack.prop("spacing", 0).prop("padding", 0).prop("alignment", "fill").children(
          h.stack.key("before").prop("size", { height: plan.before }).children(),
          ...plan.items.map(i => h.stack.key(`r${i}`).prop("size", { height: listProps.sizes[i]! }).prop("spacing", 2).children(
            primary.prop("value", `Row ${i}`), i % 3 === 0 ? null : caption.prop("value", textOf(i)))),
          h.stack.key("after").prop("size", { height: plan.after }).children()))
    }
    return h.stack.prop("padding", 22).prop("spacing", 12).prop("alignment", "fill").children(
      h.row.prop("spacing", 8).children(
        h.image.prop("source", { symbol: "list.bullet.rectangle", description: "Collections" }).prop("size", { width: 21, height: 21 }),
        eyebrow.prop("value", "DATA WORKSPACE")),
      h.row.prop("spacing", 16).children(
        h.label.prop("value", "Virtual collections").prop("textStyle", { font: "display" }),
        h.glass.children(h.row.prop("padding", 3).prop("spacing", 3).prop("accessibilityLabel", "Collection views").prop("accessibilityGroup", true).children(
          ...scenarios.map((name, id) => button.key(name).prop("controlStyle", id === model.scenario ? "glassProminent" : "glass")
            .prop("accessibilityHelp", id === model.scenario ? "Current collection view" : `Show ${name.toLowerCase()}`).prop("title", name).on("press", M.Scenario({ id })))))),
      h.stack.prop("spacing", 8).prop("alignment", "fill").children(
        primary.prop("value", scenarios[model.scenario]!), caption.prop("value", help[model.scenario]!),
        model.scenario === 0 ? h.row.prop("spacing", 6).children(...["First row", "Jump to 50,000", "Jump to end"].map((title, slot) =>
          button.prop("title", title).on("press", M.Jump({ slot })))) :
          model.scenario === 2 ? h.row.prop("spacing", 6).children(...totals.map((title, mode) =>
            button.prop("controlStyle", mode === model.mode ? "glassProminent" : "glass").prop("title", title)
              .prop("accessibilityHelp", mode === model.mode ? "Current total setting" : "Change result announcements").on("press", M.Total({ mode })))) : null,
        model.scenario === 0 ? big() : model.scenario === 1 ? h.table.key("invoices").prop("columns", columns).prop("rows", invoiceRows()).prop("size", { height: viewport })
          .prop("selection", model.selected).on("select", id => M.Select({ id })) : h.list.key("results").prop("rows", resultPages[model.mode]!).prop("size", { height: viewport })
          .prop("accessibilityLabel", ["Results 201 to 250 of 10,000", "Results 201 to 250, total unknown", "Results"][model.mode]!).prop("selection", model.selected).on("select", id => M.Select({ id })),
        caption.prop("value", model.scenario === 0 ? model.jumpFailed ? "Could not reveal the row." : `Visible rows ${visible?.first ?? 0}–${visible?.last ?? 0}  ·  ${Math.round(model.list.offset / (totalHeight - viewport) * 100)}%` :
          model.selected === null ? (model.scenario === 1 ? "10,000 invoices" : "50 results on this page") : `Selected ${model.scenario === 1 ? "invoice" : "result"} ${model.selected}`)))
  }
})
start(Gallery, {})
