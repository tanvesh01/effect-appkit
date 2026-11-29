import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeContainer, defineNativeView, start } from "effect-appkit"
import { identity } from "effect/Function"
import * as Schema from "effect/Schema"

import { belongsTo, Document, initialNotebook, interact, Model as NotebookModel, Task } from "./notebook.js"

const Model = Schema.Struct({ ...NotebookModel.fields, showSidebar: Schema.Boolean, showCompleted: Schema.Boolean })
const rowActions = { ToggledTask: { taskID: Schema.String }, OpenedDocument: { documentID: Schema.String } }
const sidebarActions = { ChangedSearch: { query: Schema.String }, SelectedSection: { section: Schema.String }, CreatedNote: { text: Schema.String } }
const queueActions = {
  ...rowActions, SelectedFilter: { filter: Schema.String }, ChangedShowCompleted: { showCompleted: Schema.Boolean },
  AddedTask: { title: Schema.String }, ArchivedDocument: { documentID: Schema.String }
}
const readerActions = { ...rowActions, ClosedDocument: {} }
const RowMessage = UiSchema.TaggedEnum(rowActions)
const SidebarMessage = UiSchema.TaggedEnum(sidebarActions)
const QueueMessage = UiSchema.TaggedEnum(queueActions)
const ReaderMessage = UiSchema.TaggedEnum(readerActions)
const Message = UiSchema.TaggedEnum({ ...sidebarActions, ...queueActions, ...readerActions, ToggledSidebar: {} })

const EmptyModel = Schema.Struct({})
const empty = () => ({})
const RowProps = Schema.Struct({ task: Task, inQueue: Schema.Boolean })
const RowView = defineNativeView<typeof RowProps.Type, typeof RowMessage.Type>("NotebookTaskRow")
const TaskRow = component({
  name: "TaskRow", props: RowProps, model: EmptyModel, message: RowMessage, events: RowMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => RowView(h.props, identity)
})

const SidebarProps = Schema.Struct({
  section: Schema.String, query: Schema.String, tags: Schema.Array(Schema.String), counts: Schema.Record(Schema.String, Schema.Number)
})
const SidebarView = defineNativeView<typeof SidebarProps.Type, typeof SidebarMessage.Type>("NotebookSidebar")
const Sidebar = component({
  name: "Sidebar", props: SidebarProps, model: EmptyModel, message: SidebarMessage, events: SidebarMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => SidebarView(h.props, identity)
})

const Group = Schema.Struct({ id: Schema.String, title: Schema.String, fraction: Schema.Number, tasks: Schema.Array(Task) })
const QueueProps = Schema.Struct({
  section: Schema.String, filter: Schema.String, documentID: Schema.String, selectedTitle: Schema.String,
  canArchive: Schema.Boolean, showCompleted: Schema.Boolean, groups: Schema.Array(Group)
})
type NativeGroup = Omit<typeof Group.Type, "tasks"> & { taskIDs: string[] }
type NativeQueue = Omit<typeof QueueProps.Type, "groups"> & { groups: NativeGroup[] }
const QueueView = defineNativeContainer<NativeQueue, typeof QueueMessage.Type>("NotebookQueue")
const TaskQueue = component({
  name: "TaskQueue", props: QueueProps, model: EmptyModel, message: QueueMessage, events: QueueMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { groups, ...props } = h.props
    return QueueView(h, { ...props, groups: groups.map(({ tasks, ...group }) => ({ ...group, taskIDs: tasks.map(t => t.id) })) }).on("event", identity)
      .children(groups.flatMap(group => group.tasks.map(task => TaskRow(h, { key: task.id, props: { task, inQueue: true }, onEmit: identity }))))
  }
})

const ReaderProps = Schema.Struct({ document: Schema.NullOr(Document), tasks: Schema.Array(Task), fraction: Schema.Number })
type NativeReader = Omit<typeof ReaderProps.Type, "tasks"> & { taskIDs: string[] }
const ReaderView = defineNativeContainer<NativeReader, typeof ReaderMessage.Type>("NotebookReader")
const DocumentReader = component({
  name: "DocumentReader", props: ReaderProps, model: EmptyModel, message: ReaderMessage, events: ReaderMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { tasks, ...props } = h.props
    return ReaderView(h, { ...props, taskIDs: tasks.map(t => t.id) }).on("event", identity)
      .children(tasks.map(task => TaskRow(h, { key: task.id, props: { task, inQueue: false }, onEmit: identity })))
  }
})

const WindowView = defineNativeContainer<{ showSidebar: boolean }, Extract<typeof Message.Type, { _tag: "ToggledSidebar" }>>("NotebookWindow")

type TasksByDocument = Map<string, (typeof Task.Type)[]>

function sidebarProps(model: typeof Model.Type, byDocument: TasksByDocument): typeof SidebarProps.Type {
  const counts: Record<string, number> = {}
  const tags = new Set<string>()
  for (const doc of model.documents) {
    for (const tag of doc.tags) tags.add(tag)
    if (doc.archived) {
      counts.Archive = (counts.Archive ?? 0) + 1
      continue
    }
    for (const name of [doc.space, ...doc.tags]) counts[name] = (counts[name] ?? 0) + 1
    if (doc.pinned) counts.Pinned = (counts.Pinned ?? 0) + 1
    for (const task of byDocument.get(doc.id) ?? []) if (!task.done) counts.Tasks = (counts.Tasks ?? 0) + 1
  }
  return { section: model.section, query: model.query, tags: [...tags].sort(), counts }
}

function fraction(tasks: readonly (typeof Task.Type)[]) {
  return tasks.length ? tasks.reduce((done, t) => done + Number(t.done), 0) / tasks.length : 0
}

function queueGroups(model: typeof Model.Type, byDocument: TasksByDocument) {
  const groups: (typeof Group.Type)[] = []
  const query = model.query.toLocaleLowerCase()
  for (const doc of model.documents) {
    const tasks = byDocument.get(doc.id) ?? []
    if (!belongsTo(model.section, doc, model, tasks)) continue
    const titleMatches = doc.title.toLocaleLowerCase().includes(query)
    const matches = tasks.filter(t => (titleMatches || t.title.toLocaleLowerCase().includes(query)) &&
      (model.filter === "All" || (!t.done && (model.filter === "Today" ? t.due === "Today" : t.due !== "" && t.due !== "Today"))))
    if (!matches.length && !(model.filter === "All" && titleMatches)) continue
    const visible = model.showCompleted ? matches : matches.filter(t => !t.done)
    if (visible.length || (model.section !== "Tasks" && model.filter === "All")) {
      groups.push({ id: doc.id, title: doc.title, fraction: fraction(tasks), tasks: visible })
    }
  }
  return groups
}

const TravelNotebook = component({ name: "TravelNotebook", model: Model, message: Message }).make({
  init: () => ({ ...initialNotebook(), showSidebar: true, showCompleted: true }),
  update: {
    ToggledSidebar: ({ model }) => ({ ...model, showSidebar: !model.showSidebar }),
    ChangedShowCompleted: ({ model }, { showCompleted }) => ({ ...model, showCompleted }),
    ClosedDocument: (ctx) => interact(ctx, { action: "document", value: "" }),
    SelectedSection: (ctx, { section }) => interact(ctx, { action: "section", value: section }),
    SelectedFilter: (ctx, { filter }) => interact(ctx, { action: "filter", value: filter }),
    ChangedSearch: (ctx, { query }) => interact(ctx, { action: "query", value: query }),
    OpenedDocument: (ctx, { documentID }) => interact(ctx, { action: "document", value: documentID }),
    ToggledTask: (ctx, { taskID }) => interact(ctx, { action: "toggle", value: taskID }),
    AddedTask: (ctx, { title }) => interact(ctx, { action: "add", value: title }),
    CreatedNote: (ctx, { text }) => interact(ctx, { action: "note", value: text }),
    ArchivedDocument: (ctx, { documentID }) => interact(ctx, { action: "archive", value: documentID })
  },
  view: (h, model) => {
    const byDocument: TasksByDocument = new Map()
    for (const task of model.tasks) {
      const group = byDocument.get(task.documentID)
      if (group) group.push(task)
      else byDocument.set(task.documentID, [task])
    }
    const document = model.documents.find(d => d.id === model.documentID) ?? null
    const tasks = byDocument.get(model.documentID) ?? []
    const completed = fraction(tasks)
    return WindowView(h, { showSidebar: model.showSidebar }).on("event", identity).children(
      model.showSidebar && Sidebar(h, { props: sidebarProps(model, byDocument), onEmit: identity }),
      TaskQueue(h, { props: {
        section: model.section, filter: model.filter, documentID: model.documentID, selectedTitle: document?.title ?? "",
        canArchive: document !== null && !document.archived && completed === 1,
        showCompleted: model.showCompleted, groups: queueGroups(model, byDocument)
      }, onEmit: identity }),
      DocumentReader(h, { props: { document, tasks, fraction: completed }, onEmit: identity })
    )
  }
})

start(TravelNotebook, {})
