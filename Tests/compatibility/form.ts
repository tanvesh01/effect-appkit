import { component, start } from "effect-swiftui"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({
  Checked: { checked: Schema.Boolean }, Edited: { text: Schema.String }, Submitted: { text: Schema.String }
})
const Form = component({
  name: "Form",
  model: Schema.Struct({ checked: Schema.Boolean, draft: Schema.String, lastSubmission: Schema.String }),
  message: Message
}).make({
  init: () => ({ checked: false, draft: "", lastSubmission: "" }),
  update: {
    Checked: ({ model }) => model,
    Edited: ({ model }, { text }) => text.length <= 16 ? { ...model, draft: text } : model,
    Submitted: ({ model }, { text }) => ({ ...model, draft: "", lastSubmission: text })
  },
  view: (h, model) => h.scroll.children(
    h.checkbox.prop("title", "Agree").prop("checked", model.checked)
      .on("change", checked => Message.Checked({ checked })),
    h.textEditor.prop("value", model.draft)
      .prop("placeholder", "Write a message…")
      .prop("accessibilityLabel", "Message draft")
      .prop("style", { editorBackgroundHidden: true, textInset: 12, cornerRadius: 10,
        fill: { light: "#E2EEE9", dark: "#203833" } })
      .on("change", text => Message.Edited({ text }))
      .on("submit", text => Message.Submitted({ text })),
    h.label.prop("value", model.lastSubmission)
  )
})

start(Form, {})
