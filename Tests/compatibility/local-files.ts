import { component, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Files = Schema.Array(Schema.Struct({ name: Schema.String, url: Schema.String }))
const App = component({
  name: "LocalFiles", model: Schema.Struct({ files: Files, events: Schema.Number }), message: Files
}).make({
  init: () => ({ files: [], events: 0 }),
  update: ({ model }, files) => ({ files: [...model.files, ...files], events: model.events + 1 }),
  view: (h, model) => h.stack.prop("style", { padding: 16, spacing: 10 }).children(
    h.fileImporter.prop("title", "Choose file…").on("select", file => [file]),
    h.row.children(
      h.row.prop("style", { padding: 10, border: { color: "accent", width: 1 } }).on("drop", files => files)
        .children(h.label.prop("value", "Drop files here")),
      h.row.prop("style", { padding: 10 }).children(h.label.prop("value", "Ordinary row"))),
    h.label.prop("value", model.files.map(file => file.name).join(", ") || "No selection"),
    h.label.prop("value", `Events: ${model.events}`))
})

start(App, {})
