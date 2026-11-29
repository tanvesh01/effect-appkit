import { mkdir } from "node:fs/promises"
import { homedir } from "node:os"
import { join, resolve } from "node:path"
import { DatabaseSync } from "node:sqlite"
import * as Schema from "effect/Schema"
import { ask, readBriefs } from "./agent.ts"
import { connect, disconnect, discover, readConnectors } from "./mcp.ts"
import { Request, type Brief, type Connector } from "./types.ts"

process.umask(0o077)
const dir = resolve(process.env.WORK_BRIEF_HOME || join(homedir(), "Library", "Application Support", "Work Brief"))
process.env.WORK_BRIEF_HOME = dir
const response: { briefs: Brief[]; connectors: Connector[]; error: string; discovery?: Connector } = { briefs: [], connectors: [], error: "" }
const message = (error: unknown) => error instanceof Error ? error.message : "Work Brief could not complete the request."

async function dispatch() {
  const chunks: Buffer[] = []
  let length = 0
  for await (const chunk of process.stdin) {
    length += chunk.length
    if (length > 65536) throw new Error("Request is too large.")
    chunks.push(chunk)
  }
  const value: unknown = JSON.parse(Buffer.concat(chunks).toString("utf8"))
  if (!Schema.is(Request)(value)) throw new Error("Unknown or incomplete Work Brief request.")
  if (value.op === "state") return

  // The SQLite write lock covers both connector configuration and Pi's session.
  // The OS releases it even if the native window or its child process crashes.
  const lock = new DatabaseSync(join(dir, "writer.sqlite"))
  try {
    try { lock.exec("BEGIN IMMEDIATE") }
    catch (error) {
      if (error instanceof Error && "errcode" in error && error.errcode === 5) throw new Error("Another request is in progress. Try again when it finishes.")
      throw error
    }
    switch (value.op) {
      case "discover": {
        const connector = { name: value.name, url: value.url, tools: [], tokenEnv: value.tokenEnv }
        response.discovery = { ...connector, tools: await discover(dir, connector) }
        break
      }
      case "connect":
        await connect(dir, { name: value.name, url: value.url, tools: [...value.tools], tokenEnv: value.tokenEnv }); break
      case "disconnect": await disconnect(dir, value.name); break
      case "ask": {
        if (!value.question.trim() || value.question.length > 8000 || !/^[\w-]{1,100}$/.test(value.requestId)) throw new Error("Enter a question of up to 8,000 characters with a valid request ID.")
        const connectors = await readConnectors(dir)
        if (!connectors.length) throw new Error("Connect a read-only source in Settings before asking for a brief.")
        await ask(dir, connectors, value.question.trim(), value.requestId)
        break
      }
    }
  } finally { lock.close() }
}

try {
  await mkdir(dir, { recursive: true, mode: 0o700 })
  await dispatch()
} catch (error) { response.error = message(error) }
try { response.connectors = await readConnectors(dir) } catch (error) { response.error ||= message(error) }
try { response.briefs = await readBriefs(dir) } catch (error) { response.error ||= message(error) }
process.stdout.write(JSON.stringify(response) + "\n")
