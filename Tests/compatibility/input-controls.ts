import "effect-swiftui/runtime"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

// Both native hosts use the same controls. The toggle clears the style and range overrides.
const Panel = component({ name: "InputControls", model: Schema.Struct({ stock: Schema.Boolean, value: Schema.Number }),
  message: Schema.Union([Schema.Boolean, Schema.Number]) }).make({
  init: () => ({ stock: true, value: -2.5 }),
  update: ({ model }, edit) => typeof edit === "boolean" ? { stock: edit, value: edit ? -2.5 : 0.5 } : { ...model, value: edit },
  view: (h, { stock, value }) => h.stack.prop("style", { padding: 20, spacing: 12 }).children(
    h.checkbox.prop("title", "Use stock overrides").prop("checked", stock)
      .prop("toggleStyle", stock ? "switch" : undefined).on("change", checked => checked),
    h.label.prop("value", `Level: ${value}`),
    h.slider.prop("accessibilityLabel", "Level").prop("value", value)
      .prop("bounds", stock ? { lower: -4, upper: 2 } : undefined).prop("step", stock ? 0.5 : undefined)
      .on("change", level => level),
    h.progress.prop("title", "Progress").prop("value", 0.6).prop("progressViewStyle", stock ? "linear" : undefined),
    h.gauge.prop("title", "Capacity").prop("value", 0.6).prop("gaugeStyle", stock ? "accessoryCircularCapacity" : undefined),
    h.textField.prop("placeholder", "Trip name").prop("textFieldStyle", stock ? "roundedBorder" : undefined),
    h.secureField.prop("placeholder", "Access code").prop("textFieldStyle", stock ? "roundedBorder" : undefined)
      .prop("submitLabel", "done").prop("disabled", stock)
  )
})

start(Panel, {})
