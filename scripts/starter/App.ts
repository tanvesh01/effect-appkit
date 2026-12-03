import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-swiftui"

const Message = UiSchema.TaggedEnum({ Count: {} })
const App = component({
  name: "App",
  model: Schema.Struct({ count: Schema.Number }),
  message: Message
}).make({
  init: () => ({ count: 0 }),
  update: { Count: ({ model }) => ({ count: model.count + 1 }) },
  view: (h, model) => h.button
    .prop("title", `Count: ${model.count}`)
    .on("press", Message.Count())
})

start(App, {})
