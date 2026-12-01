import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createServer } from 'node:net'
import * as NodeHttpClient from '@effect/platform-node/NodeHttpClient'
import { DevToolsServer } from '@effect/ui-devtools/node'
import { Effect, Layer } from 'effect'
import { McpClient, McpProtocol } from 'effect/ai'
import { inspectWatchedNotebook } from './devtools-workspace.mjs'

const port = await new Promise((resolve, reject) => {
  const socket = createServer().on('error', reject)
  socket.listen(0, '127.0.0.1', () => {
    const port = socket.address().port
    socket.close(() => resolve(port))
  })
})

await Effect.runPromise(Effect.scoped(Effect.gen(function* () {
  yield* Layer.build(DevToolsServer.layer({ port, dispatch: true }))
  const transport = yield* McpClient.http({ url: DevToolsServer.url({ port }) + '/mcp', protocol: McpProtocol.v2025_11_25 }).pipe(Effect.provide(NodeHttpClient.layerNodeHttp))
  const client = yield* McpClient.make({ name: 'swiftui-test', version: '1' }).pipe(Effect.provideService(McpClient.Transport, transport))
  const tools = new Map((yield* client.listTools()).map(tool => [tool.name, tool]))
  const call = (name, args) => client.callTool({ tool: tools.get(name), arguments: args })
  const read = (name, args) => Effect.map(call(name, args), r => {
    assert.ok(!r.isError, JSON.stringify(r.content)); return r.structuredContent.result
  })
  for (const mode of ['inspect', 'dispatch']) {
    const pid = Number(execFileSync('swift', ['Tests/launch-devtools-counter.swift', mode, String(port)], { encoding: 'utf8' }).trim())
    assert.ok(Number.isInteger(pid) && pid > 1)
    yield* Effect.addFinalizer(() => Effect.sync(() => { try { process.kill(pid) } catch (e) { if (e.code !== 'ESRCH') throw e } }))
  }
  let sessions
  do {
    yield* Effect.sleep('30 millis')
    sessions = (yield* read('list_sessions', {})).filter(s => s.app === 'Counter' && s.connected && s.instances === 1)
  } while (!sessions.some(s => s.controllable) || !sessions.some(s => !s.controllable))
  const target = Effect.fn(function* (controllable) {
    const session = sessions.find(s => s.controllable === controllable).session
    return { session, instance: (yield* read('list_instances', { session })).find(i => i.path === '/Counter').instance }
  })
  const inspect = yield* target(false), drive = yield* target(true), count = { _tag: 'Count' }
  assert.equal((yield* call('dispatch', { ...inspect, messages: [count] })).isError, true)
  const initial = yield* read('get_state', drive)
  assert.equal(initial.model.count, 0)
  assert.match(JSON.stringify(yield* read('get_message_schema', { ...drive, tag: 'Count' })), /Count/)
  assert.equal((yield* call('dispatch', { ...drive, messages: [count, { _tag: 'ChangeStep', position: 'bad' }] })).isError, true)
  assert.equal((yield* read('dispatch', { ...drive, messages: [count] })).applied, 1)
  assert.equal((yield* read('get_state', drive)).model.count, 1)
  const found = yield* read('find_instances', { session: drive.session, selector: 'text=Count: 1' })
  assert.equal(found.matches[0].tag, 'button')
  assert.equal((yield* read('get_state', inspect)).model.count, 0)
  assert.equal((yield* read('show_entry', { session: drive.session, seq: initial.at })).paused, initial.at)
  assert.equal((yield* call('find_instances', { session: drive.session, selector: 'button' })).isError, true)
  assert.ok((yield* read('resume', { session: drive.session })).resumed)
  yield* read('set_recording', { session: drive.session, tag: 'Count', recording: false })
  yield* read('dispatch', { ...drive, messages: [count] })
  assert.equal((yield* read('list_entries', { ...drive, tag: 'Count' })).total, 1)
  console.log('PASS: read-only isolation, validated dispatch, native button search, history, resume and recording filter')
  yield* inspectWatchedNotebook(port, read)
})).pipe(Effect.timeout('35 seconds')))
