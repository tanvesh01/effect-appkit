import "effect-swiftui/runtime"
import * as Command from "@effect/ui/Command"
import * as Component from "@effect/ui/Component"
import * as UiSchema from "@effect/ui/UiSchema"
import { component, start } from "effect-swiftui"
import * as Effect from "effect/Effect"
import * as Schema from "effect/Schema"

const Crash = Command.make("Crash", { args: { reason: Schema.String } }, ({ reason }) => Effect.die(new Error(reason)))
const Child = component({
  name: "Child",
  model: Schema.Null,
  message: Schema.Literal("Crash")
}).make({
  init: () => null,
  update: $ => $.run(Crash.make({ reason: "child command failed" })),
  view: h => h.button.prop("title", "Fail child").on("press", "Crash")
})

class Save extends Command.Service<Save>()("fixture/Save", { success: Schema.String, error: Schema.String }) {}
const Message = UiSchema.TaggedEnum({ Increment: {}, Save: {}, Notice: { text: Schema.String }, Crash: {} })
const Failures = component({
  name: "Failures",
  model: Schema.Struct({ count: Schema.Number, notice: Schema.String }),
  message: Message
}).make({
  init: () => ({ count: 0, notice: "Ready" }),
  update: {
    Increment: $ => $.evolve({ count: n => n + 1 }),
    Save: $ => $.run(Save.make().pipe(Command.match({
      onSuccess: text => Message.Notice({ text }),
      onFailure: reason => Message.Notice({ text: `Save failed: ${reason}` })
    }))),
    Notice: ($, { text }) => $.evolve({ notice: text }),
    Crash: $ => $.run(Crash.make({ reason: "root command failed" }))
  },
  view: (h, model) => h.stack.children(
    h.label.prop("value", model.notice),
    h.button.prop("title", `Count: ${model.count}`).on("press", Message.Increment()),
    h.button.prop("title", "Try save").on("press", Message.Save()),
    Child(h, { fallback: result => h.label.prop("value", result._tag === "Failure" ? "Child unavailable" : "Loading child") }),
    h.button.prop("title", "Fail root").on("press", Message.Crash())
  )
}).pipe(Component.provide(Save.toLayer(() => Effect.fail("offline"))))

start(Failures, {})
