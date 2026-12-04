import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-swiftui"
import { HSplitView, WindowSubtitle } from "effect-swiftui/window"

const Message = UiSchema.TaggedEnum({ Open: { path: Schema.String }, Select: { id: Schema.NullOr(Schema.String) } })
const threads = ["Field notes", "Review the December field report", "Site visit"]
const Desk = component({ name: "Workspace", message: Message,
  model: Schema.Struct({ path: Schema.String, selected: Schema.NullOr(Schema.String) })
}).make({
  init: () => ({ path: "/projects/alder", selected: threads[0]! }),
  update: {
    Open: ({ model }, { path }) => ({ ...model, path }),
    Select: ({ model }, { id }) => ({ ...model, selected: id })
  },
  view: (h, model) => WindowSubtitle<typeof Message.Type>(model.path || undefined).children(HSplitView<typeof Message.Type>().children(
    h.list.prop("rowIDs", threads).prop("selection", model.selected ?? undefined).on("select", id => Message.Select({ id }))
      .prop("style", { minWidth: 150, idealWidth: 200, maxWidth: "fill" })
      .children(threads.map(id => h.label.key(id).prop("value", id).prop("lineLimit", 1))),
    h.stack.prop("style", { minWidth: 240, maxWidth: "fill", maxHeight: "fill", frameAlignment: "topLeading", padding: 16 }).children(
      h.label.prop("value", model.selected ?? "No thread").prop("style", { textStyle: "headline" }),
      h.button.prop("title", "Switch workspace").on("press", Message.Open({ path: "/projects/birch" })),
      h.button.prop("title", "Clear subtitle").on("press", Message.Open({ path: "" }))
    )
  ))
})
start(Desk, {})
