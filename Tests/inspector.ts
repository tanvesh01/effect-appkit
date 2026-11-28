import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-appkit"
import * as Redacted from "effect/Redacted"
import * as Schema from "effect/Schema"
const ChildMessage = UiSchema.TaggedEnum({ Tap: {}, SetUnits: { units: Schema.Number }, EditCode: { value: Schema.Redacted(Schema.String) } })
const Meter = component({
  name: "Meter", message: ChildMessage,
  model: Schema.Struct({ units: Schema.Number, token: Schema.Redacted(Schema.String) })
}).make({
  init: () => ({ units: 0, token: Redacted.make("") }),
  update: {
    Tap: ({ model }) => ({ ...model, units: model.units + 1 }),
    EditCode: ({ model }, { value }) => ({ ...model, token: value }),
    SetUnits: ({ model }, { units }) => ({ ...model, units })
  },
  view: (h, model) => h.row.children(
    h.button.prop("title", `Units: ${model.units}`).on("press", ChildMessage.Tap()),
    h.secureField.prop("accessibilityIdentifier", "meter-code").prop("value", Redacted.value(model.token))
      .on("edit", ({ value }) => ChildMessage.EditCode({ value: Redacted.make(value) }))
  )
})
const RootMessage = UiSchema.TaggedEnum({ Remove: {} })
const InspectorDemo = component({ name: "InspectorDemo", model: Schema.Boolean, message: RootMessage }).make({
  init: () => true,
  update: { Remove: () => false },
  view: (h, visible) => h.desktop.prop("title", "Live meter").children(
    h.grid.prop("columns", 2).children(h.label.prop("value", "Meter panel"), visible && Meter(h, { key: "left", props: {} }))
  )
})
start(InspectorDemo, {})
