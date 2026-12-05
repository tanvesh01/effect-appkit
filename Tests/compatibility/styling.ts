import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({ Reverse: {}, ClearFamily: {}, Expand: { open: Schema.Boolean } })
const screen = component({ name: "Styling", message: Message, model: Schema.Struct({
  reversed: Schema.Boolean, named: Schema.Boolean, open: Schema.Boolean, events: Schema.String
}) }).make({
  init: () => ({ reversed: false, named: true, open: false, events: "" }),
  update: {
    Reverse: $ => $.evolve({ reversed: !$.model.reversed }),
    ClearFamily: $ => $.evolve({ named: false }),
    Expand: ($, { open }) => $.evolve({ open, events: [$.model.events, String(open)].filter(Boolean).join(", ") })
  },
  view: (h, model) => h.stack.prop("style", { padding: 12 }).children(
    h.row.children(
      h.row.prop("style", { width: 160, height: 80, linearGradient: {
        startPoint: model.reversed ? "bottom" : "top", endPoint: model.reversed ? "top" : "bottom",
        stops: [{ color: { light: "#FF0000", dark: "#FF0000" }, location: 0 },
          { color: { light: "#0000FF", dark: "#0000FF" }, location: 1 }]
      } }).children(),
      h.row.prop("style", { width: 48, height: 80, fill: { light: "#008844", dark: "#008844" } }).children()
    ),
    h.button.prop("title", "Reverse gradient").on("press", Message.Reverse()),
    h.row.children(
      h.label.prop("value", "Build 042").prop("fontSize", 18).prop("fontFamily", model.named ? "Georgia" : undefined),
      h.label.prop("value", "Build 042").prop("fontSize", 18)
    ),
    h.button.prop("title", "Clear family").on("press", Message.ClearFamily()),
    h.disclosureGroup.prop("label", "firstChild").prop("isExpanded", model.open)
      .on("change", open => Message.Expand({ open })).children(
        h.row.children(h.label.prop("value", "Thinking"), h.label.prop("value", "3 steps").prop("style", { foreground: "secondary" })),
        h.label.prop("value", "Read package manifest")
      ),
    h.label.prop("value", `Events: ${model.events || "none"}`)
  )
})

start(screen, {})
