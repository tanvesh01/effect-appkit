import { defineNativeContainer } from "./swiftui.js"

/** The first child is the page, the second is kept outside its scrollable safe area. */
export const SafeAreaInset = defineNativeContainer<{ edge: "top" | "bottom"; spacing?: number }>("EffectSwiftUI.SafeAreaInset")
export const MaterialCapsule = defineNativeContainer<{}>("EffectSwiftUI.MaterialCapsule")
/**
 * macOS only. Draws AppKit's sidebar material, blended behind the window, under one child's full frame.
 * With Reduce Transparency on, it draws the opaque window background color instead.
 */
export const SidebarMaterial = defineNativeContainer<{}>("EffectSwiftUI.SidebarMaterial")
