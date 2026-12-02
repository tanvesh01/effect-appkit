import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"
import * as UiSchema from "@effect/ui/UiSchema"

const Column = component({ name: "ReadingColumn", model: Schema.Struct({}), message: UiSchema.TaggedEnum({}) }).make({
  init: () => ({}), update: {},
  view: h => h.stack.prop("style", { maxWidth: "fill", alignment: "center" }).children(
    h.stack.prop("style", { maxWidth: 360, padding: 16, spacing: 8, fill: { light: "#CFE8E1", dark: "#CFE8E1" } }).children(
      h.label.prop("value", "Conversation").prop("style", { textStyle: "headline" }),
      h.divider,
      h.row.children(h.label.prop("value", "Reading column"), h.spacer, h.label.prop("value", "01"))
    )
  )
})

start(Column, {})
