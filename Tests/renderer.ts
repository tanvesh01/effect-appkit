import "effect-appkit/runtime"
import * as Command from "@effect/ui/Command"
import * as Component from "@effect/ui/Component"
import * as Head from "@effect/ui/Head"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Cause from "effect/Cause"
import * as Effect from "effect/Effect"
import * as Schema from "effect/Schema"
import { Blur, Focus, Measure, ScrollIntoView, component, defineNativeContainer, defineNativeView, ref, start } from "effect-appkit"

const Shell = defineNativeContainer<string>("ScrollShell")
const Badge = defineNativeView<string>("Badge")
const Target = ref("target")
const M = UiSchema.TaggedEnum({ Count: {}, Focus: {}, Blur: {}, Measure: {}, Reveal: {}, Result: { text: Schema.String } })
const Page = component({
  name: "Page", props: Schema.Struct({ name: Schema.String }),
  model: Schema.Struct({ n: Schema.Number, result: Schema.String }), message: M
}).make({
  init: () => ({ n: 0, result: "ready" }),
  update: {
    Count: $ => $.evolve({ n: n => n + 1 }).viewTransition(["count"]),
    Focus: $ => $.run(Command.map(Focus.make({ ref: Target }), ok => M.Result({ text: `focus:${ok}` }))),
    Blur: $ => $.run(Command.map(Blur.make({ ref: Target }), ok => M.Result({ text: `blur:${ok}` }))),
    Reveal: $ => $.run(Command.map(ScrollIntoView.make({ ref: Target }), ok => M.Result({ text: `scroll:${ok}` }))),
    Measure: $ => $.run(Command.map(Measure.make({ ref: Target }), rect => M.Result({ text: JSON.stringify(rect) }))),
    Result: ($, { text }) => $.evolve({ result: text })
  },
  view: (h, model) => h.stack.children(
    Shell(h, `${h.props.name}:${model.n}`).attr("data-testid", "shell").children(
      Array.from({ length: 18 }, (_, i) => h.label.key(String(i)).prop("value", `Row ${i}`)),
      h.button.ref(Target).attr("data-testid", "target").attr("accessibilityIdentifier", "count")
        .attr("toolTip", model.n ? undefined : "Increment").prop("title", `${h.props.name}:${model.n}`).on("press", M.Count())
    ),
    Badge(`${h.props.name}:${model.n}`),
    h.row.children(h.button.prop("title", "Focus").on("press", M.Focus()), h.button.prop("title", "Blur").on("press", M.Blur()),
      h.button.prop("title", "Measure").on("press", M.Measure()), h.button.prop("title", "Reveal").on("press", M.Reveal())),
    h.label.attr("data-testid", "result").prop("value", model.result)
  )
})

let resolvePage: (() => void) | undefined
const LazyPage = Component.lazy("LazyPage", () => new Promise<typeof Page>(resolve => { resolvePage = () => resolve(Page) }))
const Load = UiSchema.TaggedEnum({ Load: {} })
const Started = UiSchema.TaggedEnum({ Started: {} })
let starts = 0
const LoadModule = Command.make("Tabs.loadModule", {}, () => Effect.sync(() => { resolvePage?.(); return Component.noop }))
const Root = component({
  name: "Tabs", props: Schema.Struct({ tab: Schema.String }), model: Schema.Struct({}), message: Load, events: Started
}).make({
  init: $ => $.set({}).emit(Started.Started()),
  update: { Load: $ => $.run(LoadModule.make({})) },
  head: ({ props }) => [Head.title(`Tab: ${props.tab}`)],
  view: h => {
    const { tab } = h.props
    if (tab === "attr") return h.label.attr("style", "color: red")
    if (tab === "event") return h.el("button").on("click", Load.Load())
    if (tab === "cancel" || tab === "always") return h.button.on("press", Load.Load(), { preventDefault: tab === "always" ? "always" : true })
    return h.stack.children(
      h.label.prop("value", `Mounts: ${starts}`), h.button.prop("title", "Load module").on("press", Load.Load()),
      h.keepAlive(({ props }) => props.tab !== "drop", s => tab === "live"
        ? Page(s, { key: "one", props: { name: "Live" } })
        : tab === "lazy" ? LazyPage(s, { key: "two", props: { name: "Lazy" }, fallback: () => Badge("Loading") }) : undefined)
    )
  }
})

start(Root, Effect.delay(Effect.succeed({ tab: "initial" }), "5 millis"), {
  key: "editor", query: { idleTimeToLive: "1 second" }, onEmit: () => { starts++ },
  fallback: (failure, h) => h.label.prop("value", Cause.pretty(failure.cause))
})
