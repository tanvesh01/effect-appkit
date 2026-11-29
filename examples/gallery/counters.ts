import "effect-appkit/runtime"
import { UiSchema } from "@effect/ui"
import { Array, Schema } from "effect"
import { component, start } from "effect-appkit"

const CounterMessage = UiSchema.TaggedEnum({ ClickedDecrement: {}, ClickedIncrement: {} })
const Counter = component({
  name: "Counter",
  props: Schema.Struct({ id: Schema.Number }),
  model: Schema.Struct({ count: Schema.Number }),
  message: CounterMessage
}).make({
  init: () => ({ count: 0 }),
  update: {
    ClickedDecrement: $ => $.evolve({ count: count => count - 1 }),
    ClickedIncrement: $ => $.evolve({ count: count => count + 1 })
  },
  view: (h, { count }) => h.row.prop("spacing", 7).children(
    h.label.prop("value", String(count)).prop("size", { minWidth: 38 }).prop("textStyle", { font: "title" })
      .prop("accessibilityIdentifier", `count-${h.props.id}`),
    h.button.prop("title", "-").prop("accessibilityLabel", "Decrement").prop("controlStyle", "glass")
      .prop("size", { width: 38, height: 28 }).prop("accessibilityIdentifier", `decrement-${h.props.id}`)
      .on("press", CounterMessage.ClickedDecrement()),
    h.button.prop("title", "+").prop("accessibilityLabel", "Increment").prop("controlStyle", "glass")
      .prop("size", { width: 38, height: 28 }).prop("accessibilityIdentifier", `increment-${h.props.id}`)
      .on("press", CounterMessage.ClickedIncrement()))
})

const CountersMessage = UiSchema.TaggedEnum({ ClickedAddCounter: {}, ClickedRemoveCounter: { id: Schema.Number } })
export const Counters = component({
  name: "Counters",
  model: Schema.Struct({ counterIds: Schema.Array(Schema.Number), nextCounterId: Schema.Number }),
  message: CountersMessage
}).make({
  init: () => ({ counterIds: [1, 2, 3], nextCounterId: 4 }),
  update: {
    ClickedAddCounter: $ => $.evolve({ counterIds: Array.append($.model.nextCounterId), nextCounterId: id => id + 1 }),
    ClickedRemoveCounter: ($, { id }) => $.evolve({ counterIds: Array.filter(counterId => counterId !== id) })
  },
  view: (h, { counterIds }) => h.desktop.prop("title", `Counters (${counterIds.length})`).children(
    h.stack.prop("padding", 24).prop("spacing", 18).prop("alignment", "fill").children(
      h.row.prop("spacing", 18).prop("size", { height: 48 }).children(
        h.stack.prop("spacing", 4).children(
          h.label.prop("value", "TALLY BOARD").prop("textStyle", { font: "eyebrow", color: "accent" }),
          h.label.prop("value", "Counters").prop("textStyle", { font: "title" })),
        h.button.prop("title", "+ Add Counter").prop("controlStyle", "glassProminent")
          .prop("size", { width: 120, height: 32 }).on("press", CountersMessage.ClickedAddCounter())),
      h.label.prop("value", "Each counter keeps a separate total.").prop("textStyle", { color: "secondary" }),
      h.scroll.prop("size", { minHeight: 96 }).children(counterIds.length === 0
        ? h.label.prop("value", "Add a counter to start tallying.").prop("textStyle", { font: "headline" })
        : counterIds.map(id =>
          h.row.key(String(id)).prop("padding", 8).prop("spacing", 16)
            .prop("accessibilityGroup", true).prop("accessibilityLabel", `Counter ${id}`).children(
              h.label.prop("value", `Counter ${id}`).prop("textStyle", { font: "headline" }),
              Counter(h, { key: String(id), props: { id } }),
              h.button.prop("title", "Remove").prop("controlStyle", "glass").prop("size", { width: 78, height: 28 })
                .prop("accessibilityIdentifier", `remove-${id}`).on("press", CountersMessage.ClickedRemoveCounter({ id })))))))
})

start(Counters, {})
