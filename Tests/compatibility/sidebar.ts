import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const rows = ["Alpha", "Beta"]
const Message = UiSchema.TaggedEnum({ Select: { id: Schema.NullOr(Schema.String) },
  Enter: { id: Schema.String }, Leave: { id: Schema.String }, Menu: { id: Schema.String, action: Schema.String },
  Pin: {}, Clear: {} })
const Sidebar = component({ name: "Sidebar", message: Message, model: Schema.Struct({
  selected: Schema.NullOr(Schema.String), hovered: Schema.String, enters: Schema.Number, leaves: Schema.Number,
  alpha: Schema.Number, beta: Schema.Number, presses: Schema.Number, cleared: Schema.Boolean
}) }).make({
  init: () => ({ selected: "Alpha", hovered: "", enters: 0, leaves: 0, alpha: 0, beta: 0, presses: 0, cleared: false }),
  update: {
    Select: ({ model }, { id }) => ({ ...model, selected: id }),
    Enter: ({ model }, { id }) => ({ ...model, hovered: id, enters: model.enters + Number(id === "Beta") }),
    Leave: ({ model }, { id }) => ({ ...model, hovered: model.hovered === id ? "" : model.hovered, leaves: model.leaves + Number(id === "Beta") }),
    Menu: ({ model }, { id, action }) => action !== "pin" ? model : { ...model,
      alpha: model.alpha + Number(id === "Alpha"), beta: model.beta + Number(id === "Beta") },
    Pin: ({ model }) => ({ ...model, presses: model.presses + 1 }),
    Clear: ({ model }) => ({ ...model, cleared: !model.cleared })
  },
  view: (h, m) => h.stack.prop("style", { padding: 16, spacing: 8 }).children(
    h.label.prop("value", "Threads").prop("bold", true),
    h.list.prop("rowIDs", rows).prop("selection", m.selected ?? undefined).on("select", id => Message.Select({ id }))
      .prop("style", { height: 112, width: 300 }).children(rows.map(id => h.row.key(id)
        .prop("contextMenu", m.cleared ? undefined : [{ id: "pin", title: "Pin" }])
        .on("contextAction", action => Message.Menu({ id, action }))
        .on("mouseenter", Message.Enter({ id })).on("mouseleave", Message.Leave({ id }))
        .prop("style", { height: 36 }).children(h.label.prop("value", id), h.spacer,
          ...(m.hovered === id ? [h.button.prop("buttonStyle", "borderless").prop("accessibilityLabel", "Pin")
            .prop("help", m.cleared ? undefined : m.presses % 2 === 0 ? "Pin thread" : "Unpin thread")
            .on("press", Message.Pin()).children(h.symbolImage.prop("systemName", m.presses % 2 === 0 ? "pin" : "pin.fill"))] : [])))),
    h.label.prop("value", `Selected: ${m.selected} · Beta enters: ${m.enters} · leaves: ${m.leaves}`),
    h.label.prop("value", `Menu: Alpha ${m.alpha}, Beta ${m.beta} · presses: ${m.presses}`),
    h.button.prop("title", m.cleared ? "Restore menu and help" : "Clear menu and help").on("press", Message.Clear()))
})

start(Sidebar, {})
