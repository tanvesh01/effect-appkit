import { $ } from "bun"
import { type FSWatcher, readFileSync, watch } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"
import * as MessageLog from "@effect/ui/MessageLog"
import * as Schema from "effect/Schema"

const [platform, target] = process.argv.slice(2)
if (platform !== "mac" && platform !== "ios") throw Error("Usage: bun run devtools:widget mac [TravelNotebook.app] | ios [simulator UDID]")
const device = target ?? "booted"
const app = platform === "mac" ? target ?? ".build/pocket-xcode/Build/Products/Debug/TravelNotebook.app" :
  (await $`xcrun simctl get_app_container ${device} local.effectswiftui.tripnotebook app`.text()).trim()
const plist = join(app, platform === "mac" ? "Contents/Info.plist" : "Info.plist")
const group = (await $`plutil -extract TripAppGroup raw ${plist}`.text()).trim()
const directory = platform === "mac" ? join(homedir(), "Library/Group Containers", group) :
  (await $`xcrun simctl get_app_container ${device} local.effectswiftui.tripnotebook ${group}`.text()).trim()
const port = Number(process.env.EFFECT_SWIFTUI_DEVTOOLS_PORT ?? 4774)
if (!Number.isInteger(port) || port < 1 || port > 65535) throw Error("Invalid EFFECT_SWIFTUI_DEVTOOLS_PORT")

// Forward only the provider's diagnostic fields, never the shared trip.json or arbitrary JSON.
const decode = Schema.decodeUnknownSync(Schema.Struct({
  at: Schema.Finite, callback: Schema.Literals(["snapshot", "timeline"]), family: Schema.Literals(["systemSmall", "systemMedium"]),
  state: Schema.Literals(["ready", "notStarted", "unreadable"]), preview: Schema.Boolean,
  revision: Schema.optionalKey(Schema.Int), tasks: Schema.optionalKey(Schema.Int), completed: Schema.optionalKey(Schema.Int)
}))
const session = crypto.randomUUID(), appName = `Next Stop (${platform === "mac" ? "macOS" : "iOS"} provider)`
const filename = "NextStop.devtools.json"
const socket = new WebSocket(`ws://127.0.0.1:${port}/log`)
const send = (frame: MessageLog.Wire) => socket.send(JSON.stringify(frame))
let seq = 0, last: string | undefined
function publish() {
  let text: string
  try { text = readFileSync(join(directory, filename), "utf8") }
  catch (error) { if ((error as NodeJS.ErrnoException).code === "ENOENT") return; throw error }
  if (text === last) return
  const props = decode(JSON.parse(text))
  if (seq === 0) send({ _tag: "SessionStarted", session, seq: ++seq, at: props.at, app: appName })
  const frame = { session, seq: ++seq, at: props.at, component: "NextStopProvider", instance: 0, path: "/NextStopProvider", props }
  send(last === undefined ? { ...frame, _tag: "Mounted", model: null, adopted: false, events: [], commands: [] } : { ...frame, _tag: "PropsChanged" })
  last = text
  console.log(appName, props)
}
let watcher: FSWatcher | undefined
socket.onopen = () => {
  send({ _tag: "Hello", version: MessageLog.wireVersion, host: "terminal" })
  console.log(`Watching ${join(directory, filename)}. Open the widget gallery or add Next Stop.`)
  watcher = watch(directory, (_, name) => { if (name === filename || name === null) publish() })
  publish()
}
socket.onclose = () => { watcher?.close(); console.error(`Disconnected. Start DevTools on port ${port} and rerun the relay.`); process.exitCode = 1 }
