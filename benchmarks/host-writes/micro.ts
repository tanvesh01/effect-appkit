import { makeHost, type Bridge } from "effect-swiftui"

const g = globalThis as typeof globalThis & Bridge & { hostBatch(work: string, count: number): void }
const host = makeHost(g)
const label = host.createElement("label"), slider = host.createElement("slider"), checkbox = host.createElement("checkbox")
const row = host.createElement("custom:Record")
const records = [{ id: "rail", title: "Train to Zürich", done: false }, { id: "rail", title: "Train to Zürich", done: true }]
host.setProp(row, "props", records[0])
for (const node of [label, slider, checkbox, row]) host.insertBefore(g.__suRoot, node, undefined)

g.hostBatch = (work, count) => {
  // Select the operation outside the loop. The changed workloads alternate two distinct values.
  switch (work) {
    case "label-same": for (let i = 0; i < count; i++) host.setProp(label, "value", "Ready"); break
    case "label-change": for (let i = 0; i < count; i++) host.setProp(label, "value", i & 1 ? "Done" : "Ready"); break
    case "slider-same": for (let i = 0; i < count; i++) host.setProp(slider, "value", 0.5); break
    case "slider-change": for (let i = 0; i < count; i++) host.setProp(slider, "value", i & 1 ? 1 : 0); break
    case "checkbox-same": for (let i = 0; i < count; i++) host.setProp(checkbox, "checked", false); break
    case "checkbox-change": for (let i = 0; i < count; i++) host.setProp(checkbox, "checked", !!(i & 1)); break
    case "props-same": for (let i = 0; i < count; i++) host.setProp(row, "props", records[0]); break
    case "props-change": for (let i = 0; i < count; i++) host.setProp(row, "props", records[i & 1]); break
    default: throw new Error(work)
  }
}
