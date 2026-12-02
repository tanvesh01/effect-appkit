import "effect-swiftui/runtime"
import * as Command from "@effect/ui/Command"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, copyText, Menu, Picker, start, Toolbar } from "effect-swiftui"
import { ActionLabel } from "effect-swiftui/drawing"
import { MaterialCapsule } from "effect-swiftui/insets"
import { identity } from "effect/Function"
import * as Schema from "effect/Schema"
import { itinerary } from "../pocket/itinerary"
import { notebookTaskRow, notebookTitle } from "../pocket/marks"
import { makeTripClient, TripState } from "../sync/trip-client"
import { TripPlanner } from "./trip-planner"
import { styles } from "./styles"
export * from "./trip-planner"

const Document = Schema.Struct({
  id: Schema.String, title: Schema.String, space: Schema.String, tags: Schema.Array(Schema.String),
  pinned: Schema.Boolean, archived: Schema.Boolean, lead: Schema.String, body: Schema.String, nextStop: Schema.String
})
const Task = Schema.Struct({
  id: Schema.String, documentID: Schema.String, title: Schema.String, due: Schema.String, done: Schema.Boolean
})
const Model = Schema.Struct({
  documents: Schema.Array(Document), tasks: Schema.Array(Task), documentID: Schema.String,
  revision: Schema.Int, connected: Schema.Boolean, error: Schema.NullOr(Schema.String),
  edit: Schema.Struct({ taskID: Schema.String, inQueue: Schema.Boolean, done: Schema.Boolean }),
  section: Schema.String, filter: Schema.String, query: Schema.String, showSidebar: Schema.Boolean, showCompleted: Schema.Boolean
})
const rowActions = {
  SetLocalTaskDone: { documentID: Schema.String, taskID: Schema.String, done: Schema.Boolean, inQueue: Schema.optionalKey(Schema.Boolean) },
  OpenedDocument: { documentID: Schema.String }
}
const sidebarActions = { ChangedSearch: { query: Schema.String }, SelectedSection: { section: Schema.String } }
const noteActions = { CreatedNote: { text: Schema.String } }
const recentActions = { OpenedInboxNote: { documentID: Schema.String } }
const queueActions = {
  ...rowActions, SelectedFilter: { filter: Schema.String }, ChangedShowCompleted: { showCompleted: Schema.Boolean },
  AddedTask: { documentID: Schema.String, title: Schema.String }, ArchivedDocument: { documentID: Schema.String }
}
const readerActions = { ...rowActions, ClosedDocument: {} }
const RowMessage = UiSchema.TaggedEnum(rowActions)
const SidebarMessage = UiSchema.TaggedEnum(sidebarActions)
const QueueMessage = UiSchema.TaggedEnum(queueActions)
const ReaderMessage = UiSchema.TaggedEnum(readerActions)
const windowActions = { ToggledSidebar: {}, ReceivedTrip: { state: TripState } }
const Message = UiSchema.TaggedEnum({
  ...sidebarActions, ...queueActions, ...readerActions, ...windowActions, ...noteActions, ...recentActions
})

const EmptyModel = Schema.Struct({})
const empty = () => ({})
const PaneState = { connected: Schema.Boolean, edit: Model.fields.edit }
const RowProps = Schema.Struct({ task: Task, inQueue: Schema.Boolean, ...PaneState })
export const TaskRow = component({
  name: "TaskRow", props: RowProps, model: EmptyModel, message: RowMessage, events: RowMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { task, connected, inQueue, edit } = h.props
    return notebookTaskRow(h, { ...task, disabled: task.documentID === "alpine-trip" && !connected,
      delay: edit.taskID === task.id && edit.done === task.done && edit.inQueue === inQueue ? 0 : task.done ? 0.167 : 0.1,
      change: done => RowMessage.SetLocalTaskDone({ documentID: task.documentID, taskID: task.id, done, inQueue }),
      ...(inQueue && { open: () => RowMessage.OpenedDocument({ documentID: task.documentID }) }) })
  }
})

const SidebarProps = Schema.Struct({
  section: Schema.String, query: Schema.String, tags: Schema.Array(Schema.String), counts: Schema.Record(Schema.String, Schema.Number)
})
const collections = [["Inbox", "tray"], ["Tasks", "checklist"], ["Pinned", "pin"], ["Archive", "archivebox"]] as const
const places = [
  ["Itineraries", "map"], ["Naples", "sun.max"], ["Cinque Terre", "water.waves"], ["Turin", "tram"],
  ["Mont Blanc", "mountain.2"], ["Milan", "building.columns"], ["Zermatt", "snowflake"]
] as const
const SectionProps = Schema.Struct({ name: Schema.String, symbol: Schema.String, selected: Schema.Boolean, count: Schema.Int })
export const SidebarRow = component({
  name: "SidebarRow", props: SectionProps, model: EmptyModel, message: SidebarMessage, events: SidebarMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { name, symbol, selected, count } = h.props
    return (selected ? h.stack.prop("style", styles.sidebarSelected) : h.stack).children(
      ActionLabel<typeof SidebarMessage.Type>({ label: name, selected, fillWidth: true }, () => SidebarMessage.SelectedSection({ section: name })).children(h.row.prop("style", styles.sectionRow).children(
        h.symbolImage.prop("systemName", symbol).prop("style", { width: 16 }),
        h.label.prop("value", name).prop("style", styles.sectionName).prop("lineLimit", 1), h.spacer,
        count > 0 && h.label.prop("value", String(count)).prop("style", styles.caption)
      ))
    )
  }
})
export const Sidebar = component({
  name: "Sidebar", props: SidebarProps, model: EmptyModel, message: SidebarMessage, events: SidebarMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { query, section, tags, counts } = h.props
    const choice = (name: string, symbol: string) => SidebarRow(h, {
      key: name, props: { name, symbol, selected: section === name,
        count: name === "Inbox" || name === "Pinned" || name === "Archive" ? 0 : counts[name] ?? 0 }, onEmit: identity
    })
    return h.stack.prop("style", styles.sidebar).children(
      h.stack.prop("style", { padding: 10 }).children(h.row.prop("style", styles.search).children(
        h.symbolImage.prop("systemName", "magnifyingglass").prop("style", { foreground: "secondary" }),
        h.textField.prop("placeholder", "Search trip notes…").prop("value", query).prop("submitLabel", "search")
          .prop("textFieldStyle", "plain").prop("accessibilityLabel", "Search trip notes")
          .on("change", query => SidebarMessage.ChangedSearch({ query })),
        query !== "" && ActionLabel<typeof SidebarMessage.Type>({ label: "Clear search" }, () => SidebarMessage.ChangedSearch({ query: "" })).children(
          h.symbolImage.prop("systemName", "xmark.circle.fill"))
      )),
      h.scroll.children(h.stack.prop("style", styles.sidebarList).children(
        collections.map(([name, symbol]) => choice(name, symbol)),
        h.label.prop("value", "Travel notebook").prop("style", styles.sectionLabel),
        places.map(([name, symbol]) => choice(name, symbol)),
        h.label.prop("value", "Tags").prop("style", styles.sectionLabel),
        tags.map(tag => choice(tag, "tag"))
      ))
    )
  }
})

const Group = Schema.Struct({ id: Schema.String, title: Schema.String, fraction: Schema.Number, tasks: Schema.Array(Task) })
const QueueProps = Schema.Struct({
  section: Schema.String, filter: Schema.String, documentID: Schema.String, selectedTitle: Schema.String,
  canArchive: Schema.Boolean, showCompleted: Schema.Boolean, groups: Schema.Array(Group), ...PaneState
})
const QueueGroupProps = Schema.Struct({ group: Group, selected: Schema.Boolean, ...PaneState })
export const QueueGroup = component({
  name: "QueueGroup", props: QueueGroupProps, model: EmptyModel, message: RowMessage, events: RowMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { group, selected, connected, edit } = h.props
    return h.stack.prop("style", styles.checklist).children(
      notebookTitle(h, { title: group.title, fraction: group.fraction, selected, delay: edit.inQueue ? 0 : 0.16,
        open: () => RowMessage.OpenedDocument({ documentID: group.id }) }),
      group.tasks.map(task => TaskRow(h, { key: task.id, props: { task, inQueue: true, connected, edit }, onEmit: identity }))
    )
  }
})
const ComposerMessage = UiSchema.TaggedEnum({ Open: {}, Cancel: {}, Edit: { title: Schema.String }, Add: { title: Schema.String } })
export const NewTask = component({ name: "NewTask", props: Schema.Struct({ documentID: Schema.String, selectedTitle: Schema.String, canAdd: Schema.Boolean }),
  model: Schema.Struct({ adding: Schema.Boolean, draft: Schema.String }), message: ComposerMessage, events: QueueMessage }).make({
  init: () => ({ adding: false, draft: "" }),
  update: {
    Open: $ => $.props.canAdd ? { adding: true, draft: "" } : $.model,
    Cancel: $ => $.evolve({ adding: false }), Edit: ($, { title }) => $.evolve({ draft: title }),
    Add: ($, { title }) => $.model.adding && $.props.canAdd && title.trim() ? $.evolve({ adding: false }).emit(
      QueueMessage.AddedTask({ documentID: $.props.documentID, title: title.trim() })) : $.model
  },
  view: (h, model) => h.popover.prop("isPresented", model.adding).on("dismissed", ComposerMessage.Cancel()).children(
    MaterialCapsule<typeof ComposerMessage.Type>({}).children(ActionLabel<typeof ComposerMessage.Type>({ label: "New Task", disabled: !h.props.canAdd }, () => ComposerMessage.Open()).children(
      h.symbolLabel.prop("systemImage", "plus").prop("title", "New Task").prop("style", { width: 166, height: 31, textStyle: "headline" }))),
    h.stack.prop("style", { padding: 16, width: 280, spacing: 12 }).children(
      h.label.prop("value", "New Task").prop("style", styles.heading), h.label.prop("value", h.props.selectedTitle).prop("style", styles.caption),
      h.textField.prop("placeholder", "Task title").prop("value", model.draft).prop("focused", true).prop("textFieldStyle", "roundedBorder")
        .on("change", title => ComposerMessage.Edit({ title })).on("submit", title => ComposerMessage.Add({ title })),
      h.row.children(h.spacer, h.button.prop("title", "Cancel").prop("keyboardShortcut", { key: "escape" }).on("press", ComposerMessage.Cancel()),
        h.button.prop("title", "Add Task").prop("disabled", !h.props.canAdd || !model.draft.trim()).prop("keyboardShortcut", { key: "return" })
          .on("press", ComposerMessage.Add({ title: model.draft }))))
  )
})
const filters = ["All", "Today", "Upcoming"].map(id => ({ id, title: id }))
export const TaskQueue = component({
  name: "TaskQueue", props: QueueProps, model: EmptyModel, message: QueueMessage, events: QueueMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => {
    const { groups, connected, edit, documentID, section, filter, showCompleted, selectedTitle, canArchive } = h.props
    return h.stack.prop("style", styles.queuePane).children(
      h.row.prop("style", styles.queueHeader).children(h.label.prop("value", section).prop("style", styles.heading).prop("lineLimit", 1), h.spacer,
        Picker({ title: "Due date filter", selection: filter, items: filters, adaptiveSegmented: true }, filter => QueueMessage.SelectedFilter({ filter })),
        MaterialCapsule<typeof QueueMessage.Type>({}).children(Menu({ title: "Task list options", systemImage: "ellipsis",
          items: [{ id: "completed", title: "Show Completed", checked: showCompleted }] }, () => QueueMessage.ChangedShowCompleted({ showCompleted: !showCompleted })))),
      groups.length ? h.scroll.children(h.stack.prop("style", styles.queue).children(groups.map(group =>
        QueueGroup(h, { key: group.id, props: { group, selected: group.id === documentID, connected, edit }, onEmit: identity })
      ))) : h.stack.prop("style", styles.emptyState).children(h.symbolImage.prop("systemName", "checklist"),
        h.label.prop("value", "No matching tasks").prop("style", styles.heading), h.label.prop("value", "Try another view or due date.")),
      canArchive && MaterialCapsule<typeof QueueMessage.Type>({}).children(h.row.prop("style", { padding: 6 }).children(
        h.label.prop("value", `${selectedTitle} is done`).prop("style", styles.caption),
        h.button.prop("title", "Archive").on("press", QueueMessage.ArchivedDocument({ documentID })))),
      h.stack.prop("style", { padding: 12 }).children(NewTask(h, { key: documentID || "none", props: { documentID, selectedTitle,
        canAdd: !!documentID && (documentID !== "alpine-trip" || connected) }, onEmit: identity }))
    )
  }
})

const ReaderProps = Schema.Struct({ document: Schema.NullOr(Document), tasks: Schema.Array(Task), fraction: Schema.Number, ...PaneState })
const sizes = { Small: 13, Standard: 15, Large: 18 }
const ReaderSize = Schema.Literals(["Small", "Standard", "Large"])
const ReaderControl = UiSchema.TaggedEnum({ ...readerActions, Sized: { size: ReaderSize },
  Details: { open: Schema.Boolean }, Jump: {}, Copy: {} })
const CopyTitle = Command.make("Notebook.CopyTitle", { args: { title: Schema.String } }, ({ title }) => copyText(title))
export const DocumentReader = component({
  name: "DocumentReader", props: ReaderProps, model: Schema.Struct({ size: ReaderSize, sequence: Schema.Int, details: Schema.Boolean }),
  message: ReaderControl, events: ReaderMessage
}).make({
  init: () => ({ size: "Standard" as const, sequence: 0, details: false }),
  update: ($, message) => {
    switch (message._tag) {
      case "Sized": return $.evolve({ size: message.size })
      case "Details": return $.evolve({ details: message.open })
      case "Jump": return $.evolve({ sequence: $.model.sequence + 1 })
      case "Copy": return $.props.document ? $.run(CopyTitle.make({ title: $.props.document.title }).pipe(Command.asNoop)) : $.model
      default: return $.emit(message)
    }
  },
  view: (h, model) => {
    const { document, tasks, fraction, connected, edit } = h.props
    const reader = h.stack.prop("style", styles.readerPane)
    if (!document) return reader.children(h.stack.prop("style", styles.emptyState).children(h.symbolImage.prop("systemName", "doc.text"),
      h.label.prop("value", "No document selected").prop("style", styles.heading), h.label.prop("value", "Choose a document in the task list to read it here.")))
    const heading = (title: string, anchor: string) => h.label.prop("value", title).prop("style", styles.heading)
      .prop("scrollAnchor", anchor).prop("accessibilityHeading", true).prop("textSelectable", true)
    const prose = (text: string) => h.label.prop("value", text).prop("style", styles.prose).prop("fontSize", sizes[model.size])
      .prop("lineSpacing", 3).prop("textSelectable", true)
    const byline = h.row.prop("style", styles.byline).children(
      h.label.prop("value", document.space).prop("style", styles.caption),
      document.tags.map(tag => h.label.key(tag).prop("value", tag).prop("style", styles.badge))
    )
    const icon = (label: string, symbol: string, message: typeof ReaderControl.Type, disabled = false) =>
      ActionLabel({ label, hint: label, disabled }, () => message).children(h.symbolImage.prop("systemName", symbol).prop("style", { width: 29, height: 30 }))
    const capsule = () => MaterialCapsule<typeof ReaderControl.Type>({})
    const toolbar = h.row.prop("style", styles.readerHeader).children(capsule().children(icon("Close document", "xmark", ReaderControl.ClosedDocument())), h.spacer,
        capsule().children(h.row.prop("style", { spacing: 0 }).children(Menu({ title: "Reader text size", systemImage: "textformat.size",
          items: Object.keys(sizes).map(id => ({ id, title: id, checked: model.size === id })) }, size => ReaderControl.Sized({ size: size as keyof typeof sizes })),
          icon("Go to checklist", "checklist", ReaderControl.Jump(), !tasks.length))),
        capsule().children(h.row.prop("style", { spacing: 0 }).children(
          h.popover.prop("isPresented", model.details).on("dismissed", ReaderControl.Details({ open: false })).children(
            icon("Document details", "note", ReaderControl.Details({ open: !model.details })),
            h.stack.prop("style", styles.details).children(h.label.prop("value", document.title).prop("style", styles.title), byline)),
          Menu({ title: "Document options", systemImage: "ellipsis", items: [{ id: "copy", title: "Copy Document Title" }, { id: "close", title: "Close Document" }] },
            id => id === "copy" ? ReaderControl.Copy() : ReaderControl.ClosedDocument()))))
    const article = h.stack.prop("style", styles.article).children(
        h.stack.prop("style", styles.passage).children(
          notebookTitle(h, { title: document.title, fraction, delay: edit.inQueue ? 0.16 : 0 }),
          byline,
          document.id === "alpine-trip" && TripPlanner(h, { key: "trip-planner" })
        ),
        tasks.length > 0 && h.stack.key("checklist").prop("style", styles.checklist).children(
          heading(document.nextStop ? "Before we go" : "Checklist", "checklist"),
          tasks.map(task => TaskRow(h, { key: task.id, props: { task, inQueue: false, connected, edit }, onEmit: identity }))
        ),
        (document.lead !== "" || document.body !== "") && h.stack.key("route").prop("style", styles.passage).children(
          document.nextStop !== "" && heading("The route", "route"),
          document.lead !== "" && h.label.prop("value", document.lead).prop("style", styles.heading).prop("textSelectable", true),
          document.body !== "" && prose(document.body)
        ),
        document.nextStop !== "" && h.stack.key("next").prop("style", styles.passage).children(
          heading("First stop", "firstStop"),
          prose(document.nextStop)
        )
    )
    const margin = h.stack.prop("relativeFrame", { axis: "horizontal", fraction: 0.072, min: 24, max: 60 })
    return reader.children(toolbar, h.scroll.key(document.id).prop("scrollTo", model.sequence ? { anchor: "checklist", sequence: model.sequence } : undefined)
      .children(h.row.prop("style", { spacing: 0 }).children(margin, article, margin)))
  }
})

const NoteEvent = UiSchema.TaggedEnum(noteActions)
const DraftMessage = UiSchema.TaggedEnum({ Edited: { text: Schema.String }, Submitted: { text: Schema.String } })
export const QuickNote = component({
  name: "QuickNote", model: Schema.String, message: DraftMessage, events: NoteEvent
}).make({
  init: () => "",
  update: {
    Edited: (_, { text }) => text,
    Submitted: ($, { text }) => text.trim() ? $.set("").emit(NoteEvent.CreatedNote({ text })) : $.model
  },
  view: (h, draft) => h.stack.prop("style", styles.notePanel).children(
    h.label.prop("value", "Quick Note · first line is the title").prop("style", styles.heading),
    h.textEditor.prop("value", draft).prop("accessibilityLabel", "Quick Note draft").prop("focused", true)
      .on("change", text => DraftMessage.Edited({ text }))
      .on("submit", text => DraftMessage.Submitted({ text })),
    h.row.prop("style", styles.byline).children(
      h.button.prop("title", "Add to Inbox").prop("style", styles.noteAction)
        .prop("keyboardShortcut", { key: "return", modifiers: ["command", "shift"] }).on("press", DraftMessage.Submitted({ text: draft })),
      h.label.prop("value", "⇧⌘Return").prop("style", styles.caption)
    )
  )
})

const RecentMessage = UiSchema.TaggedEnum(recentActions)
const RecentProps = Schema.Struct({ notes: Schema.Array(Schema.Struct({ id: Schema.String, title: Schema.String })) })
export const RecentNotes = component({
  name: "RecentNotes", props: RecentProps, model: EmptyModel, message: RecentMessage, events: RecentMessage
}).make({
  init: empty,
  update: ($, message) => $.emit(message),
  view: h => h.stack.prop("style", styles.notePanel).children(
    h.label.prop("value", "Recent Inbox notes").prop("style", styles.heading),
    h.scroll.prop("followBottom", true).children(h.props.notes.map(note =>
      h.button.key(note.id).prop("title", note.title).on("press", RecentMessage.OpenedInboxNote({ documentID: note.id }))))
  )
})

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
    if (!belongsTo(model.section, doc, tasks.length > 0)) continue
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

function firstDocument(model: typeof Model.Type, section: string) {
  return model.documents.find(d => belongsTo(section, d, section === "Tasks" && model.tasks.some(t => t.documentID === d.id)))?.id ?? ""
}

// A hot edit replaces command closures but keeps the live keyed subscription. New commands must
// still use that subscription's client. A production surface owns a fresh JavaScript context.
const preview = globalThis as typeof globalThis & { __suHot?: boolean; notebookPreviewClient?: ReturnType<typeof makeTripClient> }
const client = preview.__suHot ? preview.notebookPreviewClient ??= makeTripClient() : makeTripClient()
const SetDone = Command.make("Notebook.SetDone", { args: { taskID: Schema.String, done: Schema.Boolean } }, ({ taskID, done }) => client.setDone(taskID, done))
const AddTask = Command.make("Notebook.AddTask", { args: { title: Schema.String } }, ({ title }) => client.addTask(title))
export const TravelNotebook = component({ name: "TravelNotebook", model: Model, message: Message }).make({
  init: () => ({
    documents, tasks, revision: -1, connected: false, error: null, edit: { taskID: "", done: false, inQueue: false },
    documentID: "alpine-trip", section: "Tasks", filter: "All", query: "", showSidebar: true, showCompleted: true
  }),
  subscriptions: () => [client.subscription(state => Message.ReceivedTrip({ state }))],
  update: {
    ReceivedTrip: ({ model }, { state: { snapshot, connected, error } }) => {
      const next = { ...model, connected, error }
      if (!snapshot || snapshot.revision <= model.revision) return next
      return { ...next, revision: snapshot.revision,
        documents: model.documents.map(d => d.id === "alpine-trip" ? { ...d, title: snapshot.title } : d),
        tasks: [...model.tasks.filter(t => t.documentID !== "alpine-trip"),
          ...snapshot.tasks.map(t => task(t.id, "alpine-trip", t.title, Object.hasOwn(itineraryDue, t.id) ? itineraryDue[t.id] : "", t.done))] }
    },
    ToggledSidebar: ({ model }) => ({ ...model, showSidebar: !model.showSidebar }),
    SelectedSection: ({ model }, { section }) => ({ ...model, section, filter: "All", query: "", documentID: firstDocument(model, section) }),
    SelectedFilter: ({ model }, { filter }) => ["All", "Today", "Upcoming"].includes(filter) ? { ...model, filter } : model,
    ChangedShowCompleted: ({ model }, { showCompleted }) => ({ ...model, showCompleted }),
    ChangedSearch: ({ model }, { query }) => ({ ...model, query }),
    OpenedDocument: ({ model }, { documentID }) => model.documents.some(d => d.id === documentID) ? { ...model, documentID } : model,
    ClosedDocument: ({ model }) => ({ ...model, documentID: "" }),
    SetLocalTaskDone: ($, { documentID, taskID, done, inQueue = false }) => {
      const edit = { taskID, done, inQueue }
      if (documentID === "alpine-trip") return $.model.connected ? $.evolve({ edit }).run(SetDone.make({ taskID, done }).pipe(Command.asNoop)) : $.model
      return $.evolve({ edit, tasks: $.model.tasks.map(t => t.documentID === documentID && t.id === taskID ? { ...t, done } : t) })
    },
    AddedTask: ($, message) => {
      const { model } = $
      const title = message.title.trim()
      if (!title || !message.documentID) return model
      if (message.documentID === "alpine-trip") return model.connected ? $.run(AddTask.make({ title }).pipe(Command.asNoop)) : model
      return { ...model, tasks: [...model.tasks, task(`new-${model.tasks.length + 1}`, message.documentID, title)] }
    },
    CreatedNote: ({ model }, { text }) => {
      const [title, ...lines] = text.trim().split("\n")
      if (!title) return model
      const added = note(`note-${model.documents.length + 1}`, title, "Inbox", [], "", lines.join("\n").trim())
      return { ...model, documents: [...model.documents, added], documentID: added.id, section: "Inbox", filter: "All", query: "" }
    },
    OpenedInboxNote: ({ model }, { documentID }) => ({ ...model, documentID, section: "Inbox", filter: "All", query: "" }),
    ArchivedDocument: ({ model }, { documentID }) => {
      const group = model.tasks.filter(t => t.documentID === documentID)
      if (!group.length || group.some(t => !t.done)) return model
      const next = { ...model, documents: model.documents.map(d => d.id === documentID ? { ...d, archived: true } : d) }
      return { ...next, documentID: firstDocument(next, model.section) }
    }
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
    const pane = { connected: model.connected, edit: model.edit }
    const panes = h.row.prop("style", styles.panes).children(
      model.showSidebar && h.stack.key("sidebar").prop("relativeFrame", { axis: "horizontal", fraction: 0.17, min: 174, max: 244 })
        .prop("style", styles.sidebarPane).children(Sidebar(h, { props: sidebarProps(model, byDocument), onEmit: identity })),
      model.showSidebar && h.divider.key("edge"),
      h.stack.key("queue").prop("relativeFrame", { axis: "horizontal", fraction: 0.255, min: 272, max: 365 })
        .prop("style", { padding: { top: model.showSidebar ? 0 : 52 } }).children(TaskQueue(h, { props: {
          ...pane, section: model.section, filter: model.filter, documentID: model.documentID, selectedTitle: document?.title ?? "",
          canArchive: document !== null && !document.archived && completed === 1,
          showCompleted: model.showCompleted, groups: queueGroups(model, byDocument)
        }, onEmit: identity })),
      h.stack.key("reader").prop("style", { spacing: 0 }).children(
        DocumentReader(h, { props: { ...pane, document, tasks, fraction: completed }, onEmit: identity }), h.divider,
        h.row.prop("style", styles.noteShelf).prop("relativeFrame", { axis: "vertical", fraction: 0.21, min: 136, max: 152 }).children(
          QuickNote(h, { onEmit: identity }),
          RecentNotes(h, { props: { notes: model.documents.filter(d => d.space === "Inbox" && !d.archived) }, onEmit: identity }))))
    return Toolbar<typeof Message.Type>({ navigation: true, hiddenBackground: true, items: [{ id: "sidebar", title: model.showSidebar ? "Hide sidebar" : "Show sidebar", systemImage: "sidebar.left" }] },
      () => Message.ToggledSidebar()).children(h.zStack.prop("ignoresSafeArea", "top").children(h.stack.prop("style", { spacing: 0 }).children(panes,
        model.error ? h.symbolLabel.prop("title", model.error).prop("systemImage", "exclamationmark.triangle").prop("style", styles.connection)
          : !model.connected && h.label.prop("value", "Connecting to the shared itinerary…").prop("style", styles.connection))))
  }
})

start(TravelNotebook, {})
