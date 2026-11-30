import { component, defineNativeView, makeHost, SwiftUI, type Bridge } from "../../../src/swiftui.ts"
import * as Command from "@effect/ui/Command"
import * as Renderer from "@effect/ui/Renderer"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Schema from "effect/Schema"
import * as Scope from "effect/Scope"

const g = globalThis as typeof globalThis & Bridge & {
  benchWorkflow: "task-search" | "task-sort" | "form-save"
  markEntry(): void
  markCommit(updates: number): void
  __suUnmount(): Promise<void>
}
const taskTitles = ["Rail reservation", "Hotel booking", "Hike packing", "Museum ticket"]
const Task = Schema.Struct({ id: Schema.Number, title: Schema.String, done: Schema.Boolean })
const tasks = Array.from({ length: 128 }, (_, id) => ({ id, title: `${taskTitles[id % 4]} ${id}`, done: false }))
const Draft = { title: Schema.String, body: Schema.String }
const Message = UiSchema.TaggedEnum({
  Search: { query: Schema.String }, Toggle: { id: Schema.Number, done: Schema.Boolean }, Save: Draft, Saved: Draft
})
const Driver = defineNativeView<{}, Exclude<typeof Message.Type, { _tag: "Saved" }>>("Input")
const Row = component({ name: "TaskRow", props: Task, model: Schema.Null, message: Schema.Never }).make({
  init: () => null,
  update: ({ model }) => model,
  view: h => h.label.prop("value",
    h.props.done ? `${h.props.title} — done` : h.props.title)
})

const notes = new Map<string, string>()
const Save = Command.make("SaveNote", { args: Draft }, ({ title, body }) => Effect.promise(async () => {
  await Promise.resolve()
  notes.set(title, body.trim())
  return Message.Saved({ title, body: notes.get(title)! })
}))

let updates = 0
const mark = () => { g.markEntry(); updates++ }
const Model = Schema.Struct({ tasks: Schema.Array(Task), query: Schema.String, title: Schema.String,
  body: Schema.String, saving: Schema.Boolean })
const Workflow = component({ name: "Workflow", model: Model, message: Message }).make({
  init: () => ({ tasks: g.benchWorkflow === "form-save" ? [] : tasks, query: "", title: "", body: "", saving: false }),
  update: {
    Search: ($, { query }) => { mark(); return $.evolve({ query }) },
    Toggle: ($, { id, done }) => {
      mark()
      return $.evolve({ tasks: rows => rows.map(row => row.id === id ? { ...row, done } : row) })
    },
    Save: ($, { title, body }) => { mark(); return $.evolve({ title, body, saving: true }).run(Save.make({ title, body })) },
    Saved: ($, { title, body }) => { updates++; return $.evolve({ title, body, saving: false }) }
  },
  view(h, model) {
    const input = Driver({}, event => event)
    const status = h.label
    if (g.benchWorkflow === "form-save") {
      return h.stack.children(input, status.prop("value", String(model.saving ? -1 : model.body.length)),
        h.label.prop("value", model.saving ? `Saving: ${model.title}` : `Saved: ${model.title}`),
        h.label.prop("value", model.body))
    }
    const done = model.tasks.filter(task => task.done)
    const rows = g.benchWorkflow === "task-sort" ? [...model.tasks.filter(task => !task.done), ...done] :
      model.tasks.filter(task => task.title.toLowerCase().includes(model.query.toLowerCase()))
    return h.stack.children(input, status.prop("value", String(g.benchWorkflow === "task-sort" ? done.length : rows.length)),
      h.stack.children(...rows.map(row => Row(h, { key: String(row.id), props: row }))))
  }
})

const scope = Scope.makeUnsafe()
Effect.runSync(Renderer.mount(Workflow, {}, g.__suRoot).pipe(
  Effect.provideService(Renderer.Renderer, { host: { ...makeHost(g), commit: () => g.markCommit(updates) } }),
  Effect.provideService(SwiftUI, g), Scope.provide(scope)
))
g.__suUnmount = () => Effect.runPromise(Scope.close(scope, Exit.void))
