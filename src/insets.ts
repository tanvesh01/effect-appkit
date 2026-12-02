import { defineNativeContainer } from "./swiftui.js"

/** The first child is the page, the second is kept outside its scrollable safe area. */
export const SafeAreaInset = defineNativeContainer<{ edge: "top" | "bottom"; spacing?: number }>("EffectSwiftUI.SafeAreaInset")
export const MaterialCapsule = defineNativeContainer<{}>("EffectSwiftUI.MaterialCapsule")
