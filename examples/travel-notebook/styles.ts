import type { StyleWire } from "effect-swiftui"

const notePaper = { light: "#EDF4F1", dark: "#243734" }
const ink = { light: "#24564D", dark: "#B4DFD0" }
const rule = { light: "#B9D1C8", dark: "#426057" }
const wash = { light: "#DCECE5", dark: "#334B43" }

export const styles = {
  noteShelf: { spacing: 10, alignment: "top" },
  notePanel: { spacing: 5, alignment: "leading", padding: 8, fill: notePaper, cornerRadius: 10, border: { color: rule, width: 1 } },
  noteAction: { tint: ink },
  heading: { textStyle: "headline", foreground: "primary" },
  title: { textStyle: "title", foreground: "primary" },
  caption: { textStyle: "caption", foreground: "secondary" },
  badge: { textStyle: "caption", foreground: ink, fill: wash, padding: 3, cornerRadius: 5 },
  sidebar: { spacing: 0, alignment: "leading" },
  sidebarList: { spacing: 1, padding: 8, alignment: "leading" },
  sidebarSelected: { fill: wash, cornerRadius: 6 },
  sectionLabel: { textStyle: "caption", foreground: "secondary", padding: 6 },
  sectionName: { textStyle: "body", foreground: "primary" },
  queue: { spacing: 18, padding: 12, alignment: "leading" },
  checklist: { spacing: 0, alignment: "leading" },
  article: { spacing: 28, alignment: "leading" },
  passage: { spacing: 12, alignment: "leading" },
  byline: { spacing: 6, alignment: "center" },
  details: { spacing: 6, padding: 14, alignment: "leading" },
  prose: { foreground: "primary" }
} as const satisfies Record<string, StyleWire>
