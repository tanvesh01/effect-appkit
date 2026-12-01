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
  // @ts-expect-error Recipe names are inferred, not an open string index.
  h.label.prop("style", styles.headding)
  h.row.prop("style", { spacing: 3, alignment: "top" })
  h.slider.prop("style", { tint: { light: "#ABCDEF", dark: "#11111180" } })
  h.scroll.prop("style", undefined)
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
