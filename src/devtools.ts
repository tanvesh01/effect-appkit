import * as MessageLog from "@effect/ui/MessageLog"
import type * as Renderer from "@effect/ui/Renderer"
import type { Bridge } from "./appkit.js"
import { type InspectionBridge, type LiveRoot, type Match, type Outcome, liveRoot, findNative, pickNative, visualHistory } from "./native-inspection.js"
import * as Effect from "effect/Effect"
import * as Exit from "effect/Exit"
import * as Scope from "effect/Scope"
import * as Schema from "effect/Schema"

export interface DevToolsBridge extends Partial<InspectionBridge> {
  readonly __akDevToolsVersion: 2
  readonly __akDevToolsDispatch: boolean
  __akDevToolsConnect(control: (text: string, generation: number) => void, open: (generation: number) => void, lost: (generation: number) => void): void
  __akDevToolsSend(channel: "log" | "control", text: string, generation: number): void
  __akDevToolsClose(): void
}

type Connected = DevToolsBridge & ({ readonly __akDevToolsDispatch: false } | (InspectionBridge & { readonly __akDevToolsDispatch: true }))

export function hasDevTools(bridge: Partial<DevToolsBridge>): bridge is Connected {
  return bridge.__akDevToolsVersion === 2 && typeof bridge.__akDevToolsConnect === "function" && typeof bridge.__akDevToolsSend === "function" &&
    typeof bridge.__akDevToolsClose === "function" && (bridge.__akDevToolsDispatch === false ||
      bridge.__akDevToolsDispatch === true && typeof bridge.__akDevToolsMatch === "function" &&
      typeof bridge.__akDevToolsPreview === "function" && typeof bridge.__akDevToolsObserve === "function")
}

// /control is private upstream. Both versions call themselves wire v1; only
// SetRecording changed shape, so respond in the dialect of the request.
const Envelope = Schema.Struct({ id: Schema.Number, request: Schema.Unknown })
const decodeEnvelope = Schema.decodeUnknownOption(Schema.fromJsonString(Envelope))
const target = { session: Schema.String, instance: Schema.Number }
const Rule = Schema.Struct({ tag: Schema.optionalKey(Schema.String), component: Schema.optionalKey(Schema.String), path: Schema.optionalKey(Schema.String) })
const decodeRequest = Schema.decodeUnknownOption(Schema.Union([
  Schema.TaggedStruct("Find", { session: Schema.String, selector: Schema.String }),
  Schema.TaggedStruct("Show", { session: Schema.String, seq: Schema.Int }),
  Schema.TaggedStruct("Resume", {}),
  Schema.TaggedStruct("SetRecording", { rule: Rule, recording: Schema.Boolean }),
  Schema.TaggedStruct("SetRecording", { tag: Schema.String, recording: Schema.Boolean }),
  Schema.TaggedStruct("MessageSchema", { ...target, tag: Schema.optionalKey(Schema.String) }),
  Schema.TaggedStruct("Dispatch", { ...target, messages: Schema.Array(Schema.Json), within: Schema.Finite })
]))

const record = (x: unknown): x is Record<string, unknown> => typeof x === "object" && x !== null && !Array.isArray(x)

function messageSchema<Msg>(schema: Schema.Codec<Msg, any>, tag: string | undefined) {
  const codec = Schema.toCodecJson(schema)
  const document = Schema.toJsonSchemaDocument(codec)
  const resolve = (s: unknown): Record<string, unknown> | undefined => {
    if (!record(s)) return undefined
    if (typeof s.$ref !== "string") return s
    const name = s.$ref.slice(s.$ref.lastIndexOf("/") + 1).replaceAll("~1", "/").replaceAll("~0", "~")
    return Object.hasOwn(document.definitions, name) ? document.definitions[name] : undefined
  }
  const root = resolve(document.schema)
  const alternatives = root?.anyOf ?? root?.oneOf
  const members: ReadonlyArray<unknown> = Array.isArray(alternatives) ? alternatives : [document.schema]
  const literal = (s: Record<string, unknown> | undefined) => s?.const ?? (Array.isArray(s?.enum) ? s.enum[0] : undefined)
  const tagOf = (member: unknown) => {
    const props = resolve(member)?.properties
    return record(props) ? literal(resolve(props._tag)) : undefined
  }
  const selected = tag === undefined ? members : members.filter((member) => tagOf(member) === tag)
  if (!selected.length) throw new Error(`No message _tag ${tag}. The tags are ${members.map(tagOf).filter(Boolean).join(", ")}.`)

  // Templates use synthetic values, never model data or user-supplied examples.
  // The actual dispatch decoder decides whether each one is ready to send.
  const candidate = (member: unknown, ancestors: Set<object>): unknown => {
    const s = resolve(member)
    if (!s || ancestors.has(s)) return null
    ancestors.add(s)
    try {
      if ("const" in s || Array.isArray(s.enum)) return literal(s) ?? null
      const options = s.anyOf ?? s.oneOf
      if (Array.isArray(options)) return candidate(options[0], ancestors)
      switch (s.type) {
        case "object": {
          const props = s.properties
          return Object.fromEntries((Array.isArray(s.required) ? s.required : []).map((key: string) =>
            [key, candidate(record(props) ? props[key] : undefined, ancestors)]))
        }
        case "array": return Array.isArray(s.prefixItems) ? s.prefixItems.map((item) => candidate(item, ancestors)) : []
        case "boolean": return false
        case "integer": case "number": return s.minimum ?? s.maximum ?? 0
        case "string": return "a".repeat(typeof s.minLength === "number" ? Math.min(s.minLength, 64) : 0)
        default: return null
      }
    } finally {
      ancestors.delete(s)
    }
  }
  const decode = Schema.decodeUnknownEffect(codec)
  const redacted = MessageLog.redactSchema(schema)
  const encodeSafe = redacted === schema ? undefined : Schema.encodeUnknownEffect(Schema.toCodecJson(redacted as Schema.Codec<unknown>))
  return Effect.gen(function*() {
    const examples = yield* Effect.forEach(selected, (member) => Effect.gen(function*() {
      const message = candidate(member, new Set())
      const tag = tagOf(member)
      return yield* decode(message).pipe(Effect.matchEffect({
        onFailure: (error) => Effect.succeed({ tag, invalid: error.message }),
        onSuccess: (value): Effect.Effect<object> => encodeSafe === undefined ? Effect.succeed({ message }) :
          encodeSafe(value).pipe(Effect.match({
            onFailure: () => ({ tag, invalid: "No safely redacted example is available." }),
            onSuccess: (safe) => hasRedaction(safe) ? { message: safe, redacted: true } : { message }
          }))
      }))
    }))
    return { schema: tag === undefined ? document.schema : selected[0], definitions: document.definitions, examples }
  })
}

function hasRedaction(value: Schema.Json): boolean {
  return value !== null && typeof value === "object" &&
    (("~redacted" in value && value["~redacted"] === true) || Object.values(value).some(hasRedaction))
}

export function withDevTools<Model, Msg, Props, R>(
  bridge: Bridge & Connected,
  mount: (commit?: () => void) => Effect.Effect<Renderer.Root<Model, Msg, Props>, never, R>
): Effect.Effect<Renderer.Root<Model, Msg, Props>, never, R | Scope.Scope> {
  return Effect.gen(function*() {
    const scope = yield* Effect.scope
    const ambient = yield* MessageLog.MessageLog
    let root: LiveRoot | undefined
    let connection: { generation: number; scope: Scope.Closeable } | undefined
    let closed = false
    const rules = new Map<string, typeof Rule.Type>()
    let legacy = false
    const notRecording = () => legacy ? Array.from(rules.values(), r => r.tag!) : [...rules.values()]
    const history = bridge.__akDevToolsDispatch ? visualHistory(bridge) : undefined
    let paused: { session: string; seq: number; skipped: string[]; fallbacks: never[]; fellBack: never[] } | null = null
    let picked: Match | undefined
    const send = (channel: "control" | "log", frame: object, generation: number) =>
      bridge.__akDevToolsSend(channel, JSON.stringify(frame), generation)
    const announce = () => {
      if (connection && bridge.__akDevToolsDispatch && root) send("control", {
        _tag: "State", sessions: [root.session], paused, notRecording: notRecording(),
        picks: picked ? [{ ...picked, session: root.session }] : []
      }, connection.generation)
    }
    const resume = () => { if (paused) { history?.resume(); paused = null; announce() } }
    const handle = (raw: unknown, generation: number) => Effect.gen(function*() {
      if (!root || !history || connection?.generation !== generation || !bridge.__akDevToolsDispatch) return yield* Effect.fail("Native control unavailable.")
      const mounted = root
      const parsed = decodeRequest(raw)
      if (parsed._tag === "None") return yield* Effect.fail("Unsupported AppKit request. Available: MessageSchema, Dispatch, Find, Show, Resume, SetRecording.")
      const request = parsed.value
      if ("session" in request && request.session !== mounted.session) return yield* Effect.fail("Not this AppKit session.")
      switch (request._tag) {
        case "Resume": resume(); return null
        case "SetRecording": {
          const rule = "rule" in request ? request.rule : { tag: request.tag }
          if (rule.tag === undefined && rule.component === undefined && rule.path === undefined) return yield* Effect.fail("A rule needs tag, component or path.")
          const key = JSON.stringify([rule.tag, rule.component, rule.path])
          if (!request.recording && rules.size >= 128 && !rules.has(key)) return yield* Effect.fail("AppKit retains at most 128 recording rules.")
          legacy = !("rule" in request)
          if (request.recording) rules.delete(key)
          else rules.set(key, rule)
          announce()
          return notRecording()
        }
        case "Find":
          if (paused) return yield* Effect.fail("Resume before searching live controls.")
          return yield* Effect.try({ try: () => findNative(mounted, bridge, request.selector),
            catch: () => "Use an AppKit tag, *, #identifier, label=exact or text=exact; CSS is not available." })
        case "Show": {
          const shown = yield* Effect.try({ try: () => history.show(request.seq),
            catch: () => `Native render #${request.seq} is unavailable: use a retained completed render in an attached window.` })
          paused = { ...shown, session: mounted.session, seq: request.seq }
          announce()
          return shown
        }
      }
      const instance = mounted.find(request.instance)
      if (!instance) return yield* Effect.fail(`Instance ${request.instance} is no longer mounted.`)
      const schema = instance.component.message
      if (request._tag === "MessageSchema") return yield* messageSchema(schema, request.tag)
      const decode = Schema.decodeUnknownEffect(Schema.toCodecJson(schema))
      const deadline = Date.now() + request.within
      const messages = yield* Effect.forEach(request.messages, (msg, i) =>
        decode(msg).pipe(Effect.mapError(() => `Message ${i} does not match the instance's schema.`)))
      const outcomes: Outcome[] = []
      for (const msg of messages) {
        const left = deadline - Date.now()
        if (left <= 0 || connection?.generation !== generation) break
        const outcome = yield* mounted.dispatch(instance, msg).pipe(Effect.timeoutOrElse({
          duration: left, orElse: () => Effect.succeed({ _tag: "Unknown" } as const)
        }))
        outcomes.push(outcome)
        if (outcome._tag !== "Updated") break
      }
      return { outcomes, paused: paused?.seq ?? null }
    })
    const onControl = (text: string, generation: number) => {
      if (!bridge.__akDevToolsDispatch || !connection || generation !== connection.generation) return
      const envelope = decodeEnvelope(text)
      if (envelope._tag === "None") return
      const { id, request } = envelope.value
      const reply = (ok: boolean, value: unknown) => {
        if (connection?.generation === generation) send("control", { _tag: "Reply", id, ok, value }, generation)
      }
      Effect.runFork(handle(request, generation).pipe(
        Effect.matchCause({ onSuccess: value => reply(true, value), onFailure: cause => {
          // Validation errors can contain the rejected value. Never echo a request or model.
          const failure = cause.reasons.find(reason => reason._tag === "Fail")
          reply(false, failure?._tag === "Fail" && typeof failure.error === "string" ? failure.error : "Native inspector request failed.")
        } }),
        Effect.forkIn(connection.scope)
      ))
    }
    // Replay only already redacted log frames, never control requests or replies.
    // Keep SessionStarted separately to identify even a quiet app on a fresh server.
    const replay = new Map<number, string>()
    let startFrame: string | undefined, cost = 0, dropped = 0
    const logLoss = () => {
      dropped++
      if (dropped === 1 || (dropped & (dropped - 1)) === 0) console.warn(`AppKit DevTools: ${dropped} log frames outside reconnect history`)
    }
    const encoded = yield* MessageLog.makeEncoded(batch => Effect.sync(() => {
      for (const frame of batch) {
        const text = JSON.stringify(frame)
        if (frame._tag === "SessionStarted" && text.length <= 8192) startFrame = text
        else if (text.length <= 128 * 1024) {
          replay.set(frame.seq, text)
          cost += text.length
          for (const [seq, oldest] of replay) {
            if (replay.size <= 256 && cost <= 256 * 1024) break
            replay.delete(seq); cost -= oldest.length; logLoss()
          }
        } else logLoss()
        if (connection) bridge.__akDevToolsSend("log", text, connection.generation)
      }
    }), { maxEntryBytes: 32 * 1024 })
    const lose = () => {
      const previous = connection
      connection = undefined
      if (previous) Effect.runFork(Scope.close(previous.scope, Exit.void))
      resume()
      rules.clear()
      legacy = false
    }
    yield* Effect.addFinalizer(() => Effect.sync(() => {
      closed = true; lose()
      if (bridge.__akDevToolsDispatch) bridge.__akDevToolsObserve(null, null)
      bridge.__akDevToolsClose()
    }))
    bridge.__akDevToolsConnect(onControl, generation => {
      if (closed) return
      lose()
      connection = { generation, scope: Scope.forkUnsafe(scope) }
      send("log", { _tag: "Hello", version: MessageLog.wireVersion, host: "terminal" } satisfies MessageLog.Wire, generation)
      if (startFrame) bridge.__akDevToolsSend("log", startFrame, generation)
      for (const text of replay.values()) bridge.__akDevToolsSend("log", text, generation)
      announce()
    }, generation => { if (connection?.generation === generation) lose() })
    let latest = -1
    const causes = new Map<number, { tag?: string; path: string; component: string }>()
    const log = MessageLog.fanoutAll([ambient, { enabled: true, record(entry) {
      latest = entry.seq
      if (!bridge.__akDevToolsDispatch || !("instance" in entry)) return encoded.record(entry)
      const component = entry.component.definition.name, path = entry.path
      const tag = entry._tag === "Update" && record(entry.message) && typeof entry.message._tag === "string" ? entry.message._tag : undefined
      if (tag !== undefined && entry.causedBy === undefined) {
        causes.set(entry.seq, { tag, path, component })
        if (causes.size > 256) causes.delete(causes.keys().next().value!)
      }
      const cause = entry._tag === "PropsChanged" && entry.causedBy !== undefined ? causes.get(entry.causedBy) : undefined
      for (const rule of rules.values()) {
        const matches = (p: string, c: string, t?: string) => (rule.tag === undefined || rule.tag === t) &&
          (rule.component === undefined || rule.component === c) && (rule.path === undefined || p === rule.path || p.startsWith(rule.path + "/"))
        if (matches(path, component, tag) || rule.tag !== undefined && cause && matches(cause.path, cause.component, cause.tag)) {
          const hidden = { ...entry, excluded: true }
          return encoded.record(hidden)
        }
      }
      encoded.record(entry)
    } }])
    const capture = () => { if (root && latest >= 0) history?.capture(root, latest) }
    const mounted = yield* mount(bridge.__akDevToolsDispatch ? capture : undefined).pipe(Effect.provideService(MessageLog.MessageLog, log))
    root = liveRoot(mounted)
    if (bridge.__akDevToolsDispatch && root) {
      capture()
      bridge.__akDevToolsObserve(contains => {
        if (!root || paused || !connection) return false
        picked = pickNative(root, contains); announce()
        return picked !== undefined
      }, resume)
    }
    announce()
    return mounted
  })
}
