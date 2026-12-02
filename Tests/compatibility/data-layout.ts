import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start, type TableColumn, type TableRow } from "effect-swiftui"
import * as Schema from "effect/Schema"

type Key = "site" | "region" | "elevation"
const columns: readonly TableColumn<Key>[] = [
  { id: "site", title: "Station" }, { id: "region", title: "Region" }, { id: "elevation", title: "Elevation" }
]
const records: readonly TableRow<Key>[] = [
  { id: "ST-104", cells: { site: "Alder Creek", region: "North", elevation: "840 m" } },
  { id: "ST-208", cells: { site: "Beacon Ridge", region: "East", elevation: "2,170 m" } },
  { id: "ST-316", cells: { site: "Cedar Lake", region: "North", elevation: "310 m" } },
  { id: "ST-421", cells: { site: "Willow Pass", region: "West", elevation: "1,040 m" } }
]
const sort = { column: Schema.String, ascending: Schema.Boolean }
const selection = { id: Schema.NullOr(Schema.String) }
const StationsMessage = UiSchema.TaggedEnum({ ChangedQuery: { query: Schema.String }, SelectedStation: selection, RequestedSort: sort })

export const Stations = component({
  name: "Stations", model: Schema.Struct({ query: Schema.String, ...selection, ...sort }), message: StationsMessage
}).make({
  init: () => ({ query: "", id: null, column: "site", ascending: true }),
  update: {
    ChangedQuery: ($, { query }) => $.evolve({ query }),
    SelectedStation: ($, { id }) => $.evolve({ id }),
    RequestedSort: ($, { column, ascending }) => $.evolve({ column, ascending })
  },
  view: (h, model) => {
    const key = columns.find(c => c.id === model.column)?.id ?? "site"
    const rows = records.filter(({ cells }) => Object.values(cells).some(s => s.toLowerCase().includes(model.query.toLowerCase())))
    rows.sort((a, b) => (model.ascending ? 1 : -1) * (key === "elevation"
      ? parseInt(a.cells[key].replaceAll(",", "")) - parseInt(b.cells[key].replaceAll(",", ""))
      : a.cells[key].localeCompare(b.cells[key])))
    return h.stack.prop("style", { spacing: 10, padding: 16, minWidth: 460 }).children(
      h.label.prop("value", "Field stations").prop("style", { textStyle: "title" }),
      h.grid.prop("style", { spacing: 6 }).children(
        h.gridRow.children(h.label.prop("value", "Visible stations"), h.label.prop("value", `${rows.length} of ${records.length}`)),
        h.gridRow.children(h.label.prop("value", "Selected station ID"), h.label.prop("value", model.id ?? "None"))
      ),
      h.textField.prop("placeholder", "Search stations or regions").prop("value", model.query)
        .on("change", query => StationsMessage.ChangedQuery({ query })),
      h.table.prop("columns", columns).prop("rows", rows).prop("selection", model.id ?? undefined)
        .prop("sort", { column: key, ascending: model.ascending }).prop("style", { minHeight: 134 })
        .on("select", id => StationsMessage.SelectedStation({ id })).on("sort", value => StationsMessage.RequestedSort(value))
    )
  }
})

start(Stations, {})
