export {}

type Node = { kind: string; value: string; children: Node[]; parent?: Node }
const node = (kind: string, value: string): Node => ({ kind, value, children: [] })
const root = node("root", "")
let status: Node | undefined
const { expectedRows, benchWorkflow } = globalThis as typeof globalThis & {
  expectedRows?: string[][]
  benchWorkflow?: string
}
const keyed = benchWorkflow === "task-sort"
const seen = new Map<string, Node>()
let checked = 0

function labels(parent: Node, out: string[]) {
  for (const child of parent.children) {
    if (child.kind === "label" && child !== status) {
      if (keyed) {
        const title = child.value.replace(/ — done$/, "")
        if (seen.has(title) && seen.get(title) !== child) throw new Error(`Row was remounted: ${title}`)
        seen.set(title, child)
      }
      out.push(child.value)
    }
    labels(child, out)
  }
}
const remove = (child: Node) => {
  if (!child.parent) return
  const siblings = child.parent.children
  siblings.splice(siblings.indexOf(child), 1)
  delete child.parent
}

declare function benchListen(callback: ((payload: string) => void) | null): void
declare function benchCommit(updates: number, model: number): void

Object.assign(globalThis, {
  __suRoot: root,
  __suCreate(kind: string, value: string) {
    return node(kind, value)
  },
  __suSet(child: Node, key: string, value: string) {
    if (key === "value") child.value = value
    else if (key !== "props") throw new Error(`Unexpected fixture property: ${key}`)
  },
  __suInsert(parent: Node, child: Node, before: Node | null) {
    remove(child)
    parent.children.splice(before ? parent.children.indexOf(before) : parent.children.length, 0, child)
    child.parent = parent
  },
  __suRemove: remove,
  __suListen(child: Node, callback: ((payload: string) => void) | null) {
    if (child.kind !== "custom:Input") throw new Error(`Unexpected listener for ${child.kind}`)
    benchListen(callback)
  },
  markCommit(updates: number) {
    status ??= root.children[0]?.children[benchWorkflow ? 1 : 2]
    if (status?.kind !== "label") throw new Error("Missing model label")
    if (expectedRows) {
      const actual: string[] = []
      labels(root, actual)
      if (updates !== 0) {
        const expected = expectedRows[checked++ % expectedRows.length]
        if (actual.length !== expected.length || actual.some((value, i) => value !== expected[i])) {
          throw new Error(`Unexpected rows after update ${updates}: ${JSON.stringify(actual)}`)
        }
      }
    }
    benchCommit(updates, Number(status.value))
  }
})
globalThis.queueMicrotask ??= callback => { void Promise.resolve().then(callback) }
