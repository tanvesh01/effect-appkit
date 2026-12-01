import { expect, test } from "bun:test"
import { build } from "@effect/ui/View"
import { defineNativeContainer, defineNativeView } from "effect-swiftui"

test("custom declarations keep their own props and optional handler", () => {
  for (const custom of [defineNativeView<number, string>("Leaf"), defineNativeContainer<number, string>("Layout")]) {
    const receive = (event: string) => event
    const first = custom(1, receive)
    const second = build(custom(2), [])
    const original = build(first, [])
    expect(original.props).toEqual({ props: 1 })
    expect(original.handlers.event).toBe(receive)
    expect(second.props).toEqual({ props: 2 })
    expect(second.handlers.event).toBeUndefined()
  }
})
