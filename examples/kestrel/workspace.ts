import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeContainer, defineNativeView, start } from "effect-swiftui"
import { identity, memoize } from "effect/Function"
import * as Schema from "effect/Schema"
import { itinerary } from "../pocket/itinerary"
import { TripSnapshot } from "../sync/snapshot"

const Document = Schema.Struct({
  id: Schema.String, title: Schema.String, space: Schema.String, tags: Schema.Array(Schema.String),
  pinned: Schema.Boolean, archived: Schema.Boolean, lead: Schema.String, body: Schema.String, nextStop: Schema.String
})
const Task = Schema.Struct({
  id: Schema.String, documentID: Schema.String, title: Schema.String, due: Schema.String, done: Schema.Boolean
})
const Model = Schema.Struct({
  documents: Schema.Array(Document), tasks: Schema.Array(Task), documentID: Schema.String,
  revision: Schema.Int,
  section: Schema.String, filter: Schema.String, query: Schema.String, showSidebar: Schema.Boolean, showCompleted: Schema.Boolean
})
const rowActions = {
  SetLocalTaskDone: { documentID: Schema.String, taskID: Schema.String, done: Schema.Boolean },
  OpenedDocument: { documentID: Schema.String }
}
const sidebarActions = { ChangedSearch: { query: Schema.String }, SelectedSection: { section: Schema.String }, CreatedNote: { text: Schema.String } }
const queueActions = {
  ...rowActions, SelectedFilter: { filter: Schema.String }, ChangedShowCompleted: { showCompleted: Schema.Boolean },
  AddedTask: { documentID: Schema.String, title: Schema.String }, ArchivedDocument: { documentID: Schema.String }
}
const readerActions = { ...rowActions, ClosedDocument: {} }
const RowMessage = UiSchema.TaggedEnum(rowActions)
const SidebarMessage = UiSchema.TaggedEnum(sidebarActions)
const QueueMessage = UiSchema.TaggedEnum(queueActions)
const ReaderMessage = UiSchema.TaggedEnum(readerActions)
const windowActions = { ToggledSidebar: {}, TripCommitted: { snapshot: TripSnapshot } }
const Message = UiSchema.TaggedEnum({ ...sidebarActions, ...queueActions, ...readerActions, ...windowActions })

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
    return QueueView({ ...props, groups: groups.map(({ tasks, ...group }) => ({ ...group, taskIDs: tasks.map(t => t.id) })) }, identity)
      .children(groups.flatMap(group => group.tasks.map(task => TaskRow(h, { key: `${group.id}:${task.id}`, props: { task, inQueue: true }, onEmit: identity }))))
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
    return ReaderView({ ...props, taskIDs: tasks.map(t => t.id) }, identity)
      .children(tasks.map(task => TaskRow(h, { key: task.id, props: { task, inQueue: false }, onEmit: identity })))
  }
})

const WindowView = defineNativeContainer<{ showSidebar: boolean }, Extract<typeof Message.Type, { _tag: keyof typeof windowActions }>>("NotebookWindow")

function note(id: string, title: string, space: string, tags: string[], lead: string, body: string): typeof Document.Type {
  return { id, title, space, tags, lead, body, nextStop: "", pinned: false, archived: false }
}

const documents: typeof Model.Type.documents = [
  note("naples", "Postcards from Naples", "Naples", ["#journal", "#food"], "I still have the paper bag from that first sfogliatella.",
    "I ate it standing outside the station and got crumbs all over my map. By the third morning the man at the bar knew I wanted my espresso there, not to go. I meant to write down his name. I drew the little blue cups instead."),
  {
    ...note("alpine-trip", itinerary.title, "Itineraries", ["#rail", "#hiking"], itinerary.article.lead, itinerary.article.body),
    pinned: true,
    nextStop: "Cinque Terre — I’m looking for a room in Levanto so I can leave the bag behind. One day for the villages by train, one for a walk, and a spare afternoon for whichever beach I want to go back to."
  },
  note("hut-reply", "A reply from the rifugio", "Inbox", ["#hut-nights"], "Ask which nights still have two bunks together.",
    "I pencilled the hut into the map, not the calendar. Once they write back I can decide how long to stay in Courmayeur."),
  note("turin", "A market morning in Turin", "Turin", ["#markets", "#food"], "Leave the first morning for Porta Palazzo.",
    "I want to buy peaches for the train and find a café under the arcades. The Egyptian Museum can have the afternoon; I don’t want to carry a museum ticket around while I’m choosing tomatoes."),
  note("milan", "Milan between trains", "Milan", ["#rail"], "Stay the night instead of calling Milan a connection.",
    "Leave the bag near Centrale, take a notebook to Brera, and walk until it’s time for dinner. I’ve left the next train unbooked so there’s room for a second coffee."),
  note("coast", "Five villages, no rush", "Cinque Terre", ["#coast", "#rail"], "Base in Levanto and travel light.",
    "Start with a swim, check which paths are open, then pick a village for lunch. Bring the little notebook: I want to sketch the boats pulled up in Riomaggiore."),
  note("tmb", "Tour du Mont Blanc", "Mont Blanc", ["#hiking", "#hut-nights"], "Walk a few stages from Courmayeur, not the whole loop this time.",
    "Choose the overnight stops before the daily distances. I’ve marked Val Ferret on the paper map and left a spare day in town if the weather turns."),
  note("zermatt", "Three nights in Zermatt", "Zermatt", ["#hiking", "#rail"], "A room near the station, with space to dry two pairs of boots.",
    "I want at least one unhurried morning in the valley. If the sky is clear I’ll take the Gornergrat train; if it’s low cloud, there’s a bakery I’d like to find again."),
  { ...note("ferry", "The ferry ticket I kept", "Naples", ["#journal"], "The ink has almost faded off the ticket.",
    "I tucked it beside a drawing of the bay. Next time I’ll take the same early boat and sit on the other side."), archived: true }
]

function task(id: string, documentID: string, title: string, due = "", done = false): typeof Task.Type {
  return { id, documentID, title, due, done }
}
const itineraryDue: Partial<Record<string, string>> = {
  "trail-map": "Jun 12", "milan-night": "Jun 14", "zermatt-train": "Jun 16"
}
const tasks = [
  task("postcards", "naples", "Post the cards from the old town", "", true),
  task("film", "naples", "Develop the roll from the bay", "", true),
  task("notebook", "naples", "Paste the ferry ticket into my journal", "Today"),
  task("recipe", "naples", "Write down Rosa’s pasta recipe", "", true)
]

function belongsTo(section: string, doc: typeof Document.Type, hasTasks: boolean) {
  if (section === "Archive") return doc.archived
  if (doc.archived) return false
  switch (section) {
    case "Tasks": return hasTasks
    case "Pinned": return doc.pinned
    default: return doc.space === section || doc.tags.includes(section)
  }
}

type Model = typeof Model.Type
type TasksByDocument = ReadonlyMap<string, Model["tasks"]>
const noTasks: Model["tasks"] = []
const byDocument = memoize((tasks: Model["tasks"]): TasksByDocument => {
  const index = new Map<string, (typeof Task.Type)[]>()
  for (const task of tasks) {
    const group = index.get(task.documentID)
    if (group) group.push(task)
    else index.set(task.documentID, [task])
  }
  return index
})

const sidebarSummary = memoize((documents: Model["documents"]) => memoize((index: TasksByDocument) => {
  const counts: Record<string, number> = {}
  const tags = new Set<string>()
  for (const doc of documents) {
    for (const tag of doc.tags) tags.add(tag)
    if (doc.archived) {
      counts.Archive = (counts.Archive ?? 0) + 1
      continue
    }
    for (const name of [doc.space, ...doc.tags]) counts[name] = (counts[name] ?? 0) + 1
    if (doc.pinned) counts.Pinned = (counts.Pinned ?? 0) + 1
    for (const task of index.get(doc.id) ?? noTasks) if (!task.done) counts.Tasks = (counts.Tasks ?? 0) + 1
  }
  return { tags: [...tags].sort(), counts }
}))

const fraction = memoize((tasks: Model["tasks"]) => {
  return tasks.length ? tasks.reduce((done, t) => done + Number(t.done), 0) / tasks.length : 0
})

const searchTitle = memoize((task: typeof Task.Type) => task.title.toLocaleLowerCase())

function queueGroups(model: Model, index: TasksByDocument) {
  const groups: (typeof Group.Type)[] = []
  const query = model.query.toLocaleLowerCase()
  for (const doc of model.documents) {
    const tasks = index.get(doc.id) ?? noTasks
    if (!belongsTo(model.section, doc, tasks.length > 0)) continue
    const titleMatches = query === "" || doc.title.toLocaleLowerCase().includes(query)
    const matches = titleMatches && model.filter === "All" ? tasks : tasks.filter(t => (titleMatches || searchTitle(t).includes(query)) &&
      (model.filter === "All" || (!t.done && (model.filter === "Today" ? t.due === "Today" : t.due !== "" && t.due !== "Today"))))
    if (!matches.length && !(model.filter === "All" && titleMatches)) continue
    const visible = model.showCompleted ? matches : matches.filter(t => !t.done)
    if (visible.length || (model.section !== "Tasks" && model.filter === "All")) {
      groups.push({ id: doc.id, title: doc.title, fraction: fraction(tasks), tasks: visible })
    }
  }
  return groups
}

function firstDocument(model: typeof Model.Type, section: string) {
  return model.documents.find(d => belongsTo(section, d, section === "Tasks" && model.tasks.some(t => t.documentID === d.id)))?.id ?? ""
}

function applyTripTasks(tasks: Model["tasks"], next: typeof TripSnapshot.Type.tasks): Model["tasks"] {
  const current = byDocument(tasks).get("alpine-trip") ?? noTasks
  const same = (t: typeof Task.Type, n: typeof next[number]) => t.id === n.id && t.title === n.title && t.done === n.done
  if (current.length === next.length && next.every((n, i) => same(current[i], n))) return tasks
  const old = new Map(current.map(t => [t.id, t]))
  return [...tasks.filter(t => t.documentID !== "alpine-trip"), ...next.map(n => {
    const previous = old.get(n.id)
    return previous && same(previous, n) ? previous : task(n.id, "alpine-trip", n.title, Object.hasOwn(itineraryDue, n.id) ? itineraryDue[n.id] : "", n.done)
  })]
}

const TravelNotebook = component({ name: "TravelNotebook", model: Model, message: Message }).make({
  init: () => ({
    documents, tasks, revision: -1, documentID: "alpine-trip", section: "Tasks", filter: "All", query: "", showSidebar: true, showCompleted: true
  }),
  update: {
    TripCommitted: ({ model }, { snapshot }) => snapshot.revision <= model.revision ? model : ({
      ...model, revision: snapshot.revision,
      documents: model.documents.some(d => d.id === "alpine-trip" && d.title !== snapshot.title)
        ? model.documents.map(d => d.id === "alpine-trip" ? { ...d, title: snapshot.title } : d) : model.documents,
      tasks: applyTripTasks(model.tasks, snapshot.tasks)
    }),
    ToggledSidebar: ({ model }) => ({ ...model, showSidebar: !model.showSidebar }),
    SelectedSection: ($, { section }) => $.evolve({ section, filter: "All", query: "", documentID: firstDocument($.model, section) }),
    SelectedFilter: ($, { filter }) => ["All", "Today", "Upcoming"].includes(filter) ? $.evolve({ filter }) : $.model,
    ChangedShowCompleted: ($, { showCompleted }) => $.evolve({ showCompleted }),
    ChangedSearch: ($, { query }) => $.evolve({ query }),
    OpenedDocument: ($, { documentID }) => $.model.documents.some(d => d.id === documentID) ? $.evolve({ documentID }) : $.model,
    ClosedDocument: $ => $.evolve({ documentID: "" }),
    SetLocalTaskDone: ({ model }, { documentID, taskID, done }) => {
      if (documentID === "alpine-trip") return model
      const index = model.tasks.findIndex(t => t.documentID === documentID && t.id === taskID)
      if (index < 0 || model.tasks[index].done === done) return model
      const tasks = model.tasks.slice()
      tasks[index] = { ...tasks[index], done }
      return { ...model, tasks }
    },
    AddedTask: ({ model }, message) => {
      const title = message.title.trim()
      if (!title || !message.documentID || message.documentID === "alpine-trip") return model
      return { ...model, tasks: [...model.tasks, task(`new-${model.tasks.length + 1}`, message.documentID, title)] }
    },
    CreatedNote: ({ model }, { text }) => {
      const [title, ...lines] = text.trim().split("\n")
      if (!title) return model
      const added = note(`note-${model.documents.length + 1}`, title, "Inbox", [], "", lines.join("\n").trim())
      return { ...model, documents: [...model.documents, added], documentID: added.id, section: "Inbox", filter: "All", query: "" }
    },
    ArchivedDocument: ({ model }, { documentID }) => {
      const group = model.tasks.filter(t => t.documentID === documentID)
      if (!group.length || group.some(t => !t.done)) return model
      const next = { ...model, documents: model.documents.map(d => d.id === documentID ? { ...d, archived: true } : d) }
      return { ...next, documentID: firstDocument(next, model.section) }
    }
  },
  view: (h, model) => {
    const index = byDocument(model.tasks)
    const document = model.documents.find(d => d.id === model.documentID) ?? null
    const tasks = index.get(model.documentID) ?? noTasks
    const completed = fraction(tasks)
    return WindowView<typeof Message.Type>({ showSidebar: model.showSidebar }, identity).children(
      model.showSidebar && Sidebar(h, { props: { section: model.section, query: model.query, ...sidebarSummary(model.documents)(index) }, onEmit: identity }),
      TaskQueue(h, { props: {
        section: model.section, filter: model.filter, documentID: model.documentID, selectedTitle: document?.title ?? "",
        canArchive: document !== null && !document.archived && completed === 1,
        showCompleted: model.showCompleted, groups: queueGroups(model, index)
      }, onEmit: identity }),
      DocumentReader(h, { props: { document, tasks, fraction: completed }, onEmit: identity })
    )
  }
})

start(TravelNotebook, {})
