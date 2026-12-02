import { component, start } from "effect-swiftui"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({
  Search: { query: Schema.String }, Select: { id: Schema.NullOr(Schema.String) },
  Edit: {}, Draft: { name: Schema.String }, Save: {}, Close: {}
})
const RecordEditor = component({
  name: "RecordEditor", message: Message,
  model: Schema.Struct({ records: Schema.Array(Schema.Struct({ id: Schema.String, name: Schema.String, region: Schema.String })),
    query: Schema.String, selected: Schema.NullOr(Schema.String), draft: Schema.String, editing: Schema.Boolean })
}).make({
  init: () => ({ records: [
    { id: "1", name: "Alder", region: "West" }, { id: "2", name: "Birch", region: "East" }, { id: "3", name: "Cedar", region: "East" }
  ], query: "", selected: null, draft: "", editing: false }),
  update: {
    Search: ({ model }, { query }) => ({ ...model, query }),
    Select: ({ model }, { id }) => ({ ...model, selected: id }),
    Edit: ({ model }) => {
      const record = model.records.find(r => r.id === model.selected)
      return record ? { ...model, draft: record.name, editing: true } : model
    },
    Draft: ({ model }, { name }) => ({ ...model, draft: name }),
    Save: ({ model }) => !model.draft.trim() ? model : { ...model, editing: false,
      records: model.records.map(r => r.id === model.selected ? { ...r, name: model.draft.trim() } : r) },
    Close: ({ model }) => ({ ...model, editing: false })
  },
  view: (h, m) => {
    const rows = m.records.filter(r => `${r.name} ${r.region}`.toLowerCase().includes(m.query.toLowerCase()))
    return h.zStack.children(
      h.stack.prop("style", { padding: 16, spacing: 8 }).children(
        h.label.prop("value", "Field sites").prop("style", { textStyle: "title2" }),
        h.textField.prop("placeholder", "Search sites").prop("value", m.query).on("change", query => Message.Search({ query })),
        h.table.prop("columns", [{ id: "name", title: "Site" }, { id: "region", title: "Region" }])
          .prop("rows", rows.map(({ id, name, region }) => ({ id, cells: { name, region } })))
          .prop("selection", m.selected ?? undefined).on("select", id => Message.Select({ id })),
        h.button.prop("title", "Edit site").prop("disabled", !rows.some(r => r.id === m.selected)).on("press", Message.Edit())
      ),
      h.sheet.prop("isPresented", m.editing).on("dismissed", Message.Close()).children(
        h.stack.prop("style", { padding: 16, spacing: 8, minWidth: 260 }).children(
          h.label.prop("value", "Edit site").prop("style", { textStyle: "headline" }),
          h.textField.prop("placeholder", "Site name").prop("value", m.draft).on("change", name => Message.Draft({ name })),
          h.label.prop("value", m.draft.trim() ? "" : "Enter a site name."),
          h.row.children(h.button.prop("title", "Cancel").on("press", Message.Close()),
            h.button.prop("title", "Save").prop("fontWeight", "semibold").prop("disabled", !m.draft.trim()).on("press", Message.Save()))
        )
      )
    )
  }
})

start(RecordEditor, {})
