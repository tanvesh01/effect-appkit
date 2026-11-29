import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeView, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

// The executable implements this leaf in SwiftUI. It is not a built-in tag.
const PresetPicker = defineNativeView<{ selected: number }, { step: number }>("PresetPicker")
const Message = UiSchema.TaggedEnum({ Choose: { step: Schema.Number }, Count: {}, Toggle: {} })

const Presets = component({
  name: "Presets",
  model: Schema.Struct({ count: Schema.Number, step: Schema.Number, visible: Schema.Boolean }),
  message: Message
}).make({
  init: () => ({ count: 0, step: 1, visible: true }),
  update: {
    Choose: ({ model }, { step }) => ({ ...model, step }),
    Count: ({ model }) => ({ ...model, count: model.count + model.step }),
    Toggle: ({ model }) => ({ ...model, visible: !model.visible })
  },
  view: (h, model) => h.stack.children(
    h.label.prop("value", `Step: ${model.step}`),
    model.visible && h.row.children(PresetPicker({ selected: model.step }, event => Message.Choose(event))),
    h.row.children(
      h.button.prop("title", `Count: ${model.count}`).on("press", Message.Count()),
      h.button.prop("title", model.visible ? "Hide presets" : "Show presets").on("press", Message.Toggle())
    )
  )
})

start(Presets, {})
