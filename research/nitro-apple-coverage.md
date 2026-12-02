# Apple capability checklist: NitroUI vs Effect SwiftUI

**Comparison inputs (2026-12-02).** NitroUI: Margelo [`1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6`][nitro]. Start at the public [renderer][renderer], [renderer/hybrids][hybrids], [navigation][nav] and [documentation index][docs]. Its Apple app renderer uses UIKit on iOS; it is not a macOS reference implementation. Effect: [`2373cf94d3984e81113c7e10dc0d4d19c2067e61`][base] plus `label-ten-omarchy.patch` (SHA-256 `6904963747ba679cbaedaa1f11398652b3c2f76102519602196abbbbbc0095a6`). Relative links target that **patched tree**, not a release. Effect targets macOS 14+ and iOS 17+.

**What counts:** a TypeScript author can request the behavior through the library. **Implemented** covers the stated behavior only. **Partial** names the usable subset. **Missing** means no first-party public binding in the [vocabulary][tags], [native host][host] or [runtime bridge][bridge]. **Platform-specific** identifies a gated behavior, not a requirement on every Apple OS. A host app, custom Swift view, SDK symbol or native default does not establish a TS contract.

| Capability and upstream contract | Effect status at the comparison input |
|---|---|
| Layout and paint: arrange, size, layer and recolor children; [View][view] also exposes gradients, shadows and transforms. | **Partial.** Stacks, frames, padding, alignment, fill, border, clipping and opacity reach [SwiftUI][host]. No flex wrapping, gradient background, box shadow or rotation in the [style wire][style]. |
| [Text][text]: display a string with chosen weight, alignment and line limit; use a bundled font or exact point size. | **Partial.** Verbatim labels, semantic text styles, weight, spacing, truncation and line limits are bound. No bundled font face or point-size prop. [Label modifiers][label] · [style tests][styletest]. |
| [Image factory][factory]: show a named SF Symbol. [Image][image]: show a bundled photo, fit/crop it, and clear the old image when its cell changes identity. | **Implemented** for SF Symbols, including resizing and palette styles ([symbol tests][symbols]). **Missing** for named bitmap assets, file/byte images and visibility-aware loading. `symbolImage` is not a general image source. |
| [MaskedView / NativeMaskedView][mask]: reveal content through the alpha of another view. | **Missing.** A clipped rectangle or stock filled shape cannot use an Effect child as an alpha mask. |
| [TextInput][input]: edit one or many lines, replace text, accept/reject edits, inspect selection and marked ranges, focus/blur. | **Partial.** Normal and secure fields send change/submit strings; the model can reject an edit. The multiline editor accepts focus requests and handles composition. No public selection-range event or synchronous pre-edit transform. **Field focus is missing** on both single-line controls at this input. [Field tests][fields] set native focus themselves; [editor tests][editor] exercise a different control. |
| [ScrollView and its content][scroll]: scroll content in a bounded viewport and choose indicator visibility or iOS inset adjustment. [List][list]: bind visible cells by type/key, move/update records, refresh and anchor a row until the user drags. | **Partial.** Vertical `scroll` can follow appends only at the bottom ([scroll test][scrolltest]). A native `List` shows Effect-owned child rows and sections ([list tests][listtest]). No horizontal list, typed reusable cell data source, pull-to-refresh, item anchor, or indicator controls. Native row reuse is not an author-facing recycling contract. |
| [Gestures][gesture] and [animations][motion]: attach tap, long-press and pan to a view; gate recognition; start, pause or stop a curve/spring animation. | **Partial** for activation: a native button sends `press`, and eligible controls support shortcuts. **Missing** for arbitrary-view recognizers and controllable animations. Disabled controls and automatic SwiftUI animations do not implement those APIs. |
| [Appearance][appearance]: observe or override light/dark. [Controller][controller]: read frame/size and safe-area changes; present a controller or handle keys. | **Partial.** Light/dark palettes adapt natively and button shortcuts work. TS cannot read or override the scheme, observe screen geometry, or own the native scene/window/controller. The host embeds an [Effect surface][host]. |
| [Keyboard][keyboard]: read the overlap of a docked keyboard as it moves; dismiss it and optionally keep the input focused. | **Platform-specific (iOS software keyboard); missing binding.** Layout that SwiftUI adjusts automatically does not report inset values or dismissal completion to Effect. |
| [Stack navigation][stack]: push typed routes, show native titles/back controls, pop on completed native Back, keep the route on a cancelled pop. [Modal options][modal]: present as a sheet, select its initial/allowed heights and grabber. | **Missing** for both stack and sheet. Conditional rendering does not provide a native path. The pending Effect sheet is a smaller contract: one model-controlled presentation with Effect-owned content and exactly one dismissal event for either user or programmatic dismissal. Do not count it as detent support. |
| [Tab navigation][tabs]: switch native tabs by touch or route state; mount lazily and keep each visited tab's stack. Labels, icons and badges belong to routes. | **Missing.** A row of buttons can change a model but provides neither a native tab nor retained per-tab navigation. |
| [SharedElement][shared]: zoom between matching IDs on push/pop. | **Platform-specific (iOS 18+); missing binding.** Nitro falls back to the standard transition on older iOS. Android system Back and Android-only nested scrolling are not Apple gaps. |
| [View registration][renderer] and [native modules][modules]: add a native view, or construct a typed non-view service and call Swift from JS after module preparation. | **Implemented** for named native leaves/containers with decoded props, typed events and Effect-owned children ([registration][registration], [delivery tests][events]). **Missing** for general callable objects and generated module discovery/linking. The [style schema][schema] generates selected bindings, not arbitrary service APIs. |
| [Runtime globals][globals], [networking][network] and [storage][storage]: schedule work, fetch/cancel a response, exchange socket messages, reopen saved typed values by store ID. | **Partial** for runtime: timers, microtasks, logging and elapsed time are installed; no display-refresh scheduler in the [bootstrap][bridge]. **Missing** for public HTTP/WebSocket and persistent key/value services. The Debug inspector socket and example sync store are not application services. Nitro's MMKV module is optional and unencrypted. |
| [Liquid Glass extension][glass]: merge nearby glass views and fall back to plain views when unsupported. | **Platform-specific; missing binding.** Nitro checks [iOS 26 availability and compatibility mode][glassgate]. No corresponding TS material or container; do not raise Effect's deployment floor to match. |

Effect also exposes native controls without a same-named Nitro renderer export: toggle, slider, stepper, gauge, progress, disclosure group and form. Selected leaves accept accessibility hints and some controls accept labels; this is not a VoiceOver audit. See the [control guide][guide].

## Next three library gaps after field focus and sheets

1. **Native navigation stack.** It supplies the route identity and native Back behavior that tabs can reuse. Accept when a model push shows the detail, a completed native pop removes exactly one route, and a cancelled iOS swipe changes nothing. Returning must preserve the parent draft.
2. **Model-selected native tabs.** Keep each visited tab's content alive without keeping removed tabs alive. Accept when a native tab click and a programmatic selection agree, a round trip preserves each tab's route/draft, and removing a tab releases its scope once.
3. **Bundled asset images.** SF Symbols cannot display an app's own artwork. Start with named host-bundle assets, not networking or a new image pipeline. Accept when a non-square fixture fits and crops correctly, and changing to a missing asset never shows the previous bitmap. Test on both Apple targets.

**Evidence limit.** Verified the base and patch hash; applied the patch in a separate worktree. Ran `bun test Tests/compatibility/{list,text-field,symbol-image,style}.test.ts Tests/native-declarations.test.ts`: 30 passed, 0 failed. These are TS/bridge tests. Swift and upstream test links describe coverage in source; no Mac, simulator or device test ran for this checklist.

[nitro]: https://github.com/margelo/nitro-ui/tree/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6
[base]: https://github.com/tanvesh01/effect-swiftui/tree/2373cf94d3984e81113c7e10dc0d4d19c2067e61
[renderer]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/index.ts
[hybrids]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/hybrids.ts
[nav]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-navigation/src/index.ts
[docs]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/meta.json
[view]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/components/View.ts
[text]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/components/text.mdx
[factory]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/specs/Image/ImageFactory.nitro.ts
[image]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/components/Image/Image.tsx
[mask]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/components/MaskedView.tsx
[input]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/components/text-input.mdx
[scroll]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/components/ScrollView.tsx
[list]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/test/list-recycling.test.tsx
[gesture]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/gestures.mdx
[motion]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/animations.mdx
[appearance]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/Appearance.ts
[controller]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-renderer/src/specs/ViewController.nitro.ts
[keyboard]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/keyboard/index.mdx
[stack]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/navigation/index.mdx
[modal]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-navigation/src/StackNavigationOptions.ts
[tabs]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/navigation/components/tab-navigator.mdx
[shared]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/navigation/shared-element-transitions.mdx
[modules]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/native-modules.mdx
[globals]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/runtime.mdx
[network]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/networking.mdx
[storage]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/docs/content/docs/storage.mdx
[glass]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-glass/README.md
[glassgate]: https://github.com/margelo/nitro-ui/blob/1f2bf339e5c8e36a8f0aba4c69b5488320aa6be6/packages/nitro-ui-glass/ios/LiquidGlassSupport.swift
[tags]: ../src/swiftui.ts
[host]: ../Sources/EffectSwiftUI/EffectSwiftUISurface.swift
[bridge]: ../Sources/EffectSwiftUI/EffectSwiftUIRuntime.swift
[style]: ../src/style-wire.ts
[label]: ../Sources/EffectSwiftUI/LabelModifiers.swift
[styletest]: ../Tests/EffectSwiftUITests/StyleTests.swift
[symbols]: ../Tests/EffectSwiftUITests/SymbolImageTests.swift
[fields]: ../Tests/EffectSwiftUITests/TextFieldTests.swift
[editor]: ../Tests/EffectSwiftUITests/MultilineEditorTests.swift
[scrolltest]: ../Tests/EffectSwiftUITests/VerticalScrollTests.swift
[listtest]: ../Tests/EffectSwiftUITests/ListTests.swift
[schema]: ../schema/style.schema.json
[registration]: ../Sources/EffectSwiftUI/NativeViewRegistration.swift
[events]: ../Tests/EffectSwiftUITests/CustomEventDeliveryTests.swift
[guide]: ../docs/docs/guides/swiftui-controls.mdx
