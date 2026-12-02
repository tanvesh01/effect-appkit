import { defineStyles } from "effect-swiftui"

const notePaper = { light: "#EDF4F1", dark: "#243734" }
const ink = { light: "#24564D", dark: "#B4DFD0" }
const rule = { light: "#B9D1C8", dark: "#426057" }
const wash = { light: "#DCECE5", dark: "#334B43" }
const blueInk = { light: "#244E72", dark: "#C4DFF6" }
const blueWash = { light: "#E0ECF6", dark: "#2B4156" }
const ochreInk = { light: "#654719", dark: "#F2D9A7" }
const ochrePaper = { light: "#F8EED7", dark: "#443927" }
const cover = { light: "#254858", dark: "#BBD9DF" }
const coverInk = { light: "#F3FBFB", dark: "#183643" }

export const styles = defineStyles({
  panes: { spacing: 0, maxWidth: "fill", maxHeight: "fill", alignment: "top", fill: { light: "#FFFFFF38", dark: "#18181838" } },
  sidebarPane: { padding: { top: 52 }, fill: { light: "#FFFFFF38", dark: "#18181838" } },
  queuePane: { spacing: 0, alignment: "center", maxHeight: "fill", maxWidth: "fill" },
  queueHeader: { height: 52, spacing: 6, padding: { leading: 25, trailing: 12 } },
  readerHeader: { height: 52, spacing: 8, padding: { leading: 10, trailing: 10 } },
  readerPane: { spacing: 0, maxWidth: "fill", maxHeight: "fill", fill: { light: "#FFFFFF", dark: "#1D1D1F" }, cornerRadius: 16 },
  emptyState: { spacing: 8, alignment: "center", maxWidth: "fill", maxHeight: "fill" },
  connection: { foreground: "secondary", padding: 6 },
  sectionRow: { spacing: 7, height: 29, padding: { leading: 8, trailing: 8 } },
  search: { spacing: 6, padding: 7, fill: { light: "#0000000C", dark: "#FFFFFF0C" }, cornerRadius: 7 },
  noteShelf: { spacing: 10, alignment: "top", padding: { leading: 12, trailing: 12, top: 8, bottom: 8 } },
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
  article: { spacing: 28, alignment: "leading", padding: { top: 26, bottom: 50 }, maxWidth: "fill", frameAlignment: "leading" },
  passage: { spacing: 12, alignment: "leading" },
  byline: { spacing: 6, alignment: "center" },
  details: { spacing: 6, padding: 14, alignment: "leading" },
  prose: { foreground: "primary" },
  planner: { alignment: "leading", spacing: 10 },
  plannerControl: { tint: blueInk },
  cover: { padding: 14, spacing: 5, alignment: "leading", fill: cover, cornerRadius: 10 },
  coverKicker: { textStyle: "caption", foreground: coverInk },
  coverTitle: { textStyle: "title", foreground: coverInk },
  coverRoute: { textStyle: "subheadline", foreground: coverInk },
  paceCard: { padding: 10, spacing: 6, alignment: "leading", fill: blueWash, cornerRadius: 8 },
  railStamp: { padding: 4, cornerRadius: 4, textStyle: "caption", foreground: blueInk, fill: blueWash },
  trailStamp: { padding: 4, cornerRadius: 4, textStyle: "caption", foreground: ink, fill: wash },
  stage: { spacing: 5, padding: 10, alignment: "leading", border: { color: rule, width: 1 }, cornerRadius: 8 },
  marginNote: { spacing: 4, padding: 10, alignment: "leading", cornerRadius: 5, fill: ochrePaper },
  marginHeading: { textStyle: "subheadline", foreground: ochreInk }
})
