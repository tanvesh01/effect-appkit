import "effect-appkit/runtime"
import * as Command from "@effect/ui/Command"
import * as UiSchema from "@effect/ui/UiSchema"
import { Focus, component, ref, start } from "effect-appkit"
import * as Redacted from "effect/Redacted"
import * as Schema from "effect/Schema"

const notes = ref("notes")
const Secret = Schema.RedactedFromValue(Schema.String)
const Message = UiSchema.TaggedEnum({
  Name: { value: Schema.String, composing: Schema.Boolean }, Search: { value: Schema.String },
  Secret: { value: Secret }, Notes: { value: Schema.String },
  Focus: { active: Schema.Boolean }, Selection: { start: Schema.Int, end: Schema.Int },
  Lock: { locked: Schema.Boolean }, Save: {}, Cancel: {}, EditNotes: {}, NotesFocus: { ok: Schema.Boolean }
})
const initial = { name: "Ada", search: "", secret: Redacted.make(""), notes: "", locked: false, active: false, start: 0, end: 0, status: "Ready" }
const initialNameSelection = { start: 0, end: initial.name.length }
const Form = component({
  name: "ContactForm",
  model: Schema.Struct({ name: Schema.String, search: Schema.String, secret: Secret, notes: Schema.String,
    locked: Schema.Boolean, active: Schema.Boolean, start: Schema.Int, end: Schema.Int, status: Schema.String }),
  message: Message
}).make({
  init: () => initial,
  update: {
    Name: ({ model }, { value, composing }) => composing ? { ...model, status: "Composing" } :
      /[!\s]/u.test(value) ? { ...model, status: "Name cannot contain spaces or !" } : { ...model, name: value, status: "Editing" },
    Search: ({ model }, { value }) => ({ ...model, search: value }),
    Secret: ({ model }, { value }) => ({ ...model, secret: value }),
    Notes: ({ model }, { value }) => ({ ...model, notes: value }),
    Focus: ({ model }, { active }) => ({ ...model, active }),
    Selection: ({ model }, { start, end }) => ({ ...model, start, end }),
    Lock: ({ model }, { locked }) => ({ ...model, locked }),
    EditNotes: $ => $.run(Command.map(Focus.make({ ref: notes }), ok => Message.NotesFocus({ ok }))),
    NotesFocus: ({ model }, { ok }) => ({ ...model, status: ok ? "Editing notes" : "Notes unavailable" }),
    Save: ({ model }) => ({ ...model, status: `Saved ${model.name}` }),
    Cancel: ({ model }) => ({ ...model, ...initial, active: model.active, status: "Cancelled" })
  },
  view: (h, m) => h.stack.prop("accessibilityGroup", true).prop("accessibilityLabel", "Contact details").children(
    h.textField.prop("accessibilityIdentifier", "name").prop("accessibilityLabel", "Contact name")
      .prop("accessibilityHelp", "Enter a name without spaces or exclamation marks.").prop("placeholder", "Contact name")
      .prop("value", m.name).prop("focused", true).prop("tabOrder", 1).prop("readOnly", m.locked)
      .prop("selection", initialNameSelection)
      .on("edit", ({ value, composing }) => Message.Name({ value, composing }))
      .on("focusChange", active => Message.Focus({ active })).on("selectionChange", range => Message.Selection(range))
      .on("submit", Message.Save()),
    h.searchField.prop("accessibilityIdentifier", "search").prop("accessibilityLabel", "Find a contact")
      .prop("placeholder", "Find a contact").prop("tabOrder", 3).prop("value", m.search).prop("disabled", m.locked)
      .on("edit", ({ value }) => Message.Search({ value })),
    h.secureField.prop("accessibilityIdentifier", "code").prop("accessibilityLabel", "Access code")
      .prop("placeholder", "Access code").prop("tabOrder", 2).prop("value", Redacted.value(m.secret))
      .on("edit", ({ value }) => Message.Secret({ value: Redacted.make(value) })),
    h.textArea.ref(notes).prop("accessibilityIdentifier", "notes").prop("accessibilityLabel", "Notes")
      .prop("placeholder", "Notes").prop("value", m.notes).prop("readOnly", m.locked)
      .on("edit", ({ value }) => Message.Notes({ value })).on("submit", Message.Save()),
    h.checkbox.prop("title", "Lock name, search and notes").prop("checked", m.locked)
      .on("change", locked => Message.Lock({ locked })),
    h.row.children(h.button.prop("title", "Save").on("press", Message.Save()),
      h.button.prop("title", "Edit notes").on("press", Message.EditNotes()),
      h.button.prop("title", "Reset").prop("keyboardShortcut", { key: "escape" }).on("press", Message.Cancel())),
    h.label.prop("accessibilityIdentifier", "status").prop("value", m.status),
    h.label.prop("accessibilityIdentifier", "selection").prop("value", m.active ? `Name selection ${m.start}–${m.end}` : "Name not focused")
  )
})

start(Form, {})
