import "effect-appkit/runtime"
import * as Command from "@effect/ui/Command"
import * as Component from "@effect/ui/Component"
import * as Schema from "effect/Schema"
import { component, defineNativeView, start } from "effect-appkit"
import { WriteClipboardText } from "effect-appkit/services"
import { initialNotebook, interact, Message, Model } from "./notebook.js"

const WorkspaceModel = Schema.Struct({ ...Model.fields, addingTask: Schema.Boolean, showCompleted: Schema.Boolean, copyFailed: Schema.Boolean })
const Workspace = defineNativeView<typeof WorkspaceModel.Type, { action: string; value: string }>("KestrelWorkspace")
const WorkspaceDemo = component({ name: "WorkspaceDemo", model: WorkspaceModel, message: Message }).make({
  init: () => ({ ...initialNotebook(), addingTask: false, showCompleted: true, copyFailed: false }),
  update: { Interact: ($, event) => {
    switch (event.action) {
      case "newTask": return $.evolve({ addingTask: $.model.documentID !== "" })
      case "dismissTask": return $.evolve({ addingTask: false })
      case "showCompleted": return $.evolve({ showCompleted: event.value === "true" })
      case "copyTitle": {
        const doc = $.model.documents.find(d => d.id === $.model.documentID)
        if (!doc) return $.model
        return $.run(WriteClipboardText.make({ text: doc.title }).pipe(Command.match({
          onSuccess: () => Message.Interact({ action: "copyResult", value: "ok" }),
          onFailure: () => Message.Interact({ action: "copyResult", value: "failed" })
        })))
      }
      case "copyResult": return $.evolve({ copyFailed: event.value === "failed" })
    }
    const next = interact($, event)
    return next === $.model ? $.model : $.evolve({
      ...next, addingTask: $.model.addingTask && event.action !== "add" && next.documentID === $.model.documentID,
      copyFailed: $.model.copyFailed && next.documentID === $.model.documentID
    })
  } },
  view: (_, model) => Workspace(model, event => Message.Interact(event))
})
start(Component.provide(WorkspaceDemo, WriteClipboardText.layer), {})
