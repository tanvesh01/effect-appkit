import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Open = Schema.Literals(["None", "Details", "Notice", "Remove"])
const App = component({
  name: "Presentations", model: Schema.Struct({ open: Open, dismissals: Schema.Number, result: Schema.String }),
  message: Schema.Literals(["Details", "Notice", "Remove", "Close", "Dismissed", "Read", "Deleted", "Kept"])
}).make({
  init: () => ({ open: "None", dismissals: 0, result: "No action" }),
  update: ({ model }, message) => {
    switch (message) {
      case "Details": case "Notice": case "Remove": return { ...model, open: message }
      case "Close": return { ...model, open: "None" }
      case "Dismissed": return { ...model, open: "None", dismissals: model.dismissals + 1 }
      default: return { ...model, result: message }
    }
  },
  view: (h, m) => h.stack.prop("style", { alignment: "leading", spacing: 12, padding: 16 }).children(
    h.label.prop("value", "Route notebook").prop("bold", true),
    h.row.children(
      h.popover.prop("isPresented", m.open === "Details").on("dismissed", "Dismissed").children(
        h.button.prop("title", "Route details").on("press", "Details"),
        h.stack.prop("style", { padding: 14, spacing: 8 }).children(
          h.label.prop("value", "Col du Bonhomme"), h.button.prop("title", "Close details").on("press", "Close"))),
      h.alert.prop("title", "Route saved").prop("message", "The route is available offline.")
        .prop("isPresented", m.open === "Notice").on("dismissed", "Dismissed").children(
          h.button.prop("title", "Show notice").on("press", "Notice"),
          h.button.prop("title", "Got it").on("press", "Read").children(h.symbolImage.prop("systemName", "checkmark"))),
      h.confirmationDialog.prop("title", "Remove route?").prop("message", "This removes the local copy.")
        .prop("isPresented", m.open === "Remove").on("dismissed", "Dismissed").children(
          h.button.prop("title", "Remove route").on("press", "Remove"),
          h.button.prop("title", "Remove copy").prop("role", "destructive").on("press", "Deleted"),
          h.button.prop("title", "Keep route").prop("role", "cancel").on("press", "Kept"))),
    h.label.prop("value", `${m.result} · ${m.dismissals} native dismissals`))
})

start(App, {})
