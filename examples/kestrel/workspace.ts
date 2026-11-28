import "effect-appkit/runtime"
import { component, defineNativeView, start } from "effect-appkit"
import { initialNotebook, interact, Message, Model } from "./notebook.js"

const Workspace = defineNativeView<typeof Model.Type, { action: string; value: string }>("KestrelWorkspace")
const WorkspaceDemo = component({ name: "WorkspaceDemo", model: Model, message: Message }).make({
  init: initialNotebook,
  update: { Interact: interact },
  view: (_, model) => Workspace(model, event => Message.Interact(event))
})
start(WorkspaceDemo, {})
