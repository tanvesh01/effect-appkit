import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, start } from "effect-appkit"

const M = UiSchema.TaggedEnum({ Press: { id: Schema.String } })
const Buttons = component({
  name: "KeyedButtons", props: Schema.Struct({ rotated: Schema.Boolean }),
  model: Schema.Struct({ presses: Schema.String }), message: M
}).make({
  init: () => ({ presses: "" }),
  update: { Press: ($, { id }) => $.evolve({ presses: previous => previous + id }) },
  view: (h, model) => h.stack.children(
    h.row.attr("data-testid", "buttons").children((h.props.rotated ? ["B", "C", "A"] : ["A", "B", "C"]).map(id =>
      h.button.key(id).prop("title", id).prop("focused", id === "A").on("press", M.Press({ id })))),
    h.label.attr("data-testid", "presses").prop("value", model.presses)
  )
})
start(Buttons, { rotated: false })
