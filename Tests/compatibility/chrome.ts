import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { component, Menu, Picker, start, Toolbar, WindowCommands } from "effect-swiftui"

const Message = UiSchema.TaggedEnum({ Choose: { id: Schema.String }, Perform: { id: Schema.String } })
const perform = (id: string): typeof Message.Type => Message.Perform({ id })
const folders = [{ id: "inbox", title: "Inbox" }, { id: "saved", title: "Saved" }, { id: "shared", title: "Shared" }]
const Desk = component({
  name: "ReadingDesk",
  model: Schema.Struct({ folder: Schema.String, result: Schema.String }),
  message: Message
}).make({
  init: () => ({ folder: "inbox", result: "Ready" }),
  update: {
    Choose: ({ model }, { id }) => id === "shared" ? { ...model, result: "Shared requires an account" } : { ...model, folder: id, result: "Folder changed" },
    Perform: ({ model }, { id }) => ({ ...model, result: id })
  },
  view: (h, model) => WindowCommands({ title: "Reading Desk", items: [{ id: "Reset zoom", title: "Actual size" }] }, perform).children(
    Toolbar({ items: [{ id: "Refreshed", title: "Refresh", systemImage: "arrow.clockwise" }] }, perform).children(
      h.stack.prop("style", { width: 320, spacing: 12 }).children(
        h.label.prop("value", `${model.folder} · ${model.result}`),
        Picker({ title: "Folder", selection: model.folder, items: folders }, id => Message.Choose({ id })),
        Menu({ title: "Organize", items: [{ id: "Flagged", title: "Flag for later", systemImage: "flag" },
          { id: "Removed", title: "Remove", disabled: true }] }, perform)
      )
    )
  )
})
start(Desk, {})
