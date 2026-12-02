import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Message = UiSchema.TaggedEnum({ Open: {}, Pin: { action: Schema.String } })
const Stops = component({ name: "Stops", model: Schema.String, message: Message }).make({
  init: () => "Choose a stop",
  update: { Open: () => "Opened Kyoto", Pin: (_, { action }) => action },
  view: (h, status) => h.zStack.prop("ignoresSafeArea", status === "Pin Kyoto" ? "leading" : undefined)
    .prop("style", { maxWidth: "fill", maxHeight: "fill", fill: { light: "#ECF3F0", dark: "#23332F" } }).children(
      h.stack.prop("style", { padding: 16, spacing: 10, maxWidth: "fill", frameAlignment: "leading" }).children(
        h.label.prop("value", "Rail itinerary").prop("style", { textStyle: "title" }),
        h.scroll.prop("axis", "horizontal").prop("followBottom", true).children(
          h.button.prop("title", "Kyoto").prop("accessibilityLabel", status === "Choose a stop" ? "Open Kyoto stop" : undefined)
            .prop("accessibilityAction", status === "Choose a stop" ? "Pin Kyoto" : undefined)
            .on("press", Message.Open()).on("accessibilityAction", action => Message.Pin({ action })),
          ...["Nagoya", "Shizuoka", "Yokohama", "Tokyo"].map(stop => h.label.prop("value", stop)
            .prop("style", { width: 94, height: 32, cornerRadius: 6, fill: { light: "#D8E5E0", dark: "#354C43" } }))
        ),
        h.label.prop("value", status)
      )
    )
})

start(Stops, {})
