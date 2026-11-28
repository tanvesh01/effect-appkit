import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-appkit"
import * as Redacted from "effect/Redacted"
import * as Schema from "effect/Schema"

const ChildMessage = UiSchema.TaggedEnum({ Tap: {}, SetUnits: { units: Schema.Number } })
const Meter = component({
  name: "Meter", message: ChildMessage,
  model: Schema.Struct({ units: Schema.Number, token: Schema.Redacted(Schema.String) })
}).make({
  init: () => ({ units: 0, token: Redacted.make("private-meter-token") }),
  update: {
    Tap: ({ model }) => ({ ...model, units: model.units + 1 }),
    SetUnits: ({ model }, { units }) => ({ ...model, units })
  },
  view: (h, model) => h.button.prop("title", `Units: ${model.units}`).on("press", ChildMessage.Tap())
})
const RootMessage = UiSchema.TaggedEnum({ Remove: {} })
const InspectorDemo = component({ name: "InspectorDemo", model: Schema.Boolean, message: RootMessage }).make({
  init: () => true,
  update: { Remove: () => false },
  view: (h, visible) => h.stack.children(h.label.prop("value", "Meter panel"), visible && Meter(h, { key: "left", props: {} }))
})
start(InspectorDemo, {})
