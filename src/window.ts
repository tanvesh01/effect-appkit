import { defineNativeContainer } from "./swiftui.js"

/** macOS only. Mount once per window. Children share the native title bar after the traffic lights. */
export const WindowTitleBar = defineNativeContainer<{ readonly toolbarStyle?: "unified" | "unifiedCompact" }>("EffectSwiftUI.WindowTitleBar")

/** Static host settings, loaded before the JavaScriptCore surface starts. */
export interface WindowConfiguration {
  readonly id: string
  readonly title: string
  readonly width: number
  readonly height: number
  readonly minWidth?: number
  readonly minHeight?: number
  readonly material?: boolean
  readonly appearanceMenu?: boolean
}
