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

test("a row distinguishes hover boundaries, context actions and file drops", () => {
  const handle = (): NativeNode => Object.create(null)
  let send: ((payload: unknown) => void) | null = null
  const host = makeHost({ __suRoot: handle(), __suCreate: handle, __suInsert() {}, __suRemove() {}, __suSet() {},
    __suListen: (_, callback) => { send = callback } })
  const row = host.createElement("row"), events: unknown[] = []
  host.setEvents(row, { mouseenter() {}, mouseleave() {}, contextAction() {}, drop() {} },
    (event, _, value) => { events.push([event, value]); return true }, {})
  const files = [{ name: "a.txt", url: "file:///a.txt" }]
  for (const payload of [true, "false", files, false]) send!(payload)
  expect(events).toEqual([["mouseenter", undefined], ["contextAction", "false"], ["drop", files], ["mouseleave", undefined]])
  const action = { id: "pin", title: "Pin" }
  expect(() => host.setProp(row, "contextMenu", [action, action])).toThrow(TypeError)
})

test("layout values are scoped, validated and clearable before the native write", () => {
  const handle = (): NativeNode => Object.create(null), writes: string[] = []
  const host = makeHost({ __suRoot: handle(), __suCreate: handle, __suInsert() {}, __suRemove() {}, __suListen() {},
    __suSet: (_, key, value) => writes.push(`${key}:${value}`) })
  const set = (kind: string, key: string, value: unknown) => host.setProp(host.createElement(kind), key, value)
  for (const visibility of ["automatic", "hidden", "never", "visible", undefined]) set("scroll", "scrollIndicators", visibility)
  set("grid", "horizontalSpacing", 0); set("gridRow", "alignment", "lastTextBaseline"); set("spacer", "minLength", undefined)
  set("list", "rowIDs", []); set("list", "rowIDs", undefined)
  expect(writes.splice(0)).toEqual(["scrollIndicators:automatic", "scrollIndicators:hidden", "scrollIndicators:never", "scrollIndicators:visible",
    "scrollIndicators:", "horizontalSpacing:0", "alignment:lastTextBaseline", "minLength:", "rowIDs:[]", "rowIDs:"])
  for (const [kind, key, value] of [["grid", "minLength", 4], ["gridRow", "alignment", "leading"], ["spacer", "minLength", NaN],
    ["grid", "verticalSpacing", -1], ["scroll", "scrollIndicators", "always"], ["label", "style", { gridCellColumns: 1.5 }],
    ["list", "rowIDs", ["a", "a"]], ["list", "rowIDs", ["e\u0301"]]] as const) expect(() => set(kind, key, value)).toThrow()
  expect(writes).toEqual([])
})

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
