// Inspect the exact frames written by JavaScriptCore's MessageLog to the native /log socket.
// A missing edit or serialization error must not pass just because it omitted the string.
const server = Bun.serve({
  hostname: "127.0.0.1", port: 0,
  fetch(request, server) {
    if (new URL(request.url).pathname === "/log" && server.upgrade(request)) return
    return new Response(null, { status: 404 })
  },
  websocket: {
    message(_socket, raw) {
      const text = raw.toString()
      if (text.includes("wire-test-canary")) {
        console.error("Plaintext secure edit escaped into the log")
        process.exit(1)
      }
      const frame = JSON.parse(text)
      if (frame._tag === "Update" && frame.message?._tag === "Secret") {
        if (frame.message.value?.["~redacted"] !== true || frame.model?.secret?.["~redacted"] !== true) {
          console.error("Expected redaction markers for both the edit message and model")
          process.exit(1)
        }
        console.log("redacted")
      }
    }
  }
})
console.log(server.port)
setTimeout(() => { console.error("Timed out awaiting a secure-edit log frame"); process.exit(1) }, 8000)
