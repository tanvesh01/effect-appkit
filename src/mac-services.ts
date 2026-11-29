import * as Command from "@effect/ui/Command"
import { Effect, Schema, Stream } from "effect"
import { nativeCall, nativeStream } from "./services.js"

const decodeAppearance = Schema.decodeUnknownEffect(Schema.Literals(["light", "dark"]))
const decodeMotion = Schema.decodeUnknownEffect(Schema.Boolean)

/** Cold, scoped stream: the containing surface's initial light/dark appearance (once attached), then changes. */
export const effectiveAppearanceChanges = () => nativeStream("macEnvironment", "effectiveAppearance").pipe(
  Stream.mapEffect(value => decodeAppearance(value))
)

/** Cold, scoped stream: current Reduce Motion and subsequent changes. */
export const reduceMotionChanges = () => nativeStream("macEnvironment", "reduceMotion").pipe(
  Stream.mapEffect(value => decodeMotion(value))
)

/** A missing grant or a rejected native write fails with NativeServiceError. */
export const writeClipboardText = (text: string) => Effect.asVoid(nativeCall("clipboard", "writeText", text))

/** Supply the layer to the component and explicitly grant `.clipboardWrite()` on the native surface. */
export class WriteClipboardText extends Command.Service<WriteClipboardText>()("AppKit.WriteClipboardText", {
  args: { text: Schema.String }, success: Schema.Void, error: Schema.String
}) {
  static readonly layer = this.toLayer(({ text }) => writeClipboardText(text).pipe(Effect.mapError(error => error.message)))
}
