import { expect, test } from "bun:test"
import { makeHost, type Elements, type NativeNode } from "effect-swiftui"

function contract(h: Elements["Tags"]) {
  // @ts-expect-error Row IDs survive filtering and sorting. They are not numeric offsets.
  h.table.prop("rows", [{ id: 0, cells: { name: "North" } }])
  // @ts-expect-error A column has a stable key distinct from its displayed title.
  h.table.prop("columns", [{ title: "Name" }])
  // @ts-expect-error Structural rows are not boxes.
  h.gridRow.children(h.label).prop("style", { padding: 4 })
  // @ts-expect-error A table, not a grid, owns sort proposals.
  h.grid.on("sort", () => undefined)
}
void contract

test("table rejects ambiguous identities before writing and clears independent props", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: string[] = []
  const host = makeHost({ __suRoot: handle(), __suCreate: handle, __suInsert() {}, __suRemove() {}, __suListen() {},
    __suSet: (_, key, value) => writes.push(`${key}:${value}`) })
  const table = host.createElement("table")
  const row = { id: "r1", cells: { name: "North" } }
  for (const rows of [[row, row], [{ ...row, id: "e\u0301" }], [{ ...row, cells: { name: 12 } }]]) {
    expect(() => host.setProp(table, "rows", rows)).toThrow(TypeError)
  }
  expect(() => host.setProp(table, "columns", [{ id: "x", title: "A" }, { id: "x", title: "B" }])).toThrow(TypeError)
  expect(() => host.setProp(table, "sort", { column: "name", ascending: 1 })).toThrow(TypeError)
  for (const key of ["columns", "rows", "selection", "sort"]) host.setProp(table, key, undefined)
  expect(writes).toEqual(["columns:[]", "rows:[]", "selection:", "sort:"])
})
