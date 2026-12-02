import { expect, test } from "bun:test"
import { makeHost, type Elements, type NativeNode } from "effect-swiftui"

// Type-checked by `bun run check`, including the deliberate representable exclusion.
function hintProps(h: Elements["Tags"], hint: string | undefined) {
  h.label.prop("accessibilityHint", hint)
  h.button.prop("accessibilityHint", hint)
  h.checkbox.prop("accessibilityHint", hint)
  h.slider.prop("accessibilityHint", hint)
  // @ts-expect-error A hint is not a boolean.
  h.button.prop("accessibilityHint", false)
  // @ts-expect-error The editable element is owned by AppKit/UIKit, not SwiftUI.
  h.textEditor.prop("accessibilityHint", hint)
  // @ts-expect-error A layout is not an accessibility element for its children.
  h.stack.prop("accessibilityHint", hint)
}

test("stock AX leaves forward verbatim hint updates and clear with the string bridge sentinel", () => {
  const handle = (): NativeNode => Object.create(null)
  const writes: Array<[NativeNode, string, string]> = []
  const root = handle()
  const host = makeHost({
    __suRoot: root, __suCreate: handle, __suSet: (...write) => { writes.push(write) },
    __suInsert() {}, __suRemove() {}, __suListen() {}
  })
  const key = "accessibilityHint"
  for (const kind of ["button", "checkbox", "slider", "label"]) {
    const node = host.createElement(kind)
    for (const value of ["Shows 50%", "完了", undefined]) host.setProp(node, key, value)
    for (const invalid of [null, 3, false, {}]) expect(() => host.setProp(node, key, invalid)).toThrow(TypeError)
    expect(writes.splice(0)).toEqual([[node, key, "Shows 50%"], [node, key, "完了"], [node, key, ""]])
  }
  for (const kind of ["textEditor", "spacer", "divider", "stack", "row", "scroll", "custom:Card"]) {
    expect(() => host.setProp(host.createElement(kind), key, "hint")).toThrow("unsupported property")
  }
  for (const node of [root, host.createText("text")]) {
    expect(() => host.setProp(node, key, "hint")).toThrow("unsupported property")
  }
  expect(writes).toEqual([])
})
