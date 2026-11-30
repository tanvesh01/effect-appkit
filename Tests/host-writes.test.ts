import { expect, test } from "bun:test"
import { makeHost, type Bridge, type NativeNode } from "effect-swiftui"

function fixture() {
  const node = () => ({} as NativeNode) // JSExport objects have opaque identity.
  const writes: [NativeNode, string, string][] = []
  const listeners = new Map<NativeNode, NonNullable<Parameters<Bridge["__suListen"]>[1]>>()
  const bridge: Bridge = {
    __suRoot: node(), __suCreate: node, __suInsert() {}, __suRemove() {},
    __suSet: (...args) => { writes.push(args) },
    __suListen: (n, f) => { if (f) listeners.set(n, f); else listeners.delete(n) }
  }
  return { host: makeHost(bridge), writes, listeners }
}

test("label writes are per-node; removal of the value clears native text once", () => {
  const { host, writes } = fixture(), a = host.createElement("label"), b = host.createElement("label")
  for (const [n, value] of [[a, "Café"], [a, "Café"], [b, "Café"], [a, "駅"], [a, undefined], [a, ""]] as const) {
    host.setProp(n, "value", value)
  }
  expect(() => host.setProp(a, "value", 0)).toThrow(TypeError)
  expect(writes).toEqual([[a, "value", "Café"], [b, "value", "Café"], [a, "value", "駅"], [a, "value", ""]])
})

test("rejected native inputs roll back; removal cancels a pending rollback", async () => {
  const { host, writes, listeners } = fixture()
  for (const [kind, key, wanted, rejected] of [["slider", "value", 0.25, 0.75], ["checkbox", "checked", false, true]] as const) {
    const control = host.createElement(kind)
    host.setProp(control, key, wanted)
    host.setProp(control, "focused", true)
    listeners.get(control)!(rejected)
    await Promise.resolve()
    expect(writes.splice(0)).toEqual([[control, key, String(wanted)], [control, "focused", "true"], [control, key, String(wanted)]])
    listeners.get(control)!(rejected)
    host.remove(control)
    await Promise.resolve()
    expect(listeners.has(control)).toBe(false)
    expect(writes).toEqual([])
  }
})

test("mutating a previously written custom prop is validated and reaches native", () => {
  const { host, writes } = fixture(), n = host.createElement("custom:Task"), props = { done: false }
  host.setProp(n, "props", props)
  host.setProp(n, "props", { done: false })
  props.done = true
  host.setProp(n, "props", props)
  expect(writes).toEqual([[n, "props", '{"done":false}'], [n, "props", '{"done":true}']])
  Object.defineProperty(props, "done", { get: () => true })
  expect(() => host.setProp(n, "props", props)).toThrow(TypeError)
})
