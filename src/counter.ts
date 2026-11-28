import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-appkit"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({ Increment: {} })

export const Counter = component({
  name: "Counter",
  model: Schema.Struct({ count: Schema.Number }),
  message: Message
}).make({
  init: () => ({ count: 0 }),
  update: { Increment: ($) => $.evolve({ count: count => count + 1 }) },
  view: (h, model) => h.stack.children(
    h.label.prop("value", "Native Effect counter"),
    h.button.prop("title", `Count: ${model.count}`).on("press", Message.Increment())
  )
})

start(Counter, {})
