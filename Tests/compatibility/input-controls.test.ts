import { expect, test } from "bun:test"
import { makeHost } from "effect-swiftui"

test("stock styles and fractional slider settings validate before writing and clear independently", () => {
  const writes: string[] = []
  const node = () => Object.create(null)
  const host = makeHost({ __suRoot: node(), __suCreate: node, __suSet: (_, __, wire) => { writes.push(wire) },
    __suInsert() {}, __suRemove() {}, __suListen() {} })
  for (const [kind, key, valid, invalid] of [
    ["checkbox", "toggleStyle", "button", "plain"], ["progress", "progressViewStyle", "circular", "switch"],
    ["gauge", "gaugeStyle", "accessoryCircularCapacity", "circular"], ["secureField", "textFieldStyle", "squareBorder", "bordered"],
    ["stepper", "controlSize", "mini", "medium"]
  ] as const) {
    const node = host.createElement(kind)
    host.setProp(node, key, valid)
    expect(() => host.setProp(node, key, invalid)).toThrow(TypeError)
    host.setProp(node, key, undefined)
    expect(writes.splice(0)).toEqual([valid, ""])
  }
  const slider = host.createElement("slider")
  host.setProp(slider, "value", -2.5)
  host.setProp(slider, "step", 0.5)
  host.setProp(slider, "bounds", { lower: -4, upper: 2 })
  host.setProp(slider, "step", undefined)
  host.setProp(slider, "bounds", undefined)
  expect(writes.splice(0)).toEqual(["-2.5", "0.5", '{"lower":-4,"upper":2}', "", ""])
  for (const [key, invalid] of [["step", -0.5], ["step", NaN], ["value", Infinity], ["bounds", { lower: 1, upper: 1 }],
    ["bounds", { lower: -Number.MAX_VALUE, upper: Number.MAX_VALUE }]] as const) {
    expect(() => host.setProp(slider, key, invalid)).toThrow(TypeError)
  }
  expect(writes).toEqual([])
})
