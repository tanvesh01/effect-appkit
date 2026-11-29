import "effect-appkit/runtime"
import { Command, Component, Subscription, UiSchema } from "@effect/ui"
import { Schema, Stream } from "effect"
import { component, start } from "effect-appkit"
import { effectiveAppearanceChanges, reduceMotionChanges, WriteClipboardText } from "effect-appkit/services"

const M = UiSchema.TaggedEnum({
  Appearance: { value: Schema.String }, Motion: { value: Schema.Boolean }, Toggle: {},
  Copy: {}, CopyResult: { status: Schema.String }
})
const Fixture = component({
  name: "MacServicesFixture", message: M, model: Schema.Struct({
    title: Schema.String, scheme: Schema.String, schemes: Schema.Number, reduced: Schema.Boolean,
    motions: Schema.Number, watching: Schema.Boolean, status: Schema.String
  })
}).make({
  init: () => ({ title: "Café 🗒️\n雪", scheme: "pending", schemes: 0, reduced: false, motions: 0, watching: true, status: "idle" }),
  update: {
    Appearance: ({ model }, { value }) => ({ ...model, scheme: value, schemes: model.schemes + 1 }),
    Motion: ({ model }, { value }) => ({ ...model, reduced: value, motions: model.motions + 1 }),
    Toggle: ({ model }) => ({ ...model, watching: !model.watching }),
    Copy: $ => $.run(WriteClipboardText.make({ text: $.model.title }).pipe(Command.match({
      onSuccess: () => M.CopyResult({ status: "copied" }), onFailure: status => M.CopyResult({ status })
    }))),
    CopyResult: ($, { status }) => $.evolve({ status })
  },
  subscriptions: ({ model }) => model.watching ? [
    Subscription.make("appearance", effectiveAppearanceChanges().pipe(Stream.map(value => M.Appearance({ value })), Stream.orDie)),
    Subscription.make("motion", reduceMotionChanges().pipe(Stream.map(value => M.Motion({ value })), Stream.orDie))
  ] : [],
  view: (h, model) => h.stack.children(
    h.label.attr("data-testid", "scheme").prop("value", `${model.scheme}:${model.schemes}`),
    h.label.attr("data-testid", "motion").prop("value", `${model.reduced}:${model.motions}`),
    h.label.attr("data-testid", "watching").prop("value", model.watching ? "on" : "off"),
    h.button.prop("title", "Toggle subscriptions").on("press", M.Toggle()),
    h.textField.attr("data-testid", "selection").prop("value", "selected field text"),
    h.menuButton.attr("data-testid", "actions").prop("title", "Document").prop("items", [{ id: "copy", title: "Copy Document Title" }])
      .on("action", id => id === "copy" ? M.Copy() : undefined),
    h.label.attr("data-testid", "copyStatus").prop("value", model.status)
  )
})
start(Component.provide(Fixture, WriteClipboardText.layer), {})
