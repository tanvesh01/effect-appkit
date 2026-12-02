import { expect, test } from "bun:test"
import { $ } from "bun"
import { mkdtemp, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { nextStop } from "../../examples/travel-notebook/widget"

test("the build emits widget data, with the visible task rows and spoken titles in the same order", async () => {
  expect(await $`bun examples/travel-notebook/widget.ts`.json()).toEqual(nextStop)
  expect(nextStop.families.map(f => [f.id, f.upcoming.length - 1, f.accessibilityLimit])).toEqual([
    ["systemSmall", 2, 1], ["systemMedium", 3, 1]
  ])
  for (const family of nextStop.families) {
    for (const [n, card] of family.upcoming.entries()) {
      if (!("column" in card.root)) throw new Error("Expected a widget column")
      const [heading, ...content] = card.root.column.children
      if (!("row" in heading)) throw new Error("Expected a heading row")
      expect(heading.row.spacing).toBe(9)
      expect(heading.row.accentable).toBe(true)
      const mark = heading.row.children[0]
      if (!("vector" in mark)) throw new Error("Expected a vector dial")
      expect(mark.vector.drawing.size).toBe(family.id === "systemSmall" ? 16 : 22)
      expect(mark.vector.drawing.layers.map(l => l.shape)).toEqual(["ellipse", "ellipse", "sector", "polyline"])
      expect(mark.vector.percentSlot).toBe(n ? "progress" : undefined)
      expect(mark.vector.drawing.phase).toBe(n ? 0 : 1.09)
      const rows = content.flatMap(node => {
        if (!("row" in node) || !("vector" in node.row.children[0])) return []
        const [glyph, label] = node.row.children
        if (!("vector" in glyph) || !("text" in label)) throw new Error("Expected a checkbox and text")
        expect(node.row.spacing).toBe(12)
        expect(glyph.vector.drawing.size).toBe(16)
        expect(glyph.vector.drawing.phase).toBe(0)
        expect(glyph.vector.drawing.layers[0]).toMatchObject({ shape: "roundedRect", color: "primary", stroke: 1.35 / 16 })
        return [label.text]
      })
      const spoken = card.accessibilityLabel.filter(p => typeof p !== "string" && p.slot.startsWith("task"))
      expect(rows).toHaveLength(n)
      expect(rows.flatMap(row => row.value)).toEqual(spoken)
      for (const row of rows) expect(row.lineLimit).toBe(family.id === "systemSmall" ? 2 : 1)
    }
  }
})

test.skipIf(process.platform !== "darwin")("the native decoder binds the generated cards and accessibility text", async () => {
  const out = await mkdtemp(join(tmpdir(), "next-stop-"))
  try {
    const compiler = ["xcrun", "swiftc", "-target", `${(await $`uname -m`.text()).trim()}-apple-macos14.0`]
    for (const [module, sources] of [
      ["NotebookSync", ["Sources/NotebookSync/TripSnapshot.swift"]],
      ["EffectSnapshotUI", Array.from(new Bun.Glob("Sources/EffectSnapshotUI/*.swift").scanSync())]
    ] as const) {
      await $`${compiler} -parse-as-library -emit-library -static -module-name ${module} -emit-module -emit-module-path ${out}/${module}.swiftmodule ${sources} -o ${out}/lib${module}.a`
    }
    await $`${compiler} -I ${out} -L ${out} -lEffectSnapshotUI -lNotebookSync Apple/Shared/TripWidgetViews.swift Tests/notebook-widget/CheckSnapshot.swift -o ${out}/check`
    await $`bun examples/travel-notebook/widget.ts > ${out}/NextStopViews.json`
    await $`${out}/check ${out}/NextStopViews.json`
  } finally {
    await rm(out, { recursive: true, force: true })
  }
}, 120_000)
