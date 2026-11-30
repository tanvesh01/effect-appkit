import { execFile } from "node:child_process"
import { createHash, randomBytes } from "node:crypto"
import { once } from "node:events"
import { createServer } from "node:http"
import { resolve } from "node:path"
import { setTimeout as delay } from "node:timers/promises"
import { promisify } from "node:util"
import { AsyncEntry } from "@napi-rs/keyring"
import type { OAuthClientProvider } from "@modelcontextprotocol/sdk/client/auth.js"
import type { OAuthClientInformationMixed, OAuthTokens } from "@modelcontextprotocol/sdk/shared/auth.js"
import type { Connector } from "./types.ts"

export class ConnectorError extends Error {}

// Both the registration and tokens belong to one connector, endpoint, and app profile.
function keychain(dir: string, connector: Connector) {
  const account = createHash("sha256").update(JSON.stringify([resolve(dir), connector.name, connector.url])).digest("hex")
  return new AsyncEntry("Work Brief MCP", account)
}

function keychainError(): never {
  throw new ConnectorError("Could not access Work Brief MCP credentials. Unlock the macOS login Keychain and retry.")
}

export async function forgetOAuth(dir: string, connector: Connector) {
  await keychain(dir, connector).deleteCredential().catch(keychainError)
}

type Callback = { url: string; code(): Promise<string>; close(): void }

async function loopback(state: string, port: number): Promise<Callback> {
  const server = createServer((request, response) => {
    const address = server.address()
    const host = address && typeof address !== "string" ? `127.0.0.1:${address.port}` : ""
    const params = new URLSearchParams(request.url?.split("?")[1])
    const valid = request.method === "GET" && request.headers.host === host && request.url?.split("?")[0] === "/callback" && params.get("state") === state
    response.writeHead(valid ? 200 : 400, {
      "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store", "Referrer-Policy": "no-referrer", "Connection": "close"
    })
    response.end(valid ? "Return to Work Brief to finish connecting. You may close this tab." : "Invalid authorization callback.")
    if (valid) server.emit("authorization", params.has("error") ? null : params.get("code"))
  })
  server.listen(port, "127.0.0.1")
  await once(server, "listening")
  const result = once(server, "authorization").then(([code]) => typeof code === "string" ? code : null)
  const address = server.address()
  if (!address || typeof address === "string") throw new ConnectorError("Could not start the local OAuth callback.")
  return {
    url: `http://127.0.0.1:${address.port}/callback`,
    async code() {
      const code = await Promise.race([result, delay(180_000, null, { ref: false })])
      if (!code) throw new ConnectorError("Sign-in was declined or timed out. Connect again in Settings.")
      return code
    },
    close() { server.close(); server.closeAllConnections() }
  }
}

type Registration = { redirectUrl: string; client?: OAuthClientInformationMixed; tokens?: OAuthTokens }

export async function oauthSession(dir: string, connector: Connector, interactive: boolean) {
  const entry = keychain(dir, connector)
  const state = randomBytes(32).toString("base64url")
  const json = await entry.getPassword().catch(keychainError)
  let previous: Registration | undefined
  if (json) {
    try { previous = JSON.parse(json) } catch { /* Connecting again replaces a broken grant. */ }
  }
  const oldPort = previous?.redirectUrl?.match(/^http:\/\/127\.0\.0\.1:(\d+)\/callback$/)?.[1]
  if (!oldPort || !previous?.client || !previous.tokens) previous = undefined
  function reconnect(): never { throw new ConnectorError(`Reconnect ${connector.name} in Settings to authorize access.`) }
  let callback: Callback | undefined
  if (interactive) {
    try { callback = await loopback(state, previous ? Number(oldPort) : 0) }
    catch (error) {
      if (!previous || (error as NodeJS.ErrnoException).code !== "EADDRINUSE") throw new ConnectorError("Could not listen on the local OAuth callback. Retry connecting.")
      // The registered port is busy: register a fresh PKCE client on a free port.
      previous = undefined
      callback = await loopback(state, 0)
    }
  }
  const saved: Registration = previous ?? (callback ? { redirectUrl: callback.url } : reconnect())

  let verifier: string | undefined
  let opened = false
  const persist = () => entry.setPassword(JSON.stringify(saved)).catch(keychainError)
  const provider: OAuthClientProvider = {
    redirectUrl: saved.redirectUrl,
    clientMetadata: {
      client_name: "Work Brief", redirect_uris: [saved.redirectUrl], grant_types: ["authorization_code", "refresh_token"],
      response_types: ["code"], token_endpoint_auth_method: "none"
    },
    state: () => state,
    clientInformation: () => saved.client,
    saveClientInformation: async client => { saved.client = client; if (!interactive) await persist() },
    tokens: () => saved.tokens,
    saveTokens: async tokens => { saved.tokens = tokens; if (!interactive) await persist() },
    saveCodeVerifier: value => { verifier = value },
    codeVerifier: () => verifier ?? reconnect(),
    invalidateCredentials: scope => {
      if (scope === "all" || scope === "client") delete saved.client
      if (scope === "all" || scope === "tokens") delete saved.tokens
      if (scope === "all" || scope === "verifier") verifier = undefined
    },
    async redirectToAuthorization(url) {
      if (!callback || opened) return reconnect()
      if (url.protocol !== "https:" || url.username || url.password) throw new ConnectorError("The provider returned an unsafe sign-in URL.")
      if (new URL(connector.url).hostname === "mcp.linear.app") url.searchParams.set("scope", "read")
      opened = true
      await promisify(execFile)("/usr/bin/open", [url.href]).catch(() => { throw new ConnectorError("Could not open your browser for sign-in. Try connecting again.") })
    }
  }
  return {
    provider,
    async authorizationCode() { return callback && opened ? callback.code() : reconnect() },
    commit: persist,
    close: () => callback?.close(),
    secrets: () => [saved.tokens?.access_token, saved.tokens?.refresh_token, saved.tokens?.id_token,
      saved.client && "client_secret" in saved.client ? saved.client.client_secret : undefined, verifier].filter((s): s is string => typeof s === "string" && s.length > 0)
  }
}
