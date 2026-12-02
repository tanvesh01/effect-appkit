import { expect, test } from "bun:test"
import { runInNewContext } from "node:vm"

// Exercise the shipped entry and its controlled native event channels, not component update functions.
test("workspace projects server commits into both panes and routes search, menu, reader and composer actions", async () => {
  class Node {
    children: Node[] = []
    parent?: Node
    props: Record<string, string> = {}
    send?: (payload?: unknown, direct?: true | "submit") => void
    constructor(readonly kind: string) {}
    *tree(): Generator<Node> { yield this; for (const child of this.children) yield* child.tree() }
    detach() { if (this.parent) this.parent.children.splice(this.parent.children.indexOf(this), 1) }
    get descriptor() { return JSON.parse(this.props.props ?? "{}") }
  }
  const built = await Bun.build({ entrypoints: ["examples/travel-notebook/workspace.ts"], format: "iife", target: "browser" })
  const root = new Node("root")
  const snapshot = { revision: 1, title: "Rail journal", tasks: [{ id: "hut", title: "Reserve a bunk", done: false }] }
  type Reply = (event: string, json: string) => void
  let stream: Reply | undefined, commit: Reply | undefined, copied = ""
  const requests: string[] = []
  const host = {
    console, setTimeout, clearTimeout, queueMicrotask, TextEncoder, TextDecoder,
    __suRoot: root, __suCreate: (kind: string) => new Node(kind), __suRemove: (n: Node) => n.detach(),
    __suSet(n: Node, key: string, value: string) { n.props[key] = value },
    __suListen(n: Node, cb: Node["send"]) { if (cb) n.send = cb; else delete n.send },
    __suInsert(parent: Node, n: Node, anchor: Node | null) {
      n.detach(); n.parent = parent; parent.children.splice(anchor ? parent.children.indexOf(anchor) : parent.children.length, 0, n)
    },
    __suCopyText(text: string) { copied = text; return true },
    __suHTTPStart(method: string, path: string, body: string, lines: boolean, receive: Reply) {
      if (lines) stream = receive
      else { requests.push(`${method} ${path} ${body}`); commit = receive }
      return 1
    },
    __suHTTPStop() {}, __suUnmount: undefined as undefined | (() => Promise<void>)
  }
  const find = (key: string, value: string) => [...root.tree()].find(n => n.props[key] === value)!
  const control = (name: string) => [...root.tree()].find(n => n.send && [n.descriptor.title, n.descriptor.label].includes(name))!
  const toggles = () => [...root.tree()].filter(n => n.kind.endsWith(".ToggleLabel") && n.descriptor.label === "Reserve a bunk")
  const settle = () => Bun.sleep(10)
  try {
    runInNewContext(await built.outputs[0]!.text(), host)
    await settle(); stream!("line", JSON.stringify(snapshot)); await settle()
    expect(toggles().map(n => n.descriptor.checked)).toEqual([false, false])
    toggles()[0]!.send!(true, true); await settle()
    expect(requests).toEqual(['PUT trip/tasks/hut {"done":true}'])
    expect(toggles().map(n => n.descriptor.checked)).toEqual([false, false])
    commit!("end", JSON.stringify({ ...snapshot, revision: 2, tasks: [{ ...snapshot.tasks[0], done: true }] })); await settle()
    expect(toggles().map(n => n.descriptor.checked)).toEqual([true, true])
    control("Task list options").send!("completed", true); await settle(); expect(toggles()).toHaveLength(1)
    control("Due date filter").send!("Today", true); await settle(); expect(control("Due date filter").descriptor.selection).toBe("Today")
    find("placeholder", "Search trip notes…").send!("nonexistent"); await settle(); expect(find("value", "No matching tasks")).toBeDefined()
    control("Clear search").send!(true, true); await settle(); expect(find("placeholder", "Search trip notes…").props.value).toBe("")
    control("Reader text size").send!("Large", true); await settle(); expect(find("fontSize", "18")).toBeDefined()
    control("Go to checklist").send!(true, true); await settle(); expect(find("scrollTo", JSON.stringify({ anchor: "checklist", sequence: 1 }))).toBeDefined()
    control("Document options").send!("copy", true); await settle(); expect(copied).toBe("Rail journal")
    control("Document details").send!(true, true); await settle(); expect(find("isPresented", "true")).toBeDefined()
    control("New Task").send!(true, true); await settle(); find("placeholder", "Task title").send!("Catch the train", "submit"); await settle()
    expect(requests[1]).toContain("POST trip/tasks"); expect(requests[1]).toContain("Catch the train")
    control("Document options").send!("close", true); await settle(); expect(find("value", "No document selected")).toBeDefined()
    // Hiding the sidebar must not remount the independently edited note shelf.
    const shelf = find("accessibilityLabel", "Quick Note draft")
    shelf.send!("Train times\nChange in Turin"); await settle()
    const toolbar = [...root.tree()].find(n => n.kind.endsWith(".Toolbar"))!
    toolbar.send!("sidebar", true); await settle(); expect(find("placeholder", "Search trip notes…")).toBeUndefined()
    toolbar.send!("sidebar", true); await settle(); expect(find("accessibilityLabel", "Quick Note draft")).toBe(shelf)
    find("title", "Add to Inbox").send!(); await settle(); expect(find("value", "Change in Turin")).toBeDefined()
    expect(shelf.props.value).toBe("")
    control("New Task").send!(true, true); await settle(); find("placeholder", "Task title").send!("Buy tickets", "submit"); await settle()
    const local = () => [...root.tree()].filter(n => n.kind.endsWith(".ToggleLabel") && n.descriptor.label === "Buy tickets")
    expect(local()).toHaveLength(2); local()[1]!.send!(true, true); await settle()
    expect(local().map(n => n.descriptor.checked)).toEqual([true]) // The queue still hides completed tasks.
    control("Task list options").send!("completed", true); await settle()
    expect(local().map(n => n.descriptor.checked)).toEqual([true, true]); expect(requests).toHaveLength(2)
    find("title", "Archive").send!(); await settle(); control("Archive").send!(true, true); await settle()
    expect(control("Train times")).toBeDefined()
  } finally { await host.__suUnmount?.() }
})
