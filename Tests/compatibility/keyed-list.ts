import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({ Pick: { id: Schema.NullOr(Schema.String) }, Reverse: {}, Filter: {} })
const List = component({ name: "FieldNotes", message: Message, model: Schema.Struct({
  id: Schema.NullOr(Schema.String), reversed: Schema.Boolean, filtered: Schema.Boolean, requests: Schema.Number
}) }).make({
  init: () => ({ id: null, reversed: false, filtered: false, requests: 0 }),
  update: {
    Pick: ({ model }, { id }) => ({ ...model, id: id === "Birch" ? model.id : id, requests: model.requests + 1 }),
    Reverse: ({ model }) => ({ ...model, reversed: !model.reversed }),
    Filter: ({ model }) => ({ ...model, filtered: !model.filtered })
  },
  view: (h, model) => {
    const ids = ["Cedar", "Alder", "Birch"].filter(id => !model.filtered || id !== "Cedar")
    if (model.reversed) ids.reverse()
    return h.stack.prop("style", { padding: 12 }).children(
      h.grid.prop("alignment", "leading").prop("horizontalSpacing", 20).prop("verticalSpacing", 5).children(
        h.gridRow.children(h.label.prop("value", "Field notes").prop("style", { textStyle: "title", gridCellColumns: 2 })),
        h.gridRow.prop("alignment", "firstTextBaseline").children(h.label.prop("value", "Selected"), h.label.prop("value", model.id ?? "None")),
        h.gridRow.children(h.label.prop("value", "Requests"), h.label.prop("value", String(model.requests)))),
      h.list.prop("rowIDs", ids).prop("selection", model.id ?? undefined).on("select", id => Message.Pick({ id }))
        .children(ids.map(id => h.label.key(id).prop("value", id))),
      h.row.children(h.button.prop("title", "Reverse").on("press", Message.Reverse()), h.spacer.prop("minLength", 18),
        h.button.prop("title", model.filtered ? "Show Cedar" : "Hide Cedar").on("press", Message.Filter())))
  }
})

start(List, {})
