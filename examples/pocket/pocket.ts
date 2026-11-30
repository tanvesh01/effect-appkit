import "effect-swiftui/runtime"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, defineNativeContainer, defineNativeView, start } from "effect-swiftui"
import * as Schema from "effect/Schema"
import { itinerary } from "./itinerary"
import { TripSnapshot, TripTask } from "../sync/snapshot"

const Model = Schema.Struct({ snapshot: Schema.NullOr(TripSnapshot) })
const Message = UiSchema.TaggedEnum({ TripCommitted: { snapshot: TripSnapshot } })
type Page = { title: string | null, done: readonly boolean[], article: typeof itinerary.article }
const Notebook = defineNativeContainer<Page, typeof TripSnapshot.Type>("PocketNotebook")
const TaskRow = defineNativeView<typeof TripTask.Type>("PocketTask")

const Pocket = component({ name: "PocketNotebook", model: Model, message: Message }).make({
  init: () => ({ snapshot: null }),
  update: {
    TripCommitted: ({ model }, { snapshot }) =>
      model.snapshot && snapshot.revision <= model.snapshot.revision ? model : { snapshot }
  },
  view: (_, { snapshot }) => Notebook<typeof Message.Type>({
    title: snapshot?.title ?? null, done: snapshot?.tasks.map(t => t.done) ?? [], article: itinerary.article
  }, snapshot => Message.TripCommitted({ snapshot }))
    .children(snapshot?.tasks.map(task => TaskRow(task)) ?? [])
})

start(Pocket, {})
