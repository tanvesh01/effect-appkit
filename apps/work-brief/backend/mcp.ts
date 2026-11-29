import { createHash, randomUUID } from "node:crypto"
import { mkdir, readFile, rename, rm, writeFile } from "node:fs/promises"
import { join } from "node:path"
import { Client } from "@modelcontextprotocol/sdk/client/index.js"
import { UnauthorizedError } from "@modelcontextprotocol/sdk/client/auth.js"
import { StreamableHTTPClientTransport, StreamableHTTPError } from "@modelcontextprotocol/sdk/client/streamableHttp.js"
import type { Tool } from "@modelcontextprotocol/sdk/types.js"
import { ConnectorError, forgetOAuth, oauthSession } from "./oauth.ts"
import type { Connector } from "./types.ts"

const linear = "https://mcp.linear.app/mcp/readonly"
const granola = "https://mcp.granola.ai/mcp"
const granolaReads: Record<string, true> = {
  search_meetings: true, search_transcripts: true, list_meetings: true, get_meetings: true,
  get_meeting_transcript: true, get_meeting_attachment: true, query_granola_meetings: true,
  list_meeting_folders: true, list_templates: true, get_agent_brief: true, get_account_info: true
}

// MCP annotations are hints, not authorization. Require an explicit per-connector
// approval, a read-shaped tool, and a trusted server with a read-only credential.
function readName(name: string) {
  if (!/^[a-zA-Z][\w.-]{0,95}$/.test(name)) return false
  const words = name.replace(/([a-z0-9])([A-Z])/g, "$1_$2").toLowerCase().split(/[_.-]+/)
  return /^(get|list|search|read|find|lookup|fetch|count|describe|query)$/.test(words[0]) &&
    !words.some(w => /^(add|alter|and|append|apply|archive|assign|authenticate|call|cancel|change|clear|clone|commit|create|credential|credentials|delete|deploy|destroy|drop|edit|email|eval|exec|execute|generate|grant|graphql|insert|install|invoke|login|logout|merge|modify|move|mutate|mutation|or|patch|password|post|publish|push|put|raw|regenerate|remove|rename|replace|reset|restore|revoke|run|save|secret|secrets|send|set|share|shell|sign|sql|submit|switch|sync|then|token|tokens|transfer|trigger|unarchive|unlink|update|upload|upsert|wipe|write)$/.test(w))
}

function connectorFields(value: Connector): Connector {
  if (!value || typeof value.name !== "string" || typeof value.url !== "string" || typeof value.tokenEnv !== "string" || !Array.isArray(value.tools)) throw new ConnectorError("Incomplete connector. Specify a name, HTTPS endpoint, and read tool names.")
  const name = value.name.trim(), tokenEnv = value.tokenEnv.trim()
  if (!/^[\p{L}\p{N}][\p{L}\p{N} ._-]{0,63}$/u.test(name)) throw new ConnectorError("Use a connector name of up to 64 letters, digits, spaces, hyphens, dots, or underscores.")
  let url: URL
  try { url = new URL(value.url.trim()) } catch { throw new ConnectorError("Enter a valid HTTPS MCP endpoint.") }
  if (url.protocol !== "https:" || url.username || url.password || url.href.includes("?") || url.href.includes("#")) throw new ConnectorError("Use a clean HTTPS MCP endpoint without embedded credentials, query parameters, or fragments.")
  if (url.hostname === "mcp.linear.app" && url.href !== linear) throw new ConnectorError(`Use Linear’s read-only endpoint: ${linear}`)
  if (url.hostname === "mcp.granola.ai" && url.href !== granola) throw new ConnectorError(`Use Granola’s MCP endpoint: ${granola}`)
  if (tokenEnv && !/^[A-Z_][A-Z0-9_]{0,127}$/.test(tokenEnv)) throw new ConnectorError("Enter the uppercase environment variable name, not a bearer token.")
  if (!tokenEnv && url.href !== linear && url.href !== granola) throw new ConnectorError("For custom MCP servers, specify the environment variable containing a scoped read-only bearer token.")
  if (value.tools.some(t => typeof t !== "string")) throw new ConnectorError("Specify exact MCP tool names, one per entry.")
  const tools = [...new Set(value.tools.map(t => t.trim()).filter(Boolean))]
  if (tools.some(t => !readName(t) || (url.href === granola && !Object.hasOwn(granolaReads, t)))) throw new ConnectorError("Only exact read tool names are allowed. Remove write, execution, or wildcard tools and discover eligible names in Settings.")
  return { name, url: url.href, tokenEnv, tools }
}

export async function readConnectors(dir: string): Promise<Connector[]> {
  try {
    const config: unknown = JSON.parse(await readFile(join(dir, "connectors.json"), "utf8"))
    if (!Array.isArray(config)) throw new Error()
    return config.map(connectorFields)
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === "ENOENT") return []
    throw new ConnectorError("Could not read connectors.json. Check its contents and permissions in the Work Brief data directory.")
  }
}

async function saveConnectors(dir: string, connectors: Connector[]) {
  await mkdir(dir, { recursive: true, mode: 0o700 })
  const temporary = join(dir, `.connectors-${randomUUID()}`)
  try {
    await writeFile(temporary, JSON.stringify(connectors) + "\n", { mode: 0o600, flag: "wx" })
    await rename(temporary, join(dir, "connectors.json"))
  } finally { await rm(temporary, { force: true }) }
}

type ReadTool = {
  name: string; description: string; inputSchema: Record<string, unknown>; source: string
  call: (args: Record<string, unknown>) => Promise<string>
}

type ToolSession = { tools: ReadTool[]; close: () => Promise<void> }

function publicError(error: unknown, connector: Connector) {
  if (error instanceof ConnectorError) return error
  const status = error instanceof StreamableHTTPError ? error.code : undefined
  const auth = error instanceof UnauthorizedError || status === 401 || status === 403
  return new ConnectorError(auth
    ? `${connector.name} denied access. Reconnect in Settings${connector.tokenEnv ? " and check the scoped bearer token" : " and authorize the requested read access"}.`
    : `Could not read from ${connector.name}${status ? ` (HTTP ${status})` : ""}. Check the MCP URL, connection, and source permissions, then retry.`)
}

async function openConnector(connector: Connector, mode: "discover" | "connect" | "ask", dir?: string) {
  const interactive = mode !== "ask"
  const token = connector.tokenEnv ? process.env[connector.tokenEnv] : undefined
  if (connector.tokenEnv && !token) throw new ConnectorError(`Set ${connector.tokenEnv} to a scoped read-only bearer token in the application's environment, then reconnect.`)
  if (!token && !dir) throw new ConnectorError("Work Brief has no profile directory for OAuth. Reopen the app and retry.")
  const oauth = token ? undefined : await oauthSession(dir!, connector, interactive)
  const newTransport = () => new StreamableHTTPClientTransport(new URL(connector.url), {
    authProvider: oauth?.provider,
    requestInit: token ? { headers: { Authorization: `Bearer ${token}` } } : undefined,
    fetch: (input, init) => {
      const url = new URL(input)
      if (url.protocol !== "https:" || url.username || url.password) throw new ConnectorError("The MCP server requested an unsafe transport URL.")
      const deadline = AbortSignal.timeout(init?.method === "DELETE" ? 3_000 : 120_000)
      return fetch(url, { ...init, redirect: "manual", signal: init?.signal ? AbortSignal.any([init.signal, deadline]) : deadline })
    }
  })
  const client = new Client({ name: "Work Brief", version: "1.0" })
  let transport = newTransport()
  async function close() {
    oauth?.close()
    try { await transport.terminateSession() } catch { /* Expired servers may already have discarded the session. */ }
    await client.close()
  }
  function ensureNoCredential(text: string) {
    const secrets = token ? [token] : oauth?.secrets() ?? []
    if (secrets.some(s => text.includes(s))) throw new ConnectorError(`${connector.name} returned credential material. The response was discarded; check the endpoint and rotate the credential.`)
  }
  try {
    try { await client.connect(transport) }
    catch (error) {
      if (!oauth || !interactive || !(error instanceof UnauthorizedError)) throw error
      await transport.finishAuth(await oauth.authorizationCode())
      transport = newTransport()
      await client.connect(transport)
    }
    const eligible = new Map<string, Tool>()
    const cursors = new Set<string>()
    let cursor: string | undefined
    do {
      const page = await client.listTools(cursor ? { cursor } : undefined)
      for (const t of page.tools) {
        if (!readName(t.name) || (connector.url === granola && !Object.hasOwn(granolaReads, t.name)) || t.annotations?.readOnlyHint === false || t.annotations?.destructiveHint === true) continue
        // A general-purpose command, HTTP or SQL executor isn't a scoped read tool, whatever its name.
        if (Object.keys(t.inputSchema.properties ?? {}).some(k => /^(command|sql|graphql|script|mutation|method|httpMethod|shell|operation|action)$/i.test(k))) continue
        if (connector.url !== linear && connector.url !== granola && /(?:database|postgres|sqlite|mysql|cypher|dbquery)/i.test(t.name)) continue
        ensureNoCredential(JSON.stringify([t.name, t.description, t.inputSchema]))
        eligible.set(t.name, t)
      }
      cursor = page.nextCursor
      if (cursor && (cursors.has(cursor) || cursors.size >= 100)) throw new ConnectorError(`${connector.name} returned an invalid or excessive MCP tool catalog.`)
      if (cursor) cursors.add(cursor)
    } while (cursor)
    const unavailable = connector.tools.filter(t => !eligible.has(t))
    if (mode !== "discover" && (!connector.tools.length || unavailable.length)) {
      const names = [...eligible.keys()].sort()
      const detail = unavailable.length ? `Unavailable or unsafe: ${unavailable.join(", ")}.` : "Approve at least one exact tool name."
      throw new ConnectorError(`${detail} ${names.length ? `Eligible read tools: ${names.join(", ")}.` : "This source advertised no eligible read tools."}`)
    }
    const tools: ReadTool[] = connector.tools.map(name => {
      const t = eligible.get(name)!
      // Durable model tool names must remain unique and stable across configurations.
      const signature = createHash("sha256").update(JSON.stringify([connector.name, connector.url, name])).digest("hex").slice(0, 16)
      return {
        name: `${name.replaceAll(".", "_").slice(0, 47)}_${signature}`,
        description: t.description || name, inputSchema: t.inputSchema, source: connector.name,
        async call(args) {
          try {
            const result = await client.callTool({ name, arguments: args }, undefined, { timeout: 120_000 })
            if (result.isError) throw new ConnectorError(`${connector.name}: ${name} failed. Check the arguments and read permissions.`)
            const parts: string[] = []
            if (Array.isArray(result.content)) for (const part of result.content) {
              if (part.type === "text") parts.push(part.text)
              else if (part.type === "resource" && typeof part.resource.text === "string") parts.push(part.resource.uri, part.resource.text)
              else if (part.type === "resource_link") parts.push(`${part.name}: ${part.uri}`)
            }
            if (!parts.length && result.structuredContent) parts.push(JSON.stringify(result.structuredContent))
            const text = parts.join("\n")
            ensureNoCredential(text)
            return text.length <= 32000 ? text : `${text.slice(0, 32000)}\n[Source output truncated; narrow the query for more evidence.]`
          } catch (error) { throw publicError(error, connector) }
        }
      }
    })
    if (interactive && oauth) await oauth.commit()
    return { tools, catalog: mode === "discover" ? [...eligible.keys()].sort() : [], close }
  } catch (error) {
    await close()
    throw publicError(error, connector)
  }
}

export async function discover(dir: string, value: Connector): Promise<string[]> {
  const session = await openConnector(connectorFields({ ...value, tools: [] }), "discover", dir)
  try { return session.catalog } finally { await session.close() }
}

export async function connect(dir: string, value: Connector): Promise<void> {
  const connector = connectorFields(value)
  const all = await readConnectors(dir)
  const previous = all.find(c => c.name === connector.name)
  if (previous && (previous.url !== connector.url || previous.tokenEnv !== connector.tokenEnv)) throw new ConnectorError("Disconnect the existing connector before changing its endpoint or authentication.")
  const session = await openConnector(connector, "connect", dir)
  try { await saveConnectors(dir, [...all.filter(c => c.name !== connector.name), connector]) }
  finally { await session.close() }
}

export async function disconnect(dir: string, name: string): Promise<void> {
  const all = await readConnectors(dir)
  const connector = all.find(c => c.name === name)
  if (!connector) throw new ConnectorError("That connector is no longer configured.")
  if (!connector.tokenEnv) await forgetOAuth(dir, connector)
  await saveConnectors(dir, all.filter(c => c !== connector))
}

export async function openTools(connectors: Connector[]): Promise<ToolSession> {
  const sessions: ToolSession[] = []
  const close = async () => { await Promise.all(sessions.map(s => s.close())) }
  try {
    for (const connector of connectors) sessions.push(await openConnector(connectorFields(connector), "ask", process.env.WORK_BRIEF_HOME))
    return { tools: sessions.flatMap(s => s.tools), close }
  } catch (error) { await close(); throw error }
}
