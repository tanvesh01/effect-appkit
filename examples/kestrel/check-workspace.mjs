// Run against a freshly launched, dispatch-enabled travel notebook. No mouse or keyboard input.
import assert from "node:assert/strict"
import * as NodeHttpClient from "@effect/platform-node/NodeHttpClient"
import { Effect } from "effect"
import { McpClient, McpProtocol } from "effect/ai"

await Effect.runPromise(Effect.gen(function*() {
  const port = process.env.EFFECT_APPKIT_DEVTOOLS_PORT ?? "4774"
  const transport = yield* McpClient.http({
    url: `http://127.0.0.1:${port}/mcp`, protocol: McpProtocol.v2025_11_25
  }).pipe(Effect.provide(NodeHttpClient.layerNodeHttp))
  const client = yield* McpClient.make({ name: "kestrel-example", version: "1" }).pipe(
    Effect.provideService(McpClient.Transport, transport)
  )
  const tools = new Map((yield* client.listTools()).map(tool => [tool.name, tool]))
  const call = Effect.fn(function*(name, args) {
    const result = yield* client.callTool({ tool: tools.get(name), arguments: args })
    assert.ok(!result.isError, JSON.stringify(result.content))
    return result.structuredContent.result
  })
  const sessions = (yield* call("list_sessions", {})).filter(s => s.app === "TravelNotebook" && s.connected && s.controllable)
  assert.equal(sessions.length, 1, "Launch exactly one dispatch-enabled Travel Notebook Example against this server")
  const session = sessions[0].session
  const instances = yield* call("list_instances", { session })
  const root = instances.find(i => i.path === "/TravelNotebook")
  assert.ok(root, "TravelNotebook root not found")
  const rows = ["TaskQueue", "DocumentReader"].map(pane => {
    const path = `/TravelNotebook/${pane}[]/TaskRow[hut]`
    const row = instances.find(i => i.path === path && i.unmounted === undefined)
    assert.ok(row, `Expected mounted ${path}; open Tasks / All and From Naples to the Alps`)
    return row
  })
  const target = { session, instance: root.instance }
  yield* call("get_message_schema", { ...target, tag: "ToggledTask" })
  const getTask = Effect.fn(function*() {
    const { model } = yield* call("get_state", target)
    const task = model.tasks.find(t => t.id === "hut")
    assert.ok(task, "Courmayeur booking not found")
    return task
  })
  const toggle = () => call("dispatch", { ...target, messages: [{ _tag: "ToggledTask", taskID: "hut" }] })
  const before = yield* getTask()
  assert.equal((yield* toggle()).applied, 1)
  try {
    const changed = yield* getTask()
    assert.equal(changed.done, !before.done)
    for (const row of rows) {
      const state = yield* call("get_state", { session, instance: row.instance })
      assert.equal(state.props.task.done, changed.done, row.path)
    }
    console.log(`${changed.title}: ${before.done} → ${changed.done}`)
  } finally {
    assert.equal((yield* toggle()).applied, 1)
  }
  assert.equal((yield* getTask()).done, before.done)
  console.log("Original task state restored.")
}).pipe(Effect.timeout("10 seconds"), Effect.scoped))
