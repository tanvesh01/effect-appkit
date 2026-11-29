import "effect-appkit/runtime"
import { Command, Component, UiSchema, UiStruct } from "@effect/ui"
import { Duration, Effect, Schema } from "effect"
import { component, start } from "effect-appkit"

const UploadStatus = Schema.Literals(["Uploading", "Done", "Cancelled"])
const Upload = Schema.Struct({ id: Schema.Number, fileName: Schema.String, sizeMegabytes: Schema.Number, status: UploadStatus })
type Upload = typeof Upload.Type
const isUploading = (upload: Upload) => upload.status === "Uploading"
const withStatus = (id: number, status: Upload["status"]) => (uploads: ReadonlyArray<Upload>) =>
  uploads.map(upload => upload.id === id ? UiStruct.evolve(upload, { status }) : upload)

const UploadsMessage = UiSchema.TaggedEnum({
  ClickedStartUpload: {}, ClickedCancelUpload: { uploadId: Schema.Number }, ClickedCancelAllUploads: {},
  ClickedRestartUpload: { uploadId: Schema.Number }, CompletedUploadFile: { uploadId: Schema.Number }
})
const files = [
  { name: "vacation-photos.zip", sizeMegabytes: 48 },
  { name: "demo-recording.mp4", sizeMegabytes: 87 },
  { name: "quarterly-report.pdf", sizeMegabytes: 12 },
  { name: "design-assets.sketch", sizeMegabytes: 34 },
  { name: "database-backup.sql", sizeMegabytes: 61 }
]

class UploadFile extends Command.Service<UploadFile>()("uploads/UploadFile", {
  args: { uploadId: Schema.Number, sizeMegabytes: Schema.Number }, success: UploadsMessage,
  group: ["uploadId"], mode: "switch"
}) {
  // The upstream transfer is simulated: interruption cancels the sleeping command fiber.
  static readonly layer = this.toLayer(({ uploadId, sizeMegabytes }) =>
    Effect.sleep(Duration.millis(sizeMegabytes * 100)).pipe(Effect.as(UploadsMessage.CompletedUploadFile({ uploadId }))))
}

const UploadsDef = component({
  name: "Uploads", model: Schema.Struct({ uploadId: Schema.Number, uploads: Schema.Array(Upload) }), message: UploadsMessage
})

const UploadRow = UploadsDef.fragment((h, upload: Upload) => {
  const uploadId = upload.id
  return h.row.key(String(uploadId)).prop("padding", 8).prop("spacing", 14)
    .prop("accessibilityGroup", true).prop("accessibilityLabel", `Upload ${uploadId}`).children(
      h.image.prop("source", { symbol: "doc", description: "File" }).prop("size", { width: 22, height: 26 }),
      h.stack.prop("spacing", 3).children(
        h.label.prop("value", upload.fileName).prop("textStyle", { font: "headline" }),
        h.row.prop("spacing", 10).children(
          h.label.prop("value", `${upload.sizeMegabytes} MB`).prop("textStyle", { font: "caption", color: "secondary" }),
          h.label.prop("value", upload.status).prop("accessibilityIdentifier", `status-${uploadId}`)
            .prop("textStyle", { font: "caption", color: isUploading(upload) ? "accent" : "secondary" }))),
      upload.status === "Uploading" && h.button.prop("title", "Cancel").prop("controlStyle", "glass")
        .prop("size", { width: 74, height: 28 }).prop("accessibilityLabel", `Cancel upload ${uploadId}`)
        .on("press", UploadsMessage.ClickedCancelUpload({ uploadId })),
      upload.status === "Cancelled" && h.button.prop("title", "Restart").prop("controlStyle", "glass")
        .prop("size", { width: 74, height: 28 }).prop("accessibilityLabel", `Restart upload ${uploadId}`)
        .on("press", UploadsMessage.ClickedRestartUpload({ uploadId })))
})

export const Uploads = UploadsDef.make({
  init: () => ({ uploadId: 0, uploads: [] }),
  update: {
    ClickedStartUpload: $ => {
      const id = $.model.uploadId
      const file = files[id % files.length]
      const upload: Upload = { id, fileName: file.name, sizeMegabytes: file.sizeMegabytes, status: "Uploading" }
      return $.set({ uploadId: id + 1, uploads: [...$.model.uploads, upload] })
        .run(UploadFile.make({ uploadId: id, sizeMegabytes: file.sizeMegabytes }))
    },
    ClickedCancelUpload: ($, { uploadId }) => $.model.uploads.some(upload => upload.id === uploadId && isUploading(upload))
      ? $.evolve({ uploads: withStatus(uploadId, "Cancelled") }).run(Command.interrupt(UploadFile, { uploadId }))
      : $.model,
    ClickedCancelAllUploads: $ => $.evolve({
      uploads: uploads => uploads.map(upload => isUploading(upload) ? UiStruct.evolve(upload, { status: "Cancelled" }) : upload)
    }).run(Command.interrupt(UploadFile)),
    ClickedRestartUpload: ($, { uploadId }) => {
      const upload = $.model.uploads.find(upload => upload.id === uploadId && upload.status === "Cancelled")
      return upload === undefined ? $.model : $.evolve({ uploads: withStatus(uploadId, "Uploading") })
        .run(UploadFile.make({ uploadId, sizeMegabytes: upload.sizeMegabytes }))
    },
    CompletedUploadFile: ($, { uploadId }) => $.evolve({ uploads: withStatus(uploadId, "Done") })
  },
  view: (h, { uploads }) => h.desktop.prop("title", "Effect UI Interrupting Commands Example").children(
    h.stack.prop("alignment", "fill").prop("padding", 24).prop("spacing", 20).children(
      h.row.prop("spacing", 10).prop("size", { height: 48 }).children(
        h.stack.prop("spacing", 4).children(
          h.label.prop("value", "TRANSFER MANAGER").prop("textStyle", { font: "eyebrow", color: "accent" }),
          h.label.prop("value", "File Uploads").prop("textStyle", { font: "title" })),
        uploads.some(isUploading) && h.button.prop("title", "Cancel all").prop("controlStyle", "glass")
          .prop("size", { width: 86, height: 32 }).on("press", UploadsMessage.ClickedCancelAllUploads()),
        h.button.prop("title", "Upload a file").prop("controlStyle", "glassProminent")
          .prop("size", { width: 116, height: 32 }).on("press", UploadsMessage.ClickedStartUpload())),
      uploads.length === 0
        ? h.row.children(h.stack.prop("alignment", "center").prop("spacing", 8).children(
          h.image.prop("source", { symbol: "tray.and.arrow.up", description: "Upload queue" }).prop("size", { width: 42, height: 42 }),
          h.label.prop("value", "No transfers yet").prop("textStyle", { font: "headline" }),
          h.label.prop("value", "Upload a file to see its size and transfer status.").prop("textStyle", { color: "secondary" })))
        : h.scroll.prop("size", { minHeight: 96 }).children(...uploads.map(upload => UploadRow(h, upload)))))
}).pipe(Component.provide(UploadFile.layer))

start(Uploads, {})
