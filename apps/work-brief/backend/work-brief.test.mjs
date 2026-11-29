import { test } from 'node:test'
import assert from 'node:assert/strict'
import { spawn, execFileSync } from 'node:child_process'
import { createServer } from 'node:https'
import { once } from 'node:events'
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

// Real subprocess, TLS, MCP client, Pi scheduler and storage. Only the remote services are fixtures.
test('a cross-source brief survives a restart without another model turn or external write', { timeout: 45000 }, async t => {
  const dir = await mkdtemp(join(tmpdir(), 'work-brief-'))
  t.after(() => rm(dir, { recursive: true, force: true }))
  const cert = join(dir, 'cert.pem'), key = join(dir, 'key.pem')
  const configFile = join(dir, 'openssl.cnf')
  await writeFile(configFile, '[req]\ndistinguished_name=dn\nx509_extensions=ext\nprompt=no\n[dn]\nCN=localhost\n[ext]\nsubjectAltName=IP:127.0.0.1\nbasicConstraints=critical,CA:TRUE\n')
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-days', '1', '-keyout', key, '-out', cert, '-config', configFile], { stdio: 'ignore' })
  const sources = [
    { name: 'Meetings', tool: 'read_meeting', quote: 'Priya will own Atlas.', url: 'https://example.org/meeting/3' },
    { name: 'Issues', tool: 'get_issue', quote: 'Atlas still has no owner.', url: 'https://example.org/issues/42' }
  ]
  let turns = 0
  const calls = []
  let serverFailure
  const server = createServer({ cert: await readFile(cert), key: await readFile(key) }, async (req, res) => {
    try {
      if (req.method !== 'POST') { res.writeHead(405).end(); return }
      const chunks = []
      for await (const chunk of req) chunks.push(chunk)
      const body = JSON.parse(Buffer.concat(chunks))
      const source = sources.find(s => req.url === '/' + s.name)
      if (source) {
        assert.equal(req.headers.authorization, 'Bearer integration-token')
        const tool = { name: source.tool, description: `Retrieve ${source.name} evidence`, inputSchema: { type: 'object', properties: {} }, annotations: { readOnlyHint: true } }
        let result
        switch (body.method) {
          case 'initialize': result = { protocolVersion: body.params.protocolVersion, capabilities: { tools: {} }, serverInfo: { name: source.name, version: '1' } }; break
          case 'notifications/initialized': res.writeHead(202).end(); return
          case 'tools/list': result = { tools: [tool, { ...tool, name: 'delete_record', annotations: { destructiveHint: true } }] }; break
          case 'tools/call':
            assert.equal(body.params.name, source.tool)
            calls.push(source.name)
            result = { content: [{ type: 'text', text: `${source.quote}\n${source.url}` }] }; break
          default: throw Error(`Unexpected MCP request ${body.method}`)
        }
        res.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify({ jsonrpc: '2.0', id: body.id, result }))
        return
      }
      assert.equal(req.url, '/v1/chat/completions')
      assert.ok(!JSON.stringify(body).includes('integration-token'))
      assert.ok(!body.tools.some(t => t.function.name.includes('delete_record')))
      const step = turns++
      let delta, finish
      if (step < 3) {
        const source = sources[step]
        const name = step < 2 ? body.tools.find(t => t.function.name.includes(source.tool) || t.function.description.includes(`Retrieve ${source.name} evidence`))?.function.name : 'publish_brief'
        assert.ok(name, 'approved connector tool is advertised to the model')
        const evidence = step < 2 ? [] : sources.map(s => {
          const msg = body.messages.find(m => m.role === 'tool' && JSON.stringify(m.content).includes(s.quote))
          const read = /Read (\d+)/.exec(typeof msg?.content === 'string' ? msg.content : JSON.stringify(msg?.content))?.[1]
          assert.ok(read, 'source result has a citable read reference')
          return { read, quote: s.quote, url: s.url }
        })
        delta = { role: 'assistant', tool_calls: [{ index: 0, id: 'call_' + step, type: 'function', function: { name, arguments: JSON.stringify(step < 2 ? {} : { title: 'Confirm the Atlas handoff', summary: 'The meeting names Priya, but the issue does not.', layout: 'timeline', evidence }) } }] }
        finish = 'tool_calls'
      } else { assert.ok(step < 5, 'agent did not finish'); delta = { role: 'assistant', content: 'The brief is ready.' }; finish = 'stop' }
      const event = (delta, finish_reason) => `data: ${JSON.stringify({ id: `reply_${step}`, object: 'chat.completion.chunk', created: 1, model: 'fixture', choices: [{ index: 0, delta, finish_reason }] })}\n\n`
      res.writeHead(200, { 'Content-Type': 'text/event-stream' }).end(event(delta, null) + event({}, finish) + 'data: [DONE]\n\n')
    } catch (error) { serverFailure = error; res.writeHead(400).end('Unexpected integration request') }
  })
  server.listen(0, '127.0.0.1'); await once(server, 'listening')
  t.after(() => { server.closeAllConnections(); server.close() })
  const base = `https://127.0.0.1:${server.address().port}`
  async function command(request) {
    const child = spawn(process.execPath, [fileURLToPath(new URL('./main.ts', import.meta.url))], { env: { PATH: process.env.PATH, HOME: dir, WORK_BRIEF_HOME: dir, NODE_EXTRA_CA_CERTS: cert, WORK_BRIEF_TEST_TOKEN: 'integration-token', WORK_BRIEF_MODEL_BASE_URL: base + '/v1', WORK_BRIEF_MODEL_API_KEY: 'model-test', WORK_BRIEF_MODEL: 'fixture' } })
    const out = [], err = []
    child.stdout.on('data', chunk => out.push(chunk)); child.stderr.on('data', chunk => err.push(chunk))
    const closed = once(child, 'close'); child.stdin.end(JSON.stringify(request)); const [code] = await closed
    if (serverFailure) throw serverFailure
    assert.equal(code, 0, Buffer.concat(err).toString())
    return JSON.parse(Buffer.concat(out))
  }
  assert.deepEqual((await command({ op: 'state' })).briefs, [])
  for (const s of sources) {
    const config = { op: 'connect', name: s.name, url: base + '/' + s.name, tools: [s.tool], tokenEnv: 'WORK_BRIEF_TEST_TOKEN' }
    const discovery = await command({ ...config, op: 'discover', tools: [] })
    assert.equal(discovery.error, '')
    assert.deepEqual(discovery.discovery.tools, [s.tool])
    assert.ok(!discovery.connectors.some(c => c.name === s.name), 'discovery alone does not grant access')
    assert.equal((await command(config)).error, '')
  }
  const request = { op: 'ask', question: 'What needs a follow-up?', requestId: 'atlas-review' }
  const result = await command(request)
  assert.equal(result.error, '')
  assert.deepEqual(calls.sort(), ['Issues', 'Meetings'])
  assert.equal(result.briefs.length, 1)
  assert.equal(result.briefs[0].layout, 'timeline')
  assert.deepEqual(result.briefs[0].evidence.map(e => [e.source, e.text, e.url]), sources.map(s => [s.name, s.quote, s.url]))
  const turnCount = turns
  const duplicate = await command(request)
  assert.equal(duplicate.error, '')
  assert.deepEqual(duplicate.briefs, result.briefs)
  assert.deepEqual((await command({ op: 'state' })).briefs, result.briefs)
  assert.equal(turns, turnCount)
})
