// The native test mounts after the port announcement and closes its sockets before server teardown.
import assert from "node:assert/strict"
import { createServer } from "node:net"
import * as NodeHttpClient from "@effect/platform-node/NodeHttpClient"
import { DevToolsServer } from "@effect/ui-devtools/node"
import { Effect, Exit, Layer, Scope } from "effect"
import { McpClient, McpProtocol } from "effect/ai"

const port = await new Promise((resolve, reject) => {
  const probe = createServer().on("error", reject)
  probe.listen(0, "127.0.0.1", () => {
    const { port } = probe.address()
    probe.close(() => resolve(port))
  })
})

const startServer = Effect.gen(function*() {
  yield* Layer.build(DevToolsServer.layer({ port, dispatch: true }))
  const transport = yield* McpClient.http({
    url: DevToolsServer.url({ port }) + "/mcp", protocol: McpProtocol.v2025_11_25
  }).pipe(Effect.provide(NodeHttpClient.layerNodeHttp))
  const client = yield* McpClient.make({ name: "appkit-test", version: "1" }).pipe(
    Effect.provideService(McpClient.Transport, transport)
  )
  const tools = new Map((yield* client.listTools()).map(tool => [tool.name, tool]))
  const call = (name, args) => client.callTool({ tool: tools.get(name), arguments: args })
  const read = (name, args) => Effect.map(call(name, args), response => {
    assert.ok(!response.isError, JSON.stringify(response.content))
    return response.structuredContent.result
  })
  return { read, call }
})

await Effect.runPromise(Effect.gen(function*() {
  const first = yield* Scope.fork(yield* Effect.scope, "sequential")
  const { read, call } = yield* startServer.pipe(Scope.provide(first))
  console.log(port)
  let sessions
  do {
    yield* Effect.sleep("20 millis")
    sessions = (yield* read("list_sessions", {})).filter(s => s.app === "Counter" && s.connected && s.instances > 0)
  } while (!sessions.some(s => s.controllable) || !sessions.some(s => !s.controllable) || sessions.length !== 2)

  const target = Effect.fn(function*(session) {
    const root = (yield* read("list_instances", { session })).find(i => i.path === "/Counter")
    assert.ok(root, "Counter root not found")
    return { session, instance: root.instance }
  })
  const inspect = yield* target(sessions.find(s => !s.controllable).session)
  const control = yield* target(sessions.find(s => s.controllable).session)
  const count = { _tag: "Count" }
  assert.equal((yield* call("dispatch", { ...inspect, messages: [count] })).isError, true)
  assert.equal((yield* read("get_state", inspect)).model.count, 0)
  const schema = yield* read("get_message_schema", { ...control, tag: "Count" })
  assert.match(JSON.stringify(schema.schema), /Count/)
  assert.equal((yield* call("dispatch", { ...control, messages: [count, { _tag: "ChangeStep", position: "bad" }] })).isError, true)
  const dispatch = yield* read("dispatch", { ...control, messages: [
    { _tag: "ChangeStep", position: 1 }, { _tag: "ChangeDirection", down: true }, count
  ] })
  assert.equal(dispatch.applied, 3)
  assert.deepEqual((yield* read("get_state", control)).model, { count: -10, step: 10, down: true })
  let native
  do {
    native = (yield* read("list_sessions", {})).find(s => s.app === "InspectorDemo" && s.controllable && s.instances === 2)
    if (!native) yield* Effect.sleep("20 millis")
  } while (!native)
  const session = native.session
  const instances = yield* read("list_instances", { session })
  const child = instances.find(i => i.component === "Meter"), parent = instances.find(i => i.path === "/InspectorDemo")
  assert.ok(child && parent)
  const meter = { session, instance: child.instance }
  const find = selector => read("find_instances", { session, selector })
  const found = yield* find("text=Units: 0")
  assert.equal(found.total, 1)
  assert.deepEqual(found.matches[0], { component: "Meter", index: 0, instance: child.instance, path: child.path, tag: "button" })
  assert.equal((yield* call("find_instances", { session, selector: "body > button" })).isError, true)
  assert.deepEqual((yield* read("get_state", meter)).model.token, { "~redacted": true })
  assert.equal((yield* find("#meter-code")).matches[0].tag, "secureField")
  assert.equal((yield* find("text=native-test-edit")).total, 0)
  const edits = yield* read("list_entries", { ...meter, tag: "EditCode" })
  assert.equal(edits.total, 1, "native field editor must have sent one message")
  const secret = yield* read("get_entry", { session, seq: edits.rows[0].seq })
  assert.deepEqual(secret.message.value, { "~redacted": true })
  assert.deepEqual(secret.model.token, { "~redacted": true })
  assert.ok(!JSON.stringify(secret).includes("native-test-edit"))
  assert.match(JSON.stringify(yield* read("get_message_schema", { ...meter, tag: "SetUnits" })), /units/)
  const seq = (yield* read("list_entries", { session })).rows.at(-1).seq
  const selected = yield* read("get_entry", { session, seq })
  const recorded = yield* read("get_state", { ...meter, at: seq })
  console.error(`[meter-probe] selected=${seq} tag=${selected._tag}/${selected.message?._tag} edit=${secret.seq} meterUnits=${recorded.model.units}`)
  console.log("pick")
  while ((yield* read("get_picked", { session }))?.instance !== child.instance) yield* Effect.sleep("20 millis")
  const tap = { _tag: "Tap" }
  const hidden = yield* read("set_recording", { session, tag: "Tap", recording: false })
  assert.ok(hidden.some(rule => rule === "Tap" || rule.tag === "Tap"))
  assert.equal((yield* read("dispatch", { ...meter, messages: [tap] })).applied, 1)
  assert.equal((yield* read("list_entries", { ...meter, tag: "Tap" })).total, 0)
  assert.deepEqual(yield* read("set_recording", { session, tag: "Tap", recording: true }), [])
  // The newer server also accepts component/subtree rules. 82a1750 exposes tag rules only.
  if (typeof hidden[0] === "object") {
    const rule = { component: "Meter", path: child.path }
    assert.deepEqual(yield* read("set_recording", { session, ...rule, recording: false }), [rule])
    assert.equal((yield* read("dispatch", { ...meter, messages: [tap] })).applied, 1)
    assert.deepEqual(yield* read("set_recording", { session, ...rule, recording: true }), [])
  }
  assert.equal((yield* read("show_entry", { session, seq })).paused, seq)
  assert.equal((yield* call("find_instances", { session, selector: "button" })).isError, true)
  const live = yield* read("dispatch", { ...meter, messages: [{ _tag: "SetUnits", units: 7 }] })
  assert.equal(live.applied, 1)
  console.log("history")
  while ((yield* read("list_sessions", {})).find(s => s.session === session)?.paused != null) yield* Effect.sleep("20 millis")
  assert.equal((yield* find("text=Units: 7")).total, 1)
  yield* read("show_entry", { session, seq })
  assert.ok((yield* read("resume", { session })).resumed)
  yield* read("dispatch", { session, instance: parent.instance, messages: [{ _tag: "Remove" }] })
  assert.equal((yield* call("get_message_schema", meter)).isError, true)
  assert.equal((yield* call("dispatch", { ...meter, messages: [tap] })).isError, true)
  // A fresh server has no retained state. Without any more user input, the live
  // surface must reconnect, identify itself and supply its bounded, redacted history.
  yield* Scope.close(first, Exit.void)
  const second = yield* startServer
  let recovered
  do {
    yield* Effect.sleep("20 millis")
    recovered = yield* second.read("list_sessions", {})
  } while (!recovered.some(s => s.app === "InspectorDemo" && s.session === session && s.controllable && s.instances >= 2) ||
    !recovered.some(s => s.session === control.session && s.controllable && s.instances === 1))
  assert.deepEqual((yield* second.read("get_state", meter)).model, { units: 7, token: { "~redacted": true } })
  assert.equal((yield* second.read("get_state", control)).model.count, -10)
  assert.equal((yield* second.read("count_entries", control)).messages.Count, 1)
}).pipe(
  Effect.timeout("10 seconds"),
  Effect.ensuring(Effect.sync(() => console.log("close"))),
  Effect.scoped
))
