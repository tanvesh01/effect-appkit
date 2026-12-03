import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-swiftui"

const Message = UiSchema.TaggedEnum({ Advance: {} })
const reply = "## Release notes\n\nA **native** reply with _emphasis_ and `inline code`.\n\n- No WebView\n- No registration\n\n```ts\nconst answer = 42"
const sources = [reply + "\n```", "```", reply, undefined] as const
const App = component({ name: "Markdown", model: Schema.Struct({ step: Schema.Number }), message: Message }).make({
  init: () => ({ step: 0 }),
  update: { Advance: ({ model }) => ({ step: (model.step + 1) % sources.length }) },
  view: (h, model) => h.stack.prop("style", { padding: 20, spacing: 12 }).children(
    h.markdown.prop("source", sources[model.step]).prop("style", model.step === 0 ? {
      textStyle: "body", foreground: { light: "#184951", dark: "#C1ECE8" }, padding: 16,
      fill: { light: "#EBF5F3", dark: "#193531" }, cornerRadius: 12
    } : undefined),
    h.label.prop("value", "Literal label: **native**"),
    h.button.prop("title", ["Start stream", "Append text", "Clear", "Restore"][model.step]!).on("press", Message.Advance())
  )
})

start(App, {})
