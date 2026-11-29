import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeView, start } from "effect-swiftui"
import * as Schema from "effect/Schema"

const Evidence = Schema.Struct({ source: Schema.String, text: Schema.String, url: Schema.String })
const Brief = Schema.Struct({
  id: Schema.String, title: Schema.String, summary: Schema.String, updatedAt: Schema.String,
  layout: Schema.String, evidence: Schema.Array(Evidence)
})
const Connector = Schema.Struct({ name: Schema.String, url: Schema.String, tools: Schema.Array(Schema.String), tokenEnv: Schema.String })
const snapshotFields = { briefs: Schema.Array(Brief), connectors: Schema.Array(Connector), error: Schema.String, discovery: Schema.NullOr(Connector) }
const decodeSnapshot = Schema.decodeUnknownSync(Schema.Struct({ ...snapshotFields, discovery: Schema.optional(Connector) }))
const Model = Schema.Struct({ ...snapshotFields, section: Schema.String, selected: Schema.String, pending: Schema.String })
const Message = UiSchema.TaggedEnum({ Interact: { action: Schema.String, value: Schema.String } })
const Shell = defineNativeView<typeof Model.Type, { action: string; value: string }>("WorkBriefShell")

// Opening the app reads the latest saved brief even if it was prepared yesterday.
const App = component({ name: "WorkBrief", model: Model, message: Message }).make({
  init: () => ({ briefs: [], connectors: [], discovery: null, error: "", section: "Today", selected: "", pending: "state" }),
  update: {
    Interact: ({ model }, { action, value }) => {
      switch (action) {
        case "section": return ["Today", "Past", "Settings"].includes(value)
          ? { ...model, section: value, selected: value === "Today" ? model.briefs[0]?.id ?? "" : "" } : model
        case "select": return model.briefs.some(b => b.id === value) ? { ...model, section: "Past", selected: value } : model
        case "begin": return { ...model, pending: value, error: "" }
        case "failure": return { ...model, pending: "", error: value }
        case "snapshot": {
          try {
            const data = decodeSnapshot(JSON.parse(value))
            const briefs = [...data.briefs].sort((a, b) => Date.parse(b.updatedAt) - Date.parse(a.updatedAt))
            const generated = model.pending === "ask" && !data.error
            const section = generated ? "Today" : model.section
            const selected = section === "Today" ? briefs[0]?.id ?? "" : briefs.some(b => b.id === model.selected) ? model.selected : ""
            return { ...model, ...data, briefs, discovery: data.discovery ?? null, section, selected, pending: "" }
          } catch {
            return { ...model, pending: "", error: "The backend returned an unreadable work brief." }
          }
        }
        default: return model
      }
    }
  },
  view: (_, model) => Shell(model, event => Message.Interact(event))
})

start(App, {})
