import { component, start } from "effect-swiftui"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"

// The checkbox projection of BrowserHost.test.ts's Form at Effect-TS/ui@82a1750.
// Do not return a fresh model: the host must restore the control even without a render.
const Message = UiSchema.TaggedEnum({ Checked: { checked: Schema.Boolean } })
const Form = component({
  name: "Form",
  model: Schema.Struct({ checked: Schema.Boolean }),
  message: Message
}).make({
  init: () => ({ checked: false }),
  update: ($) => $.model,
  view: (h, model) => h.checkbox.prop("title", "Agree").prop("checked", model.checked)
    .on("change", checked => Message.Checked({ checked }))
})

start(Form, {})
