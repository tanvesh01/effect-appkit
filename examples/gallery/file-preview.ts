import "effect-appkit/runtime"
import { component, start } from "effect-appkit"
import { pickUserFile, readUserFile } from "effect-appkit/services"
import { Command, UiSchema } from "@effect/ui"
import { Effect, Schema, Stream } from "effect"

const File = Schema.Struct({ token: Schema.String, name: Schema.String })
const named = { name: Schema.String }
const complete = { ...named, lines: Schema.Number, head: Schema.String }
const Preview = UiSchema.TaggedEnum({ NoFile: {}, Reading: named, Read: complete, Cancelled: named, Failed: named })
const Message = UiSchema.TaggedEnum({
  Choose: {}, Picked: { file: Schema.NullOr(File) }, Cancel: {}, Completed: complete, Failed: named
})
const Pick = Command.make("filePreview/Pick", { mode: "switch" }, () => pickUserFile().pipe(Effect.match({
  onSuccess: file => Message.Picked({ file }), onFailure: () => Message.Failed({ name: "the selected file" })
})))

const Read = Command.make("filePreview/Read", { args: File, mode: "switch" }, file => {
  let lines = 1, remaining = 64 * 1024, head = "", truncated = false
  const decoder = new TextDecoder()
  return readUserFile(file).pipe(
    Stream.runForEach(chunk => Effect.sync(() => {
      let end = lines <= 10 ? chunk.length : 0
      for (let i = chunk.indexOf(10); i !== -1; i = chunk.indexOf(10, i + 1)) {
        if (lines === 10) end = i
        lines++
      }
      const take = Math.min(end, remaining)
      if (take) head += decoder.decode(chunk.subarray(0, take), { stream: true })
      remaining -= take
      if (end > take) truncated = true
    })),
    Effect.match({
      onFailure: () => Message.Failed({ name: file.name }),
      onSuccess: () => Message.Completed({ name: file.name, lines,
        head: head + (truncated ? "\n[Preview truncated at 64 KiB]" : decoder.decode()) })
    }))
})

const FilePreview = component({ name: "FilePreview", model: Preview, message: Message }).make({
  init: () => Preview.NoFile(),
  update: {
    Choose: $ => $.run(Pick.make()),
    Picked: ($, { file }) => file ? $.set(Preview.Reading({ name: file.name })).run(Read.make(file)) : $.model,
    Cancel: $ => $.model._tag === "Reading"
      ? $.set(Preview.Cancelled({ name: $.model.name })).run(Command.interrupt(Read)) : $.model,
    Completed: (_, { name, lines, head }) => Preview.Read({ name, lines, head }),
    Failed: (_, { name }) => Preview.Failed({ name })
  },
  view: (h, preview) => {
    const heading = h.label.prop("textStyle", { font: "headline" })
    const caption = h.label.prop("textStyle", { font: "caption", color: "secondary" })
    const status = Preview.match(preview, {
      NoFile: () => h.label.prop("value", "Choose a text file to preview it.").prop("textStyle", { color: "secondary" }),
      Reading: ({ name }) => h.row.prop("spacing", 12).children(
        heading.prop("value", `Reading ${name}…`), h.button.prop("title", "Cancel").prop("controlStyle", "glass")
          .prop("size", { width: 74, height: 28 }).on("press", Message.Cancel())),
      Cancelled: ({ name }) => h.label.prop("value", `Cancelled reading ${name}.`).prop("textStyle", { color: "secondary" }),
      Failed: ({ name }) => h.label.prop("value", `Couldn't read ${name}.`).prop("textStyle", { color: "red" }),
      Read: ({ name, lines, head }) => h.stack.prop("alignment", "fill").prop("spacing", 12).children(
        heading.prop("value", `${name}: ${lines} lines`),
        h.label.prop("textStyle", { font: "monospaced", wrap: true }).prop("value", head))
    })
    return h.desktop.prop("title", "File Preview").children(
      h.stack.prop("alignment", "fill").prop("padding", 24).prop("spacing", 20).children(
        h.stack.prop("spacing", 4).prop("size", { height: 48 }).children(
          h.label.prop("value", "LOCAL FILES").prop("textStyle", { font: "eyebrow", color: "accent" }),
          h.label.prop("textStyle", { font: "title" }).prop("value", "File Preview")),
        h.glass.prop("size", { height: 78 }).children(
          h.inputArea.prop("label", "Drop a file to preview").on("fileDrop", file => Message.Picked({ file })).children(
            h.row.prop("padding", 12).prop("spacing", 14).children(
              h.image.prop("source", { symbol: "doc.badge.arrow.up", description: "File import" }).prop("size", { width: 28, height: 30 }),
              h.stack.prop("spacing", 4).children(heading.prop("value", "Drop a file here"), caption.prop("value", "UTF-8 text, logs, Markdown or source code")),
              h.button.prop("title", "Choose a file").prop("controlStyle", "glassProminent").prop("size", { width: 118, height: 32 })
                .prop("keyboardShortcut", { key: "o", modifiers: ["command"] }).on("press", Message.Choose())))),
        h.label.prop("value", "PREVIEW  /  FIRST 10 LINES").prop("textStyle", { font: "eyebrow", color: "secondary" }),
        h.scroll.prop("size", { minHeight: 64 }).children(status)))
  }
})

start(FilePreview, {})
