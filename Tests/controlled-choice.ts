import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-appkit"

const options = [{ value: "a", title: "A" }, { value: "b", title: "B" }]
const M = UiSchema.TaggedEnum({ Checked: { checked: Schema.Boolean }, Picked: { value: Schema.String }, Reset: {} })
const Form = component({
  name: "ControlledChoice", model: Schema.Struct({ text: Schema.String, checked: Schema.Boolean, choice: Schema.String }), message: M
}).make({
  init: () => ({ text: "fixed", checked: false, choice: "b" }),
  update: {
    Checked: $ => $.model,
    Picked: ($, { value }) => $.evolve({ choice: value }),
    Reset: $ => $.evolve({ text: "reset", checked: true, choice: "b" })
  },
  view: (h, model) => h.stack.children(
    h.textField.prop("controlStyle", "glass").prop("accessibilityLabel", "Ignored").prop("value", model.text).on("edit", () => undefined),
    h.textArea.prop("accessibilityLabel", "Unhandled").prop("value", model.text),
    h.checkbox.prop("controlStyle", "glass").prop("title", "Agree").prop("checked", model.checked).on("change", checked => M.Checked({ checked })),
    h.picker.prop("controlStyle", "glass").prop("accessibilityLabel", "Pick").prop("value", model.choice).prop("options", options),
    h.picker.prop("controlStyle", "glass").prop("accessibilityLabel", "Accepted").prop("options", options).prop("value", model.choice)
      .on("change", value => M.Picked({ value })),
    h.button.prop("controlStyle", "glassProminent").prop("title", "Reset").on("press", M.Reset())
  )
})
start(Form, {})
