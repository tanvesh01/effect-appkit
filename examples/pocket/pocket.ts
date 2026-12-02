import "effect-swiftui/runtime"
import * as Command from "@effect/ui/Command"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import { ActionLabel, SemanticGroup } from "effect-swiftui/drawing"
import { MaterialCapsule, SafeAreaInset } from "effect-swiftui/insets"
import * as Schema from "effect/Schema"
import { initialTripState, makeTripClient, TripState } from "../sync/trip-client"
import { itinerary } from "./itinerary"
import { notebookTaskRow, notebookTitle } from "./marks"

const Section = Schema.Literals(["Checklist", "Completed"])
const edit = { id: Schema.String, done: Schema.Boolean }
const Message = UiSchema.TaggedEnum({ Received: { trip: TripState }, Selected: { section: Section }, SetDone: edit })
type Msg = typeof Message.Type
const client = makeTripClient()
const SetDone = Command.make("Pocket.SetDone", { args: edit }, ({ id, done }) => client.setDone(id, done))
const Pocket = component({ name: "PocketNotebook", model: Schema.Struct({ trip: TripState, section: Section }), message: Message }).make({
  init: () => ({ trip: initialTripState, section: "Checklist" as const }),
  subscriptions: () => [client.subscription(trip => Message.Received({ trip }))],
  update: {
    Received: ($, { trip }) => $.evolve({ trip }),
    Selected: ($, { section }) => $.evolve({ section }),
    SetDone: ($, { id, done }) => $.run(SetDone.make({ id, done }).pipe(Command.asNoop))
  },
  view: (h, { trip, section }) => {
    const { snapshot, connected, error } = trip
    const completed = snapshot?.tasks.filter(t => t.done).length ?? 0
    const routeVisible = section === "Checklist"
    const heading = (label: string) => SemanticGroup<Msg>({ label, heading: true }).children(
      h.label.prop("value", label).prop("style", { textStyle: "headline" }))
    return SafeAreaInset<Msg>({ edge: "bottom", spacing: 0 }).children(
      h.scroll.children(h.stack.prop("style", { alignment: "leading", spacing: 16, padding: 20, maxWidth: 600 }).children(
        heading("Travel Notebook"),
        error && h.stack.prop("style", { alignment: "leading", spacing: 4 }).children(
          h.symbolLabel.prop("title", connected ? "Couldn’t update the itinerary" : "Itinerary unavailable — reconnecting").prop("systemImage", "exclamationmark.triangle"),
          h.label.prop("value", error).prop("style", { textStyle: "callout" })),
        !snapshot && !error && h.progress.prop("title", "Opening itinerary…"),
        snapshot && notebookTitle(h, { title: snapshot.title, fraction: snapshot.tasks.length ? completed / snapshot.tasks.length : 0 }),
        snapshot && routeVisible && h.stack.prop("style", { alignment: "leading", spacing: 10 }).children(
          heading("The route"), h.label.prop("value", itinerary.article.lead).prop("fontWeight", "semibold").prop("lineSpacing", 3),
          h.label.prop("value", itinerary.article.body).prop("lineSpacing", 6)),
        snapshot && !routeVisible && heading("Completed tasks"),
        snapshot && !routeVisible && completed === 0 && h.label.prop("value", "No completed tasks yet."),
        snapshot && h.stack.prop("style", { alignment: "leading", spacing: 4 }).children(snapshot.tasks.filter(t => routeVisible || t.done).map(t =>
          notebookTaskRow(h, { title: t.title, done: t.done, identifier: `task.${t.id}`, large: true, disabled: !connected,
            change: done => Message.SetDone({ id: t.id, done }) }).key(t.id)))
      )),
      MaterialCapsule<Msg>({}).children(h.row.prop("style", { spacing: 2, padding: 4 }).children(
        (["Checklist", "Completed"] as const).map(tab => ActionLabel<Msg>({ label: tab, identifier: `section.${tab}`, selected: tab === section, minHeight: 44 },
          () => Message.Selected({ section: tab })).key(tab).children(h.symbolLabel.prop("title", tab)
            .prop("systemImage", tab === "Checklist" ? "checklist" : "checkmark.circle").prop("style", { padding: 8, textStyle: "subheadline",
              ...(section === tab ? { fill: { light: "#E0EDFF", dark: "#233852" }, cornerRadius: 22 } : {}) }))))))
  }
})

start(Pocket, {})
