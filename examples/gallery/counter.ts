import "effect-appkit/runtime"
import { UiSchema } from "@effect/ui"
import { Schema } from "effect"
import { component, start } from "effect-appkit"

const CounterMessage = UiSchema.TaggedEnum({ ClickedDecrement: {}, ClickedIncrement: {}, ClickedReset: {} })

export const Counter = component({
  name: "Counter",
  model: Schema.Struct({ count: Schema.Number }),
  message: CounterMessage
}).make({
  init: () => ({ count: 0 }),
  update: {
    ClickedDecrement: $ => $.evolve({ count: count => count - 1 }),
    ClickedIncrement: $ => $.evolve({ count: count => count + 1 }),
    ClickedReset: $ => $.evolve({ count: 0 })
  },
  view: (h, { count }) => h.desktop.prop("title", `Counter: ${count}`).children(
    h.stack.prop("alignment", "center").prop("padding", 24).children(
      h.stack.prop("alignment", "center").prop("spacing", 22).children(
        h.row.prop("spacing", 7).children(
          h.image.prop("source", { symbol: "number", description: "Tally" }).prop("size", { width: 18, height: 18 }),
          h.label.prop("value", "Counter").prop("textStyle", { font: "title" })),
        h.stack.prop("spacing", 2).prop("alignment", "center").children(
          h.label.prop("value", "CURRENT COUNT").prop("textStyle", { font: "eyebrow", color: "secondary" }),
          h.label.prop("value", String(count)).prop("textStyle", { font: "display" }).prop("accessibilityIdentifier", "count")),
        h.row.prop("spacing", 10).children(
          h.button.prop("title", "-").prop("accessibilityLabel", "Decrement").prop("controlStyle", "glass")
            .prop("size", { width: 54, height: 32 }).on("press", CounterMessage.ClickedDecrement()),
          h.button.prop("title", "Reset").prop("controlStyle", "glass")
            .prop("size", { width: 74, height: 32 }).on("press", CounterMessage.ClickedReset()),
          h.button.prop("title", "+").prop("accessibilityLabel", "Increment").prop("controlStyle", "glassProminent")
            .prop("size", { width: 54, height: 32 }).on("press", CounterMessage.ClickedIncrement())))))
})

start(Counter, {})
