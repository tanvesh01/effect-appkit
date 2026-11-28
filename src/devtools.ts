import * as MessageLog from "@effect/ui/MessageLog"
import type * as Renderer from "@effect/ui/Renderer"
import * as Cause from "effect/Cause"
import * as Effect from "effect/Effect"
import type * as Scope from "effect/Scope"
import * as Schema from "effect/Schema"

export interface DevToolsBridge {
  readonly __akDevToolsDispatch: boolean
  __akDevToolsConnect(onControl: (text: string) => void, onControlOpen: () => void): void
  __akDevToolsSend(channel: "log" | "control", text: string): void
  __akDevToolsClose(): void
}

export function hasDevTools(bridge: Partial<DevToolsBridge>): bridge is DevToolsBridge {
  return typeof bridge.__akDevToolsConnect === "function" && typeof bridge.__akDevToolsSend === "function" &&
    typeof bridge.__akDevToolsClose === "function" && typeof bridge.__akDevToolsDispatch === "boolean"
}

// @effect/ui-devtools 82a1750 keeps its /control schemas private. Implement only
// the requests a native Renderer.Root can actually serve; never claim DOM support.
const Envelope = Schema.Struct({ id: Schema.Number, request: Schema.Unknown })
const decodeEnvelope = Schema.decodeUnknownOption(Schema.fromJsonString(Envelope))
const target = { session: Schema.String, instance: Schema.Number }
const decodeRequest = Schema.decodeUnknownSync(Schema.Union([
  Schema.TaggedStruct("MessageSchema", { ...target, tag: Schema.optionalKey(Schema.String) }),
  Schema.TaggedStruct("Dispatch", { ...target, messages: Schema.Array(Schema.Json), within: Schema.Finite })
]))

type Outcome =
  | { _tag: "Updated" | "Failed"; seq: number }
  | { _tag: "Ignored"; reason: "closed" | "unchanged" }
  | { _tag: "Unknown" }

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
  bridge: DevToolsBridge,
  schema: Schema.Codec<Msg, any>,
  mount: Effect.Effect<Renderer.Root<Model, Msg, Props>, never, R>
): Effect.Effect<Renderer.Root<Model, Msg, Props>, never, R | Scope.Scope> {
  return Effect.gen(function*() {
    const scope = yield* Effect.scope
    const ambient = yield* MessageLog.MessageLog
    let root: Renderer.Root<Model, Msg, Props> | undefined
    let instance: number | undefined
    let controlOpen = false
    let closed = false
    const send = (channel: "log" | "control", frame: object) => bridge.__akDevToolsSend(channel, JSON.stringify(frame))
    const announce = () => {
      if (!closed && bridge.__akDevToolsDispatch && controlOpen && root) {
        send("control", { _tag: "State", sessions: [root.session], paused: null, notRecording: [], picks: [] })
      }
    }

    let observe: ((entry: MessageLog.Entry) => void) | undefined
    const dispatch = (mounted: Renderer.Root<Model, Msg, Props>, id: number, message: Msg): Outcome => {
      if (instance !== id || closed) return { _tag: "Ignored", reason: "closed" }
      // AppKit has no deferred view transitions. Root.send runs update inline;
      // attribute only the exact Dispatch entry, not a Command's subsequent update.
      let outcome: Outcome | undefined
      observe = (entry) => {
        if (entry.session !== mounted.session || !("instance" in entry) || entry.instance !== id || outcome) return
        if (entry._tag === "Update" && entry.source._tag === "Dispatch" && Object.is(entry.message, message)) {
          outcome = { _tag: "Updated", seq: entry.seq }
        } else if (entry._tag === "Failed" && entry.update?.source._tag === "Dispatch" && Object.is(entry.update.message, message)) {
          outcome = { _tag: "Failed", seq: entry.seq }
        }
      }
      try {
        mounted.send(message)
        return outcome ?? { _tag: "Ignored", reason: "unchanged" }
      } catch {
        // An unexpected host exception cannot prove the message was not applied.
        return outcome ?? { _tag: "Unknown" }
      } finally {
        observe = undefined
      }
    }
    const handle = (raw: unknown) => Effect.gen(function*() {
      if (!bridge.__akDevToolsDispatch) return yield* Effect.fail("Native dispatch is disabled.")
      if (!record(raw) || (raw._tag !== "Dispatch" && raw._tag !== "MessageSchema")) {
        return yield* Effect.fail("AppKit supports only MessageSchema and Dispatch for the mounted root.")
      }
      const request = decodeRequest(raw)
      const mounted = root
      if (!mounted || mounted.session !== request.session) return yield* Effect.fail("No AppKit root for that session.")
      if (instance !== request.instance) return yield* Effect.fail(`Instance ${request.instance} is not the mounted AppKit root.`)
      if (request._tag === "MessageSchema") return yield* messageSchema(schema, request.tag)
      const decode = Schema.decodeUnknownEffect(Schema.toCodecJson(schema))
      const messages = yield* Effect.forEach(request.messages, (message, index) =>
        decode(message).pipe(Effect.mapError((error) => `Message ${index} does not decode: ${error.message}`)))
      const deadline = Date.now() + request.within
      const outcomes: Outcome[] = []
      for (const message of messages) {
        if (Date.now() >= deadline) break
        const outcome = dispatch(mounted, request.instance, message)
        outcomes.push(outcome)
        if (outcome._tag !== "Updated") break
      }
      return { outcomes, paused: null }
    })
    const onControl = (text: string) => {
      if (!bridge.__akDevToolsDispatch || closed) return
      const envelope = decodeEnvelope(text)
      if (envelope._tag === "None") return // No valid id to reply to.
      const { id, request } = envelope.value
      const reply = (ok: boolean, value: unknown) => {
        if (!closed) send("control", { _tag: "Reply", id, ok, value })
      }
      Effect.runFork(handle(request).pipe(
        Effect.matchCause({ onSuccess: (value) => reply(true, value), onFailure: (cause) => reply(false, Cause.pretty(cause)) }),
        Effect.forkIn(scope)
      ))
    }
    yield* Effect.addFinalizer(() => Effect.sync(() => {
      closed = true
      bridge.__akDevToolsClose()
    }))
    bridge.__akDevToolsConnect(onControl, () => { controlOpen = true; announce() })
    // Wire v1 has no native host; use its headless (terminal) classification.
    send("log", { _tag: "Hello", version: MessageLog.wireVersion, host: "terminal" } satisfies MessageLog.Wire)
    const encoded = yield* MessageLog.makeEncoded((batch) => Effect.sync(() => {
      for (const frame of batch) send("log", frame)
    }))
    // Mounted can be recorded before Renderer.mount returns its path and session.
    const startup: Array<MessageLog.Mounted | MessageLog.Unmounted> = []
    const lifecycle = (entry: MessageLog.Mounted | MessageLog.Unmounted) => {
      if (!root) startup.push(entry)
      else if (entry.path === root.path && entry.session === root.session) {
        instance = entry._tag === "Mounted" ? entry.instance : undefined
      }
    }
    const log = MessageLog.fanoutAll([ambient, encoded, {
      enabled: bridge.__akDevToolsDispatch,
      record: (entry) => {
        if (entry._tag === "Mounted" || entry._tag === "Unmounted") lifecycle(entry)
        observe?.(entry)
      }
    }])
    root = yield* mount.pipe(Effect.provideService(MessageLog.MessageLog, log))
    for (const entry of startup) lifecycle(entry)
    startup.length = 0
    announce()
    return root
  })
}
