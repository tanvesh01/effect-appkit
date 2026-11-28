import "effect-appkit/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeView, start } from "effect-appkit"
import * as Schema from "effect/Schema"

const Document = Schema.Struct({
  id: Schema.String, title: Schema.String, space: Schema.String, tags: Schema.Array(Schema.String),
  pinned: Schema.Boolean, archived: Schema.Boolean, lead: Schema.String, body: Schema.String, launch: Schema.String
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
  return { id, title, space, tags, lead, body, launch: "", pinned: false, archived: false }
}

const documents: typeof Model.Type.documents = [
  note("screenshots", "App Store Screenshots", "Kestrel", [], "Show the trail, not the toolbar.",
    "Open with an actual route on the map. Keep the captions short enough to read on the smaller phone and leave the last frame for the trailhead."),
  {
    ...note("launch", "Kestrel 3.0 Launch Plan", "Kestrel", [], "Kestrel 3.0 works when your phone doesn't.",
      `We tried "Your whole trail, in your pocket" (sounds like every map app) and "Built for no bars" (Marcus liked it, Lena pointed out half our users don't know what "bars" means outside the US). The sentence above survived three rounds, so it's the spine: every asset, screenshot and press line has to be true to it. If a feature doesn't serve it, it's in the release notes, not the story.`),
    pinned: true,
    launch: `Offline Trails — download a whole region (a national park, a range, a county) and get turn-by-turn routing with zero signal. The headline. Regions went from 410 MB to 160 MB on average after Priya's tile compaction, which is the only reason "download the whole region" is a reasonable thing to ask of a phone.`
  },
  note("trailhead", "A question from the trailhead", "Inbox", [], "What happens when the trail sign and the map disagree?",
    "A ranger asked this after the field test. Bring the two photos to the next map review, and ask which route gets cleared first after winter."),
  note("november", "November field notes", "Journal", [], "The best feedback came on the walk back.",
    "Everyone had put their phone away by the last mile. At the car we drew the route from memory and circled the fork none of us had noticed."),
  note("map-talk", "Maps you can fold", "Ideas", ["#ideas/talks", "#someday"], "A short talk about what paper maps get right.",
    "Bring the creased ridge map. Unfolding it lets you see where the path ends without losing where you started."),
  note("books", "On the nightstand", "Reading", ["#to-read"], "Next up: The Living Mountain.",
    "Read one chapter outside before the mornings turn too cold. Copy the passage on cloud shadows into the field journal."),
  note("bread", "Rosemary skillet bread", "Recipes", ["#baking", "#comfort"], "The loaf for a rainy Sunday.",
    "Oil the skillet generously, press rosemary into the dough, and finish with flaky salt. Let the crust settle before slicing."),
  note("kyoto", "Kyoto on foot", "Japan", ["#travel", "#travel/japan"], "Start early on the canal path.",
    "Leave the afternoon open. The little station bakery makes a good meeting point if we take different paths back."),
  note("ridge", "A weekend in the Dolomites", "Dolomites", ["#travel", "#travel/weekend"], "Take the first lift and walk the ridge before lunch.",
    "Pack the paper map even with the region downloaded. If the clouds settle below the saddle, turn back at the hut."),
  note("walk", "The lunch-hour loop", "Health", [], "Twenty quiet minutes, no pace target.",
    "The route past the allotments is sheltered from the wind. Leave the headphones at the desk and notice which trees are changing first."),
  { ...note("beta", "Summer beta debrief", "Kestrel", [], "The field test is wrapped.",
    "The biggest request was a single download for a whole region. Carry that into the autumn launch plan."), archived: true }
]

function task(id: string, documentID: string, title: string, due = "", done = false): typeof Task.Type {
  return { id, documentID, title, due, done }
}
const tasks = [
  task("regions", "screenshots", "Pick the two regions (one US, one Europe)", "", true),
  task("frames", "screenshots", 'Capture raw frames on the 6.9" and 6.3" sizes', "", true),
  task("captions", "screenshots", "Lock captions with Lena", "Today"),
  task("recut", "screenshots", "Frame 3 recut: the first one showed a 31% battery", "", true),
  task("rollback", "launch", "Write the rollback runbook (store phased release pause, server flag kill)"),
  task("room", "launch", "Book the war room and the pizza"),
  task("crashes", "launch", 'Agree what "crash-free" counts (sessions, not users)'),
  task("notes", "launch", "Release notes final, both stores, all six languages", "Nov 27"),
  task("review", "launch", "Submit 3.0 for App Store and Play review", "Nov 28"),
  task("decision", "launch", "Go/no-go with Marcus, Priya, Jonah", "Nov 30")
]

function belongsTo(section: string, doc: typeof Document.Type, model: typeof Model.Type) {
  if (section === "Archive") return doc.archived
  if (doc.archived) return false
  switch (section) {
    case "Tasks": return model.tasks.some(task => task.documentID === doc.id)
    case "Pinned": return doc.pinned
    case "Travel": return ["Travel", "Japan", "Dolomites"].includes(doc.space)
    default: return doc.space === section || doc.tags.includes(section)
  }
}

const WorkspaceDemo = component({ name: "WorkspaceDemo", model: Model, message: Message }).make({
  init: () => ({ documents, tasks, documentID: "launch", section: "Tasks", filter: "All", query: "" }),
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
