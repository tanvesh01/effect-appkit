import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-swiftui"

const Message = UiSchema.TaggedEnum({ Count: {} })
const Row = component({
  name: "Row", props: Schema.Struct({ name: Schema.String }),
  model: Schema.Struct({ count: Schema.Number }), message: Message
}).make({
  init: () => ({ count: 0 }),
  update: ({ model }) => ({ count: model.count + 1 }),
  view: (h, model) => h.row.children(
    h.label.prop("value", h.props.name),
    h.button.prop("title", `Count: ${model.count}`).on("press", Message.Count())
  )
})

const Rows = component({ name: "Rows", model: Schema.Struct({}), message: Schema.Never }).make({
  init: () => ({}), update: ({ model }) => model,
  view: h => h.stack.children(
    Row(h, { key: "north", props: { name: "North" } }),
    Row(h, { key: "south", props: { name: "South" } })
  )
})

start(Rows, {})
