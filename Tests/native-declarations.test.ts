import { expect, test } from "bun:test"
import { build } from "@effect/ui/View"
import { defineNativeContainer, defineNativeView, Menu, Picker } from "effect-swiftui"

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

test("chrome rejects ambiguous actions, unnamed controls and an absent selection", () => {
  const item = { id: "a", title: "Archive" }
  const menu = (items: typeof item[], title = "Actions") => Menu({ title, items }, id => id)
  expect(() => menu([item, { ...item, title: "Other" }])).toThrow(/unique/)
  expect(() => menu([{ ...item, title: " " }])).toThrow(/titles/)
  expect(() => menu([item], "")).toThrow(/title/)
  expect(() => Picker({ title: "Folder", selection: "b", items: [item] }, id => id)).toThrow(/selection/)
})
