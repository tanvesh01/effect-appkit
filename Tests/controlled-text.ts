import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-appkit"
import * as Schema from "effect/Schema"

// Native equivalents of the TodoApp draft and Fields in Effect UI's controlled-properties suite.
const Edited = UiSchema.TaggedEnum({
  Draft: { value: Schema.String }, Upper: { value: Schema.String }, Card: { value: Schema.String },
  Push: {}, Accept: {}, ResetUpper: {}
})
const Fields = component({
  name: "ControlledText",
  model: Schema.Struct({ draft: Schema.String, upper: Schema.String, card: Schema.String, pushed: Schema.String }),
  message: Edited
}).make({
  init: () => ({ draft: "", upper: "ABCDEF", card: "1234", pushed: "hello world" }),
  update: {
    Draft: ({ model }, { value }) => value.length > 20 ? model : { ...model, draft: value },
    Upper: ({ model }, { value }) => ({ ...model, upper: value.toUpperCase() }),
    Card: ({ model }, { value }) => ({ ...model, card: value.replace(/\D/g, "").replace(/(\d{4})(?=\d)/g, "$1 ") }),
    Push: ({ model }) => ({ ...model, pushed: model.pushed === "hello world" ? "hello" : "hello world" }),
    Accept: ({ model }) => ({ ...model, pushed: "hello Xworld" }),
    ResetUpper: ({ model }) => ({ ...model, upper: "ABCDEF" })
  },
  view: (h, m) => h.stack.children(
    h.textField.prop("accessibilityIdentifier", "draft").prop("value", m.draft).on("edit", ({ value }) => Edited.Draft({ value })),
    h.label.prop("accessibilityIdentifier", "modelDraft").prop("value", m.draft),
    h.textField.prop("accessibilityIdentifier", "fixed").prop("value", "123456").on("edit", () => undefined),
    h.textArea.prop("accessibilityIdentifier", "upper").prop("value", m.upper).on("edit", ({ value }) => Edited.Upper({ value })),
    h.label.prop("accessibilityIdentifier", "modelUpper").prop("value", m.upper),
    h.textField.prop("accessibilityIdentifier", "card").prop("value", m.card).on("edit", ({ value }) => Edited.Card({ value })),
    h.textField.prop("accessibilityIdentifier", "pushed").prop("value", m.pushed),
    // Unlike an inactive NSTextField, a text area owns an observable selection even when blurred.
    h.textArea.prop("accessibilityIdentifier", "other").prop("value", m.pushed),
    h.textField.prop("accessibilityIdentifier", "email").prop("value", m.pushed),
    h.row.children(
      h.button.prop("title", "Push").on("press", Edited.Push()),
      h.button.prop("title", "Accept").on("press", Edited.Accept()),
      h.button.prop("title", "Reset").on("press", Edited.ResetUpper())
    )
  )
})

start(Fields, {})
