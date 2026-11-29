import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({
  Count: {},
  ChangeStep: { position: Schema.Number },
  ChangeDirection: { down: Schema.Boolean }
})

const incrementShortcut = { key: "i", modifiers: ["command"] } as const

export const Counter = component({
  name: "Counter",
  model: Schema.Struct({ count: Schema.Number, step: Schema.Number, down: Schema.Boolean }),
  message: Message
}).make({
  init: () => ({ count: 0, step: 1, down: false }),
  update: {
    Count: ({ model }) => ({ ...model, count: model.count + (model.down ? -model.step : model.step) }),
    ChangeStep: ({ model }, { position }) => ({ ...model, step: 1 + Math.round(position * 9) }),
    ChangeDirection: ({ model }, { down }) => ({ ...model, down })
  },
  view: (h, model) => h.stack.children(
    h.label.prop("value", "Native Effect counter"),
    h.row.children(
      h.button.prop("title", `Count: ${model.count}`)
        .prop("keyboardShortcut", incrementShortcut).prop("focused", true)
        .on("press", Message.Count()),
      h.checkbox.prop("title", "Count down").prop("checked", model.down)
        .on("change", down => Message.ChangeDirection({ down }))
    ),
    h.row.children(
      h.slider.prop("accessibilityLabel", "Step size").prop("value", (model.step - 1) / 9)
        .on("change", position => Message.ChangeStep({ position })),
      h.label.prop("value", `Step: ${model.step}`)
    ),
    h.label.prop("value", "Click the count to apply the step.")
  )
})

start(Counter, {})
