import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeView, start } from "effect-appkit"
import * as Schema from "effect/Schema"

const Document = Schema.Struct({
  id: Schema.String, title: Schema.String, space: Schema.String, tags: Schema.Array(Schema.String),
  pinned: Schema.Boolean, archived: Schema.Boolean, lead: Schema.String, body: Schema.String, nextStop: Schema.String
})
const Task = Schema.Struct({
  id: Schema.String, documentID: Schema.String, title: Schema.String, due: Schema.String, done: Schema.Boolean
})
const Model = Schema.Struct({
  documents: Schema.Array(Document), tasks: Schema.Array(Task), documentID: Schema.String,
  section: Schema.String, filter: Schema.String, query: Schema.String
})
const event = { action: Schema.String, value: Schema.String }
const Message = UiSchema.TaggedEnum({ Interact: event })
const Workspace = defineNativeView<typeof Model.Type, { action: string; value: string }>("KestrelWorkspace")

function note(id: string, title: string, space: string, tags: string[], lead: string, body: string): typeof Document.Type {
  return { id, title, space, tags, lead, body, nextStop: "", pinned: false, archived: false }
}

const documents: typeof Model.Type.documents = [
  note("naples", "Postcards from Naples", "Naples", ["#journal", "#food"], "I still have the paper bag from that first sfogliatella.",
    "I ate it standing outside the station and got crumbs all over my map. By the third morning the man at the bar knew I wanted my espresso there, not to go. I meant to write down his name. I drew the little blue cups instead."),
  {
    ...note("alpine-trip", "From Naples to the Alps", "Itineraries", ["#rail", "#hiking"], "Last time I went south for Naples. This summer I’m taking the slow way north.",
      "First, a few days by the water in Cinque Terre. Then Turin for the market at Porta Palazzo, and Courmayeur for a stretch of the Tour du Mont Blanc. I’m saving Milan for the journey east and Zermatt for the last few days. No plans for the final morning except a window seat."),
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
const tasks = [
  task("postcards", "naples", "Post the cards from the old town", "", true),
  task("film", "naples", "Develop the roll from the bay", "", true),
  task("notebook", "naples", "Paste the ferry ticket into my journal", "Today"),
  task("recipe", "naples", "Write down Rosa’s pasta recipe", "", true),
  task("levanto", "alpine-trip", "Book a room in Levanto"),
  task("turin-train", "alpine-trip", "Choose the train to Turin"),
  task("hut", "alpine-trip", "Reserve a bunk near Courmayeur"),
  task("trail-map", "alpine-trip", "Pack the Tour du Mont Blanc map", "Jun 12"),
  task("milan-night", "alpine-trip", "Find a small hotel in Milan", "Jun 14"),
  task("zermatt-train", "alpine-trip", "Save the train times to Zermatt", "Jun 16")
]

function belongsTo(section: string, doc: typeof Document.Type, model: typeof Model.Type) {
  if (section === "Archive") return doc.archived
  if (doc.archived) return false
  switch (section) {
    case "Tasks": return model.tasks.some(task => task.documentID === doc.id)
    case "Pinned": return doc.pinned
    default: return doc.space === section || doc.tags.includes(section)
  }
}

const WorkspaceDemo = component({ name: "WorkspaceDemo", model: Model, message: Message }).make({
  init: () => ({ documents, tasks, documentID: "alpine-trip", section: "Tasks", filter: "All", query: "" }),
  update: {
    Interact: ({ model }, { action, value }) => {
      switch (action) {
        case "toggle": return { ...model, tasks: model.tasks.map(t => t.id === value ? { ...t, done: !t.done } : t) }
        case "document": return value === "" || model.documents.some(d => d.id === value) ? { ...model, documentID: value } : model
        case "section": return {
          ...model, section: value, filter: "All", query: "",
          documentID: model.documents.find(d => belongsTo(value, d, model))?.id ?? ""
        }
        case "filter": return ["All", "Today", "Upcoming"].includes(value) ? { ...model, filter: value } : model
        case "query": return { ...model, query: value }
        case "archive": {
          const group = model.tasks.filter(t => t.documentID === value)
          if (!group.length || group.some(t => !t.done)) return model
          const documents = model.documents.map(doc => doc.id === value ? { ...doc, archived: true } : doc)
          const next = { ...model, documents }
          return { ...next, documentID: documents.find(doc => belongsTo(model.section, doc, next))?.id ?? "" }
        }
        case "note": {
          const [title, ...lines] = value.trim().split("\n")
          if (!title) return model
          const added = note(`note-${model.documents.length + 1}`, title, "Inbox", [], "", lines.join("\n").trim())
          return { ...model, documents: [...model.documents, added], documentID: added.id, section: "Inbox", filter: "All", query: "" }
        }
        case "add": {
          const title = value.trim()
          if (!title || !model.documentID) return model
          const added = task(`new-${model.tasks.length + 1}`, model.documentID, title)
          return { ...model, tasks: [...model.tasks, added] }
        }
        default: return model
      }
    }
  },
  view: (_, model) => Workspace(model, event => Message.Interact(event))
})

start(WorkspaceDemo, {})
