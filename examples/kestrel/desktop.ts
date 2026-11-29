import "effect-appkit/runtime"
import { component, start, type WorkspaceAction } from "effect-appkit"
import * as Schema from "effect/Schema"
import { belongsTo, initialNotebook, interact, Message, Model } from "./notebook.js"

// Same documents, checklist, and update logic as the recorded SwiftUI leaf. No registration.
const DesktopModel = Schema.Struct({ ...Model.fields, page: Schema.Number, status: Schema.String })
const sections = ["Tasks", "Pinned", "Inbox", "Archive", "Naples", "Turin", "Milan", "Zermatt"].map(title => ({ id: title, title }))
const commands: readonly WorkspaceAction[] = [
  { id: "reader", title: "Read note", symbol: "book", key: "1" },
  { id: "checklist", title: "Show checklist", symbol: "checklist", key: "2" }
]
const columns = [{ id: "title", title: "Document", width: 190 }, { id: "space", title: "Place", width: 95 }]
const filterNames = ["All", "Today", "Upcoming"] as const
const filterMenus = Object.fromEntries(filterNames.map(selected =>
  [selected, filterNames.map(title => ({ id: title, title, checked: title === selected }))]))
const archive = [{ id: "cancel", title: "Cancel" }, { id: "archive", title: "Archive" }]
const send = (action: string, value = "") => Message.Interact({ action, value })
const Desktop = component({ name: "DesktopNotebook", model: DesktopModel, message: Message }).make({
  init: () => ({ ...initialNotebook(), page: 0, status: "" }),
  update: {
    Interact: ({ model }, event) => {
      if (event.action === "page") return { ...model, page: event.value === "checklist" ? 1 : 0 }
      if (event.action === "status") return model.status === event.value ? model : { ...model, status: event.value }
      return { ...model, ...interact({ model }, event) }
    }
  },
  view: (h, model) => {
    const visible = model.documents.filter(d => belongsTo(model.section, d, model))
    const doc = visible.find(d => d.id === model.documentID)
    const tasks = model.tasks.filter(t => t.documentID === doc?.id && (model.filter === "Today" ? t.due === "Today" : model.filter === "Upcoming" ? !!t.due && t.due !== "Today" : true))
    const page = (id: string) => send("page", id)
    const title = h.label.prop("textStyle", { font: "title" })
    const small = h.label.prop("textStyle", { font: "caption", color: "secondary" })
    return h.desktop.prop("title", "Travel Notebook").prop("toolbar", commands).prop("commands", commands).prop("contextMenu", commands).on("action", page).children(
      h.split.prop("axis", "horizontal").children(
        h.material.prop("material", "sidebar").prop("size", { minWidth: 135 }).children(
          h.row.prop("padding", 10).children(
            h.image.prop("source", { symbol: "map", description: "Travel journal" }).prop("size", { width: 20, height: 20 }),
            h.label.prop("value", "Notebook").prop("textStyle", { font: "headline" })),
          h.list.prop("rows", sections).prop("selection", model.section).on("select", section => section ? send("section", section) : undefined)),
        h.table.prop("columns", columns).prop("size", { minWidth: 310 }).prop("rows", visible.map(d => ({ id: d.id, title: d.title, cells: { space: d.space } })))
          .prop("selection", doc?.id ?? null).on("select", id => send("document", id ?? "")),
        h.stack.prop("padding", 16).prop("alignment", "fill").prop("size", { minWidth: 265 }).children(
          title.prop("value", doc?.title ?? "No document"),
          h.row.children(h.menuButton.prop("title", "Navigate").prop("items", commands).on("action", page),
            h.popover.prop("title", "About").children(h.stack.prop("padding", 14).children("Travel Notebook", "Written in TypeScript; rendered by AppKit.")),
            h.sheet.prop("title", "Trip details").children(h.stack.prop("padding", 16).children(doc?.lead || "No note selected"))),
          h.navigation.prop("page", model.page).children(
            h.scroll.children(h.stack.prop("padding", 8).prop("alignment", "fill").children(
              small.prop("value", doc?.space ?? ""), h.label.prop("value", doc?.lead ?? "").prop("textStyle", { font: "headline", wrap: true }),
              h.label.prop("value", doc?.body ?? "").prop("textStyle", { wrap: true }),
              h.grid.prop("columns", 2).prop("spacing", 4).children(...(doc?.tags ?? []).map(tag => small.prop("value", tag))))),
            h.stack.prop("alignment", "fill").children(
              h.menuButton.prop("title", `Filter: ${model.filter}`).prop("items", filterMenus[model.filter]!).on("action", filter => send("filter", filter)),
              h.scroll.children(...tasks.map(t => h.checkbox.key(t.id).prop("title", t.title).prop("checked", t.done).on("change", send("toggle", t.id)))),
              h.alert.prop("title", "Archive…").prop("message", "Archive this document?").prop("detail", "Only documents with a completed checklist can be archived.")
                .prop("items", archive).on("action", id => id === "archive" && doc ? send("archive", doc.id) : undefined))),
          h.inputArea.prop("label", "Import note").prop("dragText", doc?.title ?? "").prop("size", { height: 40 })
            .on("hover", over => send("status", over ? "Drop text or files here to make an inbox note" : ""))
            .on("key", input => input.phase === "down" && input.characters === "1" ? page("reader") : undefined)
            .on("drop", input => send("note", input.text || input.files.join("\n")))
            .children(small.prop("value", model.status || "Drop a note here"))))
    )
  }
})
start(Desktop, {})
