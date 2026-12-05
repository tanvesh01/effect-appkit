import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-swiftui"
import { WindowTitleBar } from "effect-swiftui/window"

const Message = UiSchema.TaggedEnum({ Switch: {}, ToggleBar: {} })
const App = component({ name: "Workspace", model: Schema.Struct({ second: Schema.Boolean, bar: Schema.Boolean }), message: Message }).make({
  init: () => ({ second: false, bar: true }),
  update: {
    Switch: ({ model }) => ({ ...model, second: !model.second }),
    ToggleBar: ({ model }) => ({ ...model, bar: !model.bar })
  },
  view: (h, model) => h.stack.prop("style", { spacing: 0 }).children(
    ...(model.bar ? [WindowTitleBar<typeof Message.Type>({ toolbarStyle: "unified" }).children(h.row.prop("style", { spacing: 8, padding: { trailing: 8 } }).children(
      h.symbolImage.prop("systemName", "folder"),
      h.label.prop("value", model.second ? "Library" : "Workspace").prop("bold", true),
      h.label.prop("value", model.second ? "~/library" : "~/workspace").prop("style", { foreground: "secondary" }),
      h.spacer, h.button.prop("title", "Switch project").on("press", Message.Switch())
    ))] : []),
    h.stack.prop("style", { padding: 0, spacing: 0 }).children(
      h.row.prop("style", { fill: { light: "#DAE9FA", dark: "#23344C" } }).children(
        h.label.prop("value", model.second ? "Library files" : "Workspace files"),
        h.spacer,
        h.button.prop("title", model.bar ? "Hide header" : "Show header").on("press", Message.ToggleBar())
      ),
      h.spacer
    )
  )
})
start(App, {})
