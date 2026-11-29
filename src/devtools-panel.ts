import * as Inspector from "@effect/ui-devtools/Inspector"
import * as Effect from "effect/Effect"
import * as PubSub from "effect/PubSub"
import * as Queue from "effect/Queue"
import * as Schedule from "effect/Schedule"
import * as Socket from "effect/socket/Socket"
import * as Stream from "effect/Stream"
// The pinned viewer keeps its Overlay and wire decoder private. Import its actual
// distribution rather than forking the UI or reaching through its rendered DOM.
import * as Control from "../node_modules/@effect/ui-devtools/dist/internal/control.js"
import { mountOverlay } from "../node_modules/@effect/ui-devtools/dist/internal/overlay.js"

type NativeMessage = { action: "begin" | "end" } | { action: "highlight"; session: string; instance: number | null }
type NativePick = Control.Picked & {
  readonly control?: { readonly role: string; readonly label: string; readonly value?: string; readonly enabled: boolean }
}
declare global {
  interface Window {
    readonly appKitSession: string
    appKitPicked: (pick: NativePick | null) => void
    readonly webkit: { messageHandlers: { appKit: { postMessage(message: NativeMessage): void } } }
  }
}

const session = window.appKitSession
const bridge = window.webkit.messageHandlers.appKit
let acceptPick: ((pick: Control.Picked | undefined) => void) | undefined
window.appKitPicked = (pick) => {
  if (!acceptPick) return
  if (pick?.session !== session) {
    acceptPick(undefined)
    return
  }
  const snapshot = document.getElementById("native-control")!
  const { control, ...owner } = pick
  snapshot.hidden = !control
  if (control) {
    document.getElementById("control-label")!.textContent = control.label || "Unlabeled control"
    document.getElementById("control-properties")!.textContent = [
      control.role, control.value, control.enabled ? "Enabled" : "Disabled", `Owner: ${pick.path}`
    ].filter(Boolean).join(" · ")
  }
  acceptPick(owner)
}

const pick = Stream.callback<Control.Picked | undefined>((queue) => Effect.acquireRelease(
  Effect.sync(() => {
    acceptPick = (value) => Queue.offerUnsafe(queue, value)
    bridge.postMessage({ action: "begin" })
  }),
  () => Effect.sync(() => {
    acceptPick = undefined
    bridge.postMessage({ action: "end" })
  })
))

Effect.gen(function*() {
  const inspector = Inspector.make()
  const cleared = document.getElementById("cleared")!
  const changes = yield* PubSub.sliding<void>(1)
  let origin: number | undefined
  yield* mountOverlay(document.getElementById("root")!, {
    inspector, origin: () => origin, changes: Stream.fromPubSub(changes), pick,
    open: true, position: () => "BottomRight", fields: [],
    paintable: () => false, paused: () => undefined, failures: () => 0
  }, {
    clear: (id) => Effect.sync(() => {
      inspector.sessions().find((s) => s.id === id)?.clear()
      cleared.hidden = false
    }),
    highlight: (session, instance) => Effect.sync(() => bridge.postMessage({ action: "highlight", session, instance })),
    paint: () => Effect.undefined, resume: Effect.void,
    setOpen: () => Effect.void, setPosition: () => Effect.void, setRecording: () => Effect.void
  })

  // Upstream viewer.mount owns its feed and has no picker hook. Keep its /watch
  // protocol: Held reconciles evictions; Inspector.ingest deduplicates replay.
  const url = Control.socketUrl(document.baseURI, "/watch")
  yield* Effect.gen(function*() {
    const socket = yield* Socket.makeWebSocket(url)
    const pull = yield* Socket.readerString(socket)
    return yield* Effect.forever(Effect.map(pull, (chunks) => {
      let changed = false
      for (const chunk of chunks) {
        const decoded = Control.decodeWatched(chunk)
        if (decoded._tag === "None") continue
        const frame = decoded.value
        if (frame._tag === "Held") {
          if (origin === undefined || frame.sessions.includes(session)) continue
          inspector.remove(session)
          origin = undefined
        } else {
          if (frame._tag === "Hello" || frame.session !== session) continue
          origin ??= frame.at
          inspector.ingest([frame])
        }
        changed = true
      }
      if (changed) {
        if (!cleared.hidden && (origin === undefined || inspector.sessions()[0]?.entries().length)) cleared.hidden = true
        PubSub.publishUnsafe(changes, undefined)
      }
    }))
  }).pipe(Effect.scoped, Effect.retry(Schedule.spaced("1 second")))
}).pipe(Effect.scoped, Effect.provide(Socket.layerWebSocketConstructorGlobal), Effect.runFork)
