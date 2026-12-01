import * as UiSchema from "@effect/ui/UiSchema"
import { component } from "effect-swiftui"
import { identity } from "effect/Function"
import * as Schema from "effect/Schema"
import { styles } from "./styles"

const empty = () => ({})
const EmptyModel = Schema.Struct({})
const readOnly = { model: EmptyModel, message: Schema.Never }

export const GuideCover = component({
  name: "GuideCover", props: Schema.Struct({ title: Schema.String, route: Schema.String }), ...readOnly
}).make({
  init: empty, update: empty,
  view: h => h.stack.prop("style", styles.cover).children(
    h.label.prop("value", "FIELD GUIDE   /   SUMMER").prop("style", styles.coverKicker),
    h.label.prop("value", h.props.title).prop("style", styles.coverTitle),
    h.label.prop("value", h.props.route).prop("style", styles.coverRoute)
  )
})

const Transport = Schema.Literals(["Rail", "Trail"])
export const TravelStamp = component({ name: "TravelStamp", props: Schema.Struct({ mode: Transport }), ...readOnly }).make({
  init: empty, update: empty,
  view: h => h.label.prop("value", h.props.mode).prop("style", h.props.mode === "Rail" ? styles.railStamp : styles.trailStamp)
})

export const RouteStage = component({
  name: "RouteStage", props: Schema.Struct({ folio: Schema.String, stop: Schema.String, mode: Transport, detail: Schema.String }), ...readOnly
}).make({
  init: empty, update: empty,
  view: h => h.stack.prop("style", styles.stage).children(
    h.row.prop("style", styles.byline).children(
      h.label.prop("value", h.props.folio).prop("style", styles.caption),
      TravelStamp(h, { props: { mode: h.props.mode } })
    ),
    h.label.prop("value", h.props.stop).prop("style", styles.heading),
    h.label.prop("value", h.props.detail).prop("style", styles.prose)
  )
})

export const MarginNote = component({
  name: "MarginNote", props: Schema.Struct({ title: Schema.String, text: Schema.String }), ...readOnly
}).make({
  init: empty, update: empty,
  view: h => h.stack.prop("style", styles.marginNote).children(
    h.label.prop("value", h.props.title).prop("style", styles.marginHeading),
    h.label.prop("value", h.props.text).prop("style", styles.prose)
  )
})

const Kit = Schema.Struct({ map: Schema.Boolean, shell: Schema.Boolean })
const packingActions = { ChangedPacking: { item: Schema.Literals(["map", "shell"]), packed: Schema.Boolean } }
const PackingMessage = UiSchema.TaggedEnum(packingActions)
export const PackingCard = component({
  name: "PackingCard", props: Kit, model: EmptyModel, message: PackingMessage, events: PackingMessage
}).make({
  init: empty, update: ($, message) => $.emit(message),
  view: h => h.stack.prop("style", styles.notePanel).children(
    h.row.prop("style", styles.byline).children(
      h.label.prop("value", "Day pack").prop("style", styles.heading),
      h.label.prop("value", `${Number(h.props.map) + Number(h.props.shell)} of 2 packed`).prop("style", styles.badge)
    ),
    h.row.prop("style", styles.byline).children(
      h.checkbox.prop("title", "Paper map").prop("checked", h.props.map).prop("style", styles.noteAction)
        .on("change", packed => PackingMessage.ChangedPacking({ item: "map", packed })),
      h.checkbox.prop("title", "Rain shell").prop("checked", h.props.shell).prop("style", styles.noteAction)
        .on("change", packed => PackingMessage.ChangedPacking({ item: "shell", packed }))
    )
  )
})

const walk = {
  Easy: "Walk the valley floor beside the Dora di Ferret.",
  Steady: "Follow the trail to Rifugio Elena for lunch above the valley.",
  Brisk: "Climb to Rifugio Bonatti, then retrace the high trail."
}
const walkingPace = (value: number) => value < 1 / 3 ? "Easy" : value < 2 / 3 ? "Steady" : "Brisk"
const paceActions = { ChangedPace: { value: Schema.Number } }
const PaceMessage = UiSchema.TaggedEnum(paceActions)
export const PaceCard = component({
  name: "PaceCard", props: Schema.Struct({ value: Schema.Number }), model: EmptyModel, message: PaceMessage, events: PaceMessage
}).make({
  init: empty, update: ($, message) => $.emit(message),
  view: h => h.stack.prop("style", styles.paceCard).children(
    h.label.prop("value", "Pick a walk for Courmayeur").prop("style", styles.heading),
    h.row.prop("style", styles.byline).children(
      h.slider.prop("value", h.props.value).prop("accessibilityLabel", "Walking pace").prop("style", styles.plannerControl)
        .on("change", value => PaceMessage.ChangedPace({ value })),
      h.label.prop("value", `Pace: ${walkingPace(h.props.value)}`).prop("style", styles.prose)
    )
  )
})

const PlannerMessage = UiSchema.TaggedEnum({ ToggledPlanner: {}, ...packingActions, ...paceActions })
export const TripPlanner = component({
  name: "TripPlanner", model: Schema.Struct({ open: Schema.Boolean, kit: Kit, pace: Schema.Number }), message: PlannerMessage
}).make({
  init: () => ({ open: false, kit: { map: false, shell: false }, pace: 0.5 }),
  update: {
    ToggledPlanner: ({ model }) => ({ ...model, open: !model.open }),
    ChangedPacking: ({ model }, { item, packed }) => ({ ...model, kit: { ...model.kit, [item]: packed } }),
    ChangedPace: ({ model }, { value }) => ({ ...model, pace: value })
  },
  view: (h, model) => h.stack.prop("style", styles.planner).children(
    h.button.prop("title", model.open ? "Close trip planner" : "Trip planner").prop("style", styles.plannerControl)
      .on("press", PlannerMessage.ToggledPlanner()),
    model.open && h.stack.prop("style", styles.planner).children(
      GuideCover(h, { props: { title: "Coast to high passes", route: "Three stops from the Ligurian Sea to the Matterhorn." } }),
      PackingCard(h, { props: model.kit, onEmit: identity }),
      PaceCard(h, { props: { value: model.pace }, onEmit: identity }),
      RouteStage(h, { key: "levanto", props: { folio: "01   /   COAST", stop: "Levanto", mode: "Rail",
        detail: "Leave the bag in Levanto. Ride to Riomaggiore and take the slow train back after a swim." } }),
      RouteStage(h, { key: "courmayeur", props: { folio: "02   /   VALLEY", stop: "Courmayeur", mode: "Trail",
        detail: walk[walkingPace(model.pace)] } }),
      RouteStage(h, { key: "zermatt", props: { folio: "03   /   RIDGE", stop: "Zermatt", mode: "Rail",
        detail: "Break the journey in Milan. In Zermatt, save a clear morning for the Gornergrat railway." } }),
      MarginNote(h, { props: { title: "Pencilled in the margin", text: "Ask at the hut about snow on the high trail before leaving the valley." } })
    )
  )
})
