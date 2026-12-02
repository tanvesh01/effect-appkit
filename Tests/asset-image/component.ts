import { component } from "effect-swiftui"
import * as Schema from "effect/Schema"

export const AssetFixture = component({ name: "AssetFixture", model: Schema.Number, message: Schema.Literal("Next") }).make({
  init: () => 0,
  update: ({ model }) => (model + 1) % 4,
  view: (h, step) => {
    const image = h.assetImage.prop("resizable", {}).prop("style", step === 0
      ? { width: 120, height: 120, aspectRatio: "fit" }
      : { width: 120, height: 120, aspectRatio: "fill", clipped: {} })
    return h.stack.children(
      step === 3 ? image : image.prop("name", step === 2 ? "VerticalMarker" : "WideMarker"),
      h.button.prop("title", ["Crop", "Change source", "Clear source", "Restore"][step]).on("press", "Next"))
  }
})
