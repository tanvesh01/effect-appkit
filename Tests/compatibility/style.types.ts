import { defineStyles, type Elements } from "effect-swiftui"

// Compiled by `bun run check`; recipes keep their narrow types for reuse.
function styleProps(h: Elements["Tags"]) {
  const styles = defineStyles({
    layout: { padding: 2, alignment: "leading" },
    heading: { textStyle: "title", foreground: "secondary" },
    action: { tint: { light: "#ABCDEF", dark: "#11111180" } }
  })
  const { layout } = styles
  h.stack.children(h.label.prop("style", styles.heading)).prop("style", layout)
  h.button.prop("style", styles.action)
  h.button.prop("fontWeight", "heavy").prop("italic", true)
  h.checkbox.prop("textCase", "uppercase").prop("bold", undefined)
  // @ts-expect-error Recipe names are inferred, not an open string index.
  h.label.prop("style", styles.headding)
  h.row.prop("style", { spacing: 3, alignment: "top" })
  h.symbolImage.prop("style", { clipped: {} })
  h.roundedRectangle.prop("style", { clipped: { antialiased: false } })
  // @ts-expect-error An optional clip can replace its native branch; a container may host a stateful editor.
  h.stack.prop("style", defineStyles({ crop: { clipped: {} } }).crop)
  h.slider.prop("style", { tint: { light: "#ABCDEF", dark: "#11111180" } })
  h.scroll.prop("style", undefined)
  // Every built-in takes the value modifiers, including through a recipe shared with a label.
  const dimmed = defineStyles({ dimmed: { opacity: 0.4, brightness: 0.1, saturation: 0 } }).dimmed
  h.label.prop("style", dimmed)
  h.textEditor.prop("style", dimmed)
  h.divider.prop("style", { ...dimmed, maxWidth: "fill" })
  h.label.prop("style", { minWidth: 10, idealWidth: 20, maxWidth: "fill", minHeight: 0, idealHeight: 4 })
  // @ts-expect-error Only maximum bounds can fill; a minimum or ideal is a finite size.
  h.row.prop("style", { minWidth: "fill" })
  h.slider.prop("style", { contrast: -1, grayscale: 0.5, blur: { radius: 2, opaque: true } })
  // aspectRatio: "fit" | "fill" are scaledToFit()/scaledToFill(); the object is aspectRatio(_:contentMode:).
  h.symbolImage.prop("style", { aspectRatio: "fit", width: 40, height: 40 })
  h.rectangle.prop("style", { aspectRatio: { ratio: 16 / 9, contentMode: "fill" } })
  // @ts-expect-error The content mode is required, as in Apple's declaration.
  h.rectangle.prop("style", { aspectRatio: { ratio: 2 } })
  // @ts-expect-error Adding or removing aspectRatio remounts the view, so editors and containers do not take it.
  h.textEditor.prop("style", { aspectRatio: "fit" })
  // @ts-expect-error Not on a stack either, including through a shared recipe.
  h.stack.prop("style", defineStyles({ square: { aspectRatio: { ratio: 1, contentMode: "fit" } } }).square)
  // layoutPriority is any finite Double, including negative values that shrink first.
  h.label.prop("style", { layoutPriority: -1 })
  // @ts-expect-error Priorities are numbers.
  h.row.prop("style", { layoutPriority: "high" })
  // fixedSize: true is View.fixedSize(); an object names both axes like fixedSize(horizontal:vertical:).
  h.label.prop("style", { fixedSize: true })
  h.label.prop("style", { fixedSize: { horizontal: true, vertical: false } })
  // @ts-expect-error Apple's two-axis form takes both arguments.
  h.label.prop("style", { fixedSize: { horizontal: true } })
  // Padding is still a number for every edge, or an object of named edges where a missing edge is 0.
  h.button.prop("style", { padding: 4 })
  h.label.prop("style", { padding: { top: 2, trailing: 8 } })
  // @ts-expect-error Edges are leading/trailing, not physical left/right.
  h.stack.prop("style", { padding: { left: 4 } })
  // Frame alignment is separate from a row's vertical child alignment and accepts corners.
  h.row.prop("style", { alignment: "bottom", minHeight: 40, frameAlignment: "topLeading" })
  // @ts-expect-error Frame alignment uses SwiftUI's built-in Alignment names, not left/right.
  h.button.prop("style", { width: 90, frameAlignment: "left" })
  // @ts-expect-error A blur needs its radius.
  h.label.prop("style", { blur: { opaque: true } })
  // @ts-expect-error Value modifiers take numbers, not strings.
  h.button.prop("style", { opacity: "50%" })
  // @ts-expect-error A row's cross-axis alignment is vertical.
  h.row.children().prop("style", layout)
  // @ts-expect-error Labels cannot consume layout-only keys, even in a shared recipe.
  h.label.prop("style", layout)
  // @ts-expect-error Labels, not text editors, style text.
  h.textEditor.prop("style", { textStyle: "headline" })
  // @ts-expect-error Buttons use native tint, not foreground.
  h.button.prop("style", { foreground: "accent" })
  // @ts-expect-error Explicit undefined is not a wire dimension.
  h.stack.prop("style", { padding: undefined })
  // @ts-expect-error Null does not mean “remove”.
  h.checkbox.prop("style", null)
}

// Excess keys must be rejected even when a valid sibling satisfies the wire type.
defineStyles({
  // @ts-expect-error Misspelled style property.
  panel: { padding: 4, padidng: 8 }
})
defineStyles({
  // @ts-expect-error Border has only width and color.
  panel: { border: { width: 1, color: "accent", radius: 3 } }
})
defineStyles({
  // @ts-expect-error Palettes have only light and dark, including inside borders.
  panel: { border: { width: 1, color: { light: "#FFFFFF", dark: "#000000", alpha: 1 } } }
})
defineStyles({
  // @ts-expect-error Unknown semantic role.
  title: { foreground: "muted" }
})
