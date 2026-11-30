// NODE_ENV=production bun benchmarks/notebook/model.mjs check|time|phases [tasks] [rounds]
// WORKSPACE_SOURCE may point to an earlier workspace.ts with the same relative imports.
import assert from "node:assert/strict"
import { mock } from "bun:test"
import * as Renderer from "@effect/ui/Renderer"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Scope from "effect/Scope"
import * as adapter from "effect-swiftui"

const [mode = "check", sizeArg = "128", roundsArg = "15"] = process.argv.slice(2)
assert(["check", "time", "phases"].includes(mode))
const size = Number(sizeArg), rounds = Number(roundsArg)
assert(Number.isSafeInteger(size) && size >= 4 && Number.isSafeInteger(rounds) && rounds > 0)
// Capture only the entry point. No alternate reducer, views or reconciler.
let notebook
const real = { ...adapter }
mock.module("effect-swiftui", () => ({ ...real, start: root => { notebook = root } }))
if (process.env.WORKSPACE_SOURCE) Bun.plugin({ name: "workspace-source", setup(build) {
  build.onLoad({ filter: /\/examples\/kestrel\/workspace\.ts$/ }, async () => ({
    contents: await Bun.file(process.env.WORKSPACE_SOURCE).text(), loader: "ts"
  }))
} })
await import("../../examples/kestrel/workspace.ts")
assert(notebook)

const counts = () => ({ creates: 0, inserts: 0, removes: 0, props: 0, commits: 0 })
let writes = counts(), views = {}, phase = {}
const nodes = new Map(), check = mode === "check"
let captureProps = check, localRow
const bridge = {
  __suRoot: {},
  __suCreate(kind) {
    writes.creates++
    const node = { kind }
    if (check || kind !== "custom:NotebookTaskRow") {
      if (!nodes.has(kind)) nodes.set(kind, new Set())
      nodes.get(kind).add(node)
    }
    return node
  },
  __suInsert() { writes.inserts++ },
  __suRemove(node) { writes.removes++; nodes.get(node.kind)?.delete(node) },
  __suSet(node, key, value) {
    writes.props++
    if (!captureProps) return
    assert.equal(key, "props")
    const props = JSON.parse(value)
    if (check) node.props = props
    if (node.kind === "custom:NotebookTaskRow" && !props.inQueue && props.task.id === "notebook") localRow = node
  },
  __suListen(node, send) { node.send = send }
}
const host = { ...real.makeHost(bridge), commit() { writes.commits++ } }
const scope = Scope.makeUnsafe()
let mount = Renderer.mount(notebook, {}, bridge.__suRoot).pipe(
  Effect.provideService(Renderer.Renderer, { host }), Effect.provideService(real.SwiftUI, bridge))
if (mode !== "time") mount = mount.pipe(Effect.provide(Renderer.slowPhases({
  view: 0, update: 0, flush: 0, onSlow(s) {
    phase[s.phase] = (phase[s.phase] ?? 0) + s.duration * 1000
    if (s.phase === "view") views[s.component] = (views[s.component] ?? 0) + 1
  }
})))
const root = await Effect.runPromise(Scope.provide(mount, scope))
const pane = name => [...nodes.get(`custom:Notebook${name}`)][0]
const send = async (node, _tag, payload) => {
  writes = counts(); views = {}; phase = {}
  const message = JSON.stringify({ _tag, ...payload })
  const t = performance.now()
  node.send(message)
  // The pinned renderer schedules its flush as a microtask after dispatch.
  await Promise.resolve()
  return (performance.now() - t) * 1000
}
const search = query => send(pane("Sidebar"), "ChangedSearch", { query })
const section = section => send(pane("Sidebar"), "SelectedSection", { section })
const filter = filter => send(pane("Queue"), "SelectedFilter", { filter })
const completed = showCompleted => send(pane("Queue"), "ChangedShowCompleted", { showCompleted })
const open = documentID => send(pane("Queue"), "OpenedDocument", { documentID })
const done = value => send(localRow, "SetLocalTaskDone", { documentID: "naples", taskID: "notebook", done: value })
const sync = (revision, title, tasks) => send(pane("Window"), "TripCommitted", { snapshot: { revision, title, tasks } })
const tasks = Array.from({ length: size }, (_, i) => ({ id: `task-${i}`, title: `${i % 4 ? "Walk" : "Rail"} ${i}`, done: false }))
try {
  await sync(1, "Route", tasks)
  assert.equal(root.model().tasks.length, size + 4)
  if (check) {
    const original = root.model()
    await search("rAiL")
    assert.notEqual(root.model(), original)
    assert.equal(pane("Queue").props.groups.find(g => g.id === "alpine-trip").taskIDs.length, Math.ceil(size / 4))
    assert.equal(views.DocumentReader ?? 0, 0)
    const filtered = root.model()
    await search("rAiL")
    assert.equal(root.model(), filtered, "a duplicate search preserves the model")
    assert.equal(views.TravelNotebook ?? 0, 0)
    await filter("Today"); await open("alpine-trip"); await section("Tasks")
    assert.deepEqual([root.model().query, root.model().filter, root.model().documentID], ["", "All", "naples"])
    const reset = root.model()
    await section("Tasks"); await filter("All"); await completed(true); await done(false)
    assert.equal(root.model(), reset)
    await done(true)
    const notebookRows = [...nodes.get("custom:NotebookTaskRow")].filter(n => n.props.task.id === "notebook")
    assert.deepEqual(notebookRows.map(n => [n.props.inQueue, n.props.task.done]).sort(), [[false, true], [true, true]])
    assert.equal(pane("Queue").props.groups.find(g => g.id === "naples").fraction, 1)
    assert.equal(pane("Reader").props.fraction, 1)
    await open("alpine-trip")
    const prior = root.model(), trip = m => m.tasks.filter(t => t.documentID === "alpine-trip")
    await sync(2, "Route", tasks)
    assert.equal(root.model().revision, 2); assert.equal(root.model().documents, prior.documents); assert.equal(root.model().tasks, prior.tasks)
    assert.equal(writes.props, 0)
    const changed = tasks.map((t, i) => i === 1 ? { ...t, title: "Bike", done: true } : t)
    await sync(3, "Route", changed)
    const revised = root.model()
    assert.equal(revised.documents, prior.documents)
    assert.equal(trip(revised)[0], trip(prior)[0]); assert.notEqual(trip(revised)[1], trip(prior)[1])
    assert.equal(pane("Reader").props.fraction, 1 / size)
    assert.equal(pane("Queue").props.groups.find(g => g.id === "alpine-trip").fraction, 1 / size)
    await sync(2, "Old", tasks); assert.equal(root.model(), revised)
    await sync(4, "New route", changed); assert.equal(root.model().tasks, revised.tasks)
    assert.equal(pane("Reader").props.document.title, "New route"); assert.equal(pane("Queue").props.selectedTitle, "New route")
    await search("bike")
    assert.deepEqual(pane("Queue").props.groups.map(g => g.taskIDs), [["task-1"]])
    await search("")
    await sync(5, "New route", [changed[2], changed[0]])
    assert.deepEqual(pane("Reader").props.taskIDs, ["task-2", "task-0"])
    assert.equal(trip(root.model())[0], trip(prior)[2])
    console.log("Notebook identities and pane updates passed")
  } else {
    // Keep the large reader mounted during searches, then toggle a visible local row in both panes.
    console.log("tasks,round,action,dispatch_us,creates,inserts,removes,props,commits,update_us,views_us,flush_us,root_views,reader_views,queue_views,row_views")
    const sample = (round, name, us) => {
      if (round >= 0) console.log([size, round, name, us, ...Object.values(writes), phase.update, phase.view, phase.flush,
        views.TravelNotebook, views.DocumentReader, views.TaskQueue, views.TaskRow].join(","))
    }
    for (let round = -5; round < rounds; round++) {
      sample(round, "type", await search("i"))
      sample(round, "duplicate", await search("i"))
      sample(round, "clear", await search(""))
    }
    captureProps = true
    await open("naples")
    captureProps = false
    for (let round = -5; round < rounds; round++) sample(round, "toggle", await done(round % 2 === 0))
    await open("alpine-trip")
    const checked = tasks.map((t, i) => i === 0 ? { ...t, done: true } : t)
    for (let round = -5; round < rounds; round++)
      sample(round, "sync-toggle", await sync(round + 7, "Route", round % 2 === 0 ? checked : tasks))
  }
} finally { await Effect.runPromise(Scope.close(scope, Exit.void)) }
