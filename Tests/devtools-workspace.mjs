import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { mkdtempSync, rmSync } from 'node:fs'
import { resolve, join } from 'node:path'
import { Effect } from 'effect'

export const inspectWatchedNotebook = Effect.fn(function* (port, read) {
  const dir = mkdtempSync(resolve('.build/inspect-workspace-'))
  yield* Effect.addFinalizer(() => Effect.sync(() => rmSync(dir, { recursive: true, force: true })))
  const entry = 'examples/travel-notebook/workspace.ts', vendor = join(dir, 'workspace.js')
  const env = { ...process.env, NODE_ENV: 'development', EFFECT_SWIFTUI_DEVTOOLS: 'dispatch', EFFECT_SWIFTUI_DEVTOOLS_PORT: String(port), EFFECT_COUNTER_WATCH_FOOTER: '// end notebook edit' }
  execFileSync('bun', ['scripts/bundle-hot.ts', entry, vendor], { env })
  const bundle = execFileSync('bun', ['build', entry, '--target=browser', '--format=cjs', '--packages=external'], { encoding: 'utf8', env })
  const app = spawn('.build/apps/EffectCounter.app/Contents/MacOS/EffectCounter', [vendor], { env, stdio: ['pipe', 'ignore', 'inherit'] })
  yield* Effect.addFinalizer(() => Effect.sync(() => { app.stdin.end(); app.kill() }))
  const send = source => app.stdin.write(`globalThis.__suReload((require, module) => {\n${source}\n});\n${env.EFFECT_COUNTER_WATCH_FOOTER}\n`)
  send(bundle)
  let notebook
  do {
    yield* Effect.sleep('50 millis')
    notebook = (yield* read('list_sessions', {})).find(s => s.app === 'TravelNotebook' && s.connected && s.controllable)
  } while (!notebook)
  const { session } = notebook
  let planner
  do {
    planner = (yield* read('list_instances', { session })).find(i => i.component === 'TripPlanner')
    if (!planner) yield* Effect.sleep('50 millis')
  } while (!planner)
  const target = { session, instance: planner.instance }
  const dispatch = message => read('dispatch', { ...target, messages: [message] })
  assert.equal((yield* dispatch({ _tag: 'ToggledPlanner' })).applied, 1)
  assert.equal((yield* dispatch({ _tag: 'ChangedPacking', item: 'map', packed: true })).applied, 1)
  const initial = 'Coast to high passes', edited = 'Coast to high passes (revised)'
  assert.ok(bundle.includes(initial))
  send(bundle.replace(initial, edited))
  let matches
  do {
    yield* Effect.sleep('50 millis')
    matches = (yield* read('find_instances', { session, selector: `text=${edited}` })).matches
  } while (!matches.length)
  const state = yield* read('get_state', target)
  assert.equal(state.model.kit.map, true)
  assert.equal(state.model.open, true)
  assert.equal((yield* dispatch({ _tag: 'ChangedPace', value: 1 })).applied, 1)
  assert.ok((yield* read('find_instances', { session, selector: 'text=Pace: Brisk' })).matches.length)
  console.log('PASS: inspected notebook kept its planner, packing state and dispatch session across a live edit')
})
