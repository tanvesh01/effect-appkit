import { defineNativeContainer } from "./swiftui.js"

/** macOS only. Mount once per window. Children share the native title bar after the traffic lights. */
export const WindowTitleBar = defineNativeContainer<{ readonly toolbarStyle?: "unified" | "unifiedCompact" }>("EffectSwiftUI.WindowTitleBar")

const split = defineNativeContainer<{}>("EffectSwiftUI.HSplitView")
/** macOS only. Each direct child is a pane; SwiftUI owns the divider and pane widths. */
export const HSplitView = <Msg = never>() => split<Msg>({})

const subtitle = defineNativeContainer<string>("EffectSwiftUI.WindowSubtitle")
/** macOS only. Apply to the window content. Pass undefined to clear the native subtitle. */
export const WindowSubtitle = <Msg = never>(value?: string) => subtitle<Msg>(value ?? "")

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
