// A real loopback endpoint: break one member of the pair, then provoke a send-queue overflow.
import assert from "node:assert/strict"

const inspect = process.argv.includes("--read-only")
const counts = { "/log": 0, "/control": 0 }
const attempts = new Map()
const fail = error => { console.error(error); process.exit(1) }
const guarded = fn => (...args) => { try { fn(...args) } catch (error) { fail(error) } }
const server = Bun.serve({
  hostname: "127.0.0.1", port: 0,
  fetch: guarded((request, server) => {
    const path = new URL(request.url).pathname
    assert.ok(path === "/log" || (path === "/control" && !inspect), `unexpected endpoint ${path}`)
    const n = ++counts[path]
    assert.ok(n <= (inspect ? 1 : 3), "retried after explicit close")
    if (!server.upgrade(request, { data: { path, n } })) throw new Error("upgrade failed")
  }),
  websocket: {
    open: guarded(ws => {
      const { n, path } = ws.data
      if (!attempts.has(n)) attempts.set(n, { first: new Set(), closed: new Set() })
      attempts.get(n)[path] = ws
    }),
    message: guarded((ws, text) => {
      const { n, path } = ws.data
      const pair = attempts.get(n)
      if (!pair.first.has(path)) {
        // Neither messages still outstanding at disconnect nor a late reply may precede this handshake.
        assert.equal(text, `${path === "/log" ? "hello" : "state"}:${n}`)
        pair.first.add(path)
        if (inspect) ws.send("must-not-dispatch")
        else if (pair.first.size === 2) pair["/control"].send(["defer", "overflow", "finish"][n - 1])
      } else {
        assert.equal(path, "/control")
        assert.equal(text, n === 1 ? "deferred" : "finished", "received stale or unexpected frame")
        assert.notEqual(n, 2)
        pair[n === 1 ? "/log" : "/control"].close(1000, "drop half the pair")
      }
    }),
    close: guarded(ws => {
      const { n, path } = ws.data
      attempts.get(n).closed.add(path)
      if ((inspect || n === 3) && attempts.get(n).closed.size === (inspect ? 1 : 2)) {
        for (const pair of attempts.values()) assert.equal(pair.closed.size, inspect ? 1 : 2)
        // The client closes from onLoss; no scheduled retry may reopen the surface.
        setTimeout(() => { console.log("done"); process.exit(0) }, 500)
      }
    })
  }
})
console.log(server.port)
setTimeout(() => fail(new Error("transport scenario timed out")), 8_000)
