// The native test mounts after the port announcement and closes its sockets before server teardown.
import assert from "node:assert/strict"
import { createServer } from "node:net"
import * as NodeHttpClient from "@effect/platform-node/NodeHttpClient"
import { DevToolsServer } from "@effect/ui-devtools/node"
import { Effect, Layer } from "effect"
import { McpClient, McpProtocol } from "effect/ai"

const port = await new Promise((resolve, reject) => {
  const probe = createServer().on("error", reject)
  probe.listen(0, "127.0.0.1", () => {
    const { port } = probe.address()
    probe.close(() => resolve(port))
  })
})

await Effect.runPromise(Effect.gen(function*() {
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
}).pipe(
  Effect.timeout("10 seconds"),
  Effect.ensuring(Effect.sync(() => console.log("close"))),
  Effect.scoped
))
