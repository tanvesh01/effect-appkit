# Effect AppKit

Write a component in TypeScript using [Effect UI](https://github.com/Effect-TS/ui). Run its model, updates, and effects in JavaScriptCore and render its view with actual macOS controls. SwiftUI can embed the same AppKit surface. No web view, React Native, or Node process runs in the app.

[![Kestrel Workspace: a native three-pane task workspace](docs/public/images/kestrel-workspace.png)](docs/docs/examples/kestrel-workspace.mdx)

## Documentation website

The [Holocron site](docs/) includes a quickstart, an embedding guide, a custom-view walkthrough, and the control reference. Its dependencies are isolated from the native library.

```sh
cd docs
bun install --frozen-lockfile
bun run dev
```

To serve the production build locally, run `bun run build` followed by `bun run start`. Neither command publishes the site.

## Run the examples

From this directory on a Mac with Xcode and Bun installed:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run bundle:counter
swift run EffectCounter dist/counter.js
```

Drag the slider to set a step from 1 to 10. Select **Count down** to subtract instead of add, then click the count button. All three controls send messages to the TypeScript [`Counter`](src/counter.ts); AppKit displays the resulting model.

For a full-window, offline example, run `bun run demo:workspace`. [Kestrel Workspace](docs/docs/examples/kestrel-workspace.mdx) pairs a SwiftUI sidebar, task queue, and document reader with one Effect UI model. The native controls use Liquid Glass when available; changes reset when you quit.

For a complete form and live network-backed view, try [Weather Desk](docs/docs/examples/weather-desk.mdx):

```sh
bun run bundle:weather
swift run EffectCounter dist/weather.js
```

`bun run test` type-checks TypeScript, builds the example bundles, and runs the native Swift package tests. The GitHub Actions workflow runs that same command on macOS. SwiftPM itself does not fetch JavaScript tooling or bundle TypeScript.

## Use in another app

1. Add this folder as a **local Swift package** in Xcode and link the `EffectAppKit` library product. For TypeScript, add the same directory as a local package (`bun add /path/to/effect-appkit`) alongside `effect@4.1.7`. If importing `@effect/ui` directly, install the **same pinned snapshot** as `package.json`; the snapshot isn't a normal npm release.
2. At the top of your TypeScript entry, `import "effect-appkit/runtime"` **before importing Effect modules**. JavaScriptCore does not include the browser UTF-8 globals that Effect initializes at import time. Import `component` and `start` from `effect-appkit`, define your component, and call `start(MyComponent, props)`. See the counter for a complete entry.
3. Build the entry with `bun build src/main.ts --target=browser --format=iife --conditions=production --minify --outfile=dist/main.js`. Add `dist/main.js` to your app target's **Copy Bundle Resources**. Bundle only code you trust. The host is not a sandbox for downloaded scripts.
4. Load the script once, then choose a surface:

```swift
import EffectAppKit

// In the app's throwing resource-loading path:
let script = try String(contentsOf: scriptURL, encoding: .utf8)

// AppKit, on the main actor:
let nativeView = try EffectAppKitView(script: script)
window.contentView = nativeView
// When permanently removing it, call nativeView.close().
```

In a SwiftUI view's `body`, use `EffectAppKitSurface(script: script)`. The wrapper owns mounting and teardown. This is an AppKit renderer embedded in SwiftUI, **not** a TypeScript-to-Swift compiler or an arbitrary SwiftUI view-tree renderer.

## Bring your own native view

Custom views are **leaves**: Effect UI owns their placement and model, while Swift owns everything inside them. They are registered on a surface, not globally. No renderer fork is needed.

Declare the name and the JSON types in TypeScript, then use the factory inside your component's `view`:

```ts
const Presets = defineNativeView<{ selected: number }, { step: number }>("PresetPicker")
// Inside h.stack.children(...):
Presets({ selected: model.step }, event => Message.Choose(event))
```

In Swift, create a `NativeViewRegistration` with the same name. Use `name:make:update:dismantle:` for an `NSView`, or `name:content:` for a SwiftUI view. Pass it in `registrations: [presetPicker]` to `EffectAppKitView` or `EffectAppKitSurface`. Keep registrations stable across SwiftUI updates. Swift decodes the entire props value (`Decodable`) and encodes native events (`Encodable`); both sides must agree on the JSON shape. TypeScript types do not generate Swift types.

The [TypeScript component](src/presets.ts) and its [SwiftUI segmented picker](Sources/EffectCounter/PresetPicker.swift) are a complete example:

```sh
bun run bundle:presets
swift run EffectCounter dist/presets.js
```

Select **5**, then press **Count: 0** to add five. **Hide presets** removes the native view; showing it again creates a fresh instance with the current model.

## Supported views and limits

| TypeScript view | Native behavior |
| --- | --- |
| `h.stack.children(...)` | Vertical `NSStackView` with ordered children |
| `h.row.children(...)` | Horizontal `NSStackView` with ordered children |
| `h.label.prop("value", text)` or a text child of a stack | Read-only `NSTextField` |
| `h.button.prop("title", text).on("press", message)` | `NSButton` with native target/action |
| `h.checkbox.prop("title", text).prop("checked", bool).on("change", fn)` | Native checkbox; `fn` receives the new boolean state |
| `h.slider.prop("accessibilityLabel", text).prop("value", n).on("change", fn)` | Continuous native slider; `n` and the event payload range from 0 to 1 |

There is no DOM, HTML/CSS mapping, network client, or general browser environment. Provide any other APIs your own effects need. Unsupported elements and properties are errors, not inert views. Use this for small native surfaces; text editing, outline views, menus, navigation, and a full SwiftUI vocabulary are not implemented.

The host interface upstream is experimental. This project pins [`@effect/ui` at `82a1750`](https://github.com/Effect-TS/ui/tree/82a1750ad26e2b18e321b9c8a56aea552f54197a); update it together with the lockfile and rerun the native tests.

## License

[MIT](LICENSE). The Swift and TypeScript sources are available in this repository; the JavaScript package is not published to npm.
