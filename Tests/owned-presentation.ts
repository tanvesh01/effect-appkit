import "effect-appkit/runtime"
import * as Command from "@effect/ui/Command"
import * as UiSchema from "@effect/ui/UiSchema"
import * as Schema from "effect/Schema"
import { Blur, Focus, Measure, ScrollIntoView, component, ref, start } from "effect-appkit"

const Second = ref("second")
const M = UiSchema.TaggedEnum({
  Open: {}, Close: {}, Dismiss: {}, Focus: {}, Blur: {}, Reveal: {}, Measure: {},
  Focused: { active: Schema.Boolean }, Selection: { start: Schema.Int, end: Schema.Int }, Result: { text: Schema.String }
})
const focusSecond = () => Command.map(Focus.make({ ref: Second }), ok => M.Result({ text: `focus:${ok}` }))
const Editor = component({
  name: "OwnedPresentation", props: Schema.Struct({ kind: Schema.String, acceptDismiss: Schema.Boolean }),
  model: Schema.Struct({ open: Schema.Boolean, dismissals: Schema.Int, result: Schema.String, focused: Schema.Boolean, range: Schema.String }), message: M
}).make({
  init: () => ({ open: false, dismissals: 0, result: "ready", focused: false, range: "" }),
  update: {
    Open: $ => $.evolve({ open: true }).run(focusSecond()),
    Close: $ => $.evolve({ open: false }),
    Dismiss: $ => $.evolve({ open: !$.props.acceptDismiss, dismissals: n => n + 1 }),
    Focus: $ => $.run(focusSecond()),
    Blur: $ => $.run(Command.map(Blur.make({ ref: Second }), ok => M.Result({ text: `blur:${ok}` }))),
    Reveal: $ => $.run(Command.map(ScrollIntoView.make({ ref: Second }), ok => M.Result({ text: `scroll:${ok}` }))),
    Measure: $ => $.run(Command.map(Measure.make({ ref: Second }), rect => M.Result({ text: JSON.stringify(rect) }))),
    Focused: ($, { active }) => $.evolve({ focused: active }),
    Selection: ($, { start, end }) => $.evolve({ range: `${start}:${end}` }),
    Result: ($, { text }) => $.evolve({ result: text })
  },
  view: (h, model) => h.desktop.prop("toolbar", [{ id: "edit", title: "Edit" }]).on("action", M.Open()).children(
    h.textField.attr("data-testid", "prior").prop("value", "Original responder"),
    (h.props.kind === "sheet" ? h.sheet : h.popover).prop("title", "Editor").prop("presented", model.open).on("dismiss", M.Dismiss()).children(
      h.scroll.prop("size", { width: 260, height: 100 }).children(
        h.textField.attr("data-testid", "first").prop("value", "First").prop("tabOrder", 2),
        h.textField.ref(Second).attr("data-testid", "second").prop("value", "a🌍bc").prop("tabOrder", 1)
          .on("focusChange", active => M.Focused({ active })).on("selectionChange", range => M.Selection(range)),
        h.textField.attr("data-testid", "third").prop("value", "Third").prop("tabOrder", 3),
        Array.from({ length: 16 }, (_, i) => h.label.key(String(i)).prop("value", `Line ${i}`))
      ),
      h.button.prop("title", "Save").on("press", M.Close())
    ),
    h.row.children(h.button.prop("title", "Focus").on("press", M.Focus()), h.button.prop("title", "Blur").on("press", M.Blur()),
      h.button.prop("title", "Reveal").on("press", M.Reveal()), h.button.prop("title", "Measure").on("press", M.Measure())),
    h.label.attr("data-testid", "state").prop("value", `${model.open}:${model.dismissals}:${model.focused}`),
    h.label.attr("data-testid", "range").prop("value", model.range),
    h.label.attr("data-testid", "result").prop("value", model.result)
  )
})

start(Editor, { kind: "sheet", acceptDismiss: true })
