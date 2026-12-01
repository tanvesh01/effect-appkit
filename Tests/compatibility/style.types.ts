import type { Elements, StyleWire } from "effect-swiftui"

// Compiled by `bun run check`; recipes keep their narrow types for reuse.
function styleProps(h: Elements["Tags"]) {
  const layout = { padding: 2, alignment: "leading" } satisfies StyleWire
  h.stack.children(h.label.prop("style", { textStyle: "title", foreground: "secondary" })).prop("style", layout)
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
