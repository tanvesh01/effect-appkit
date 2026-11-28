# Effect AppKit

Write a component in TypeScript using [Effect UI](https://github.com/Effect-TS/ui). Run its model, updates, and effects in JavaScriptCore and render its view with actual macOS controls. SwiftUI can embed the same AppKit surface. No web view, React Native, or Node process runs in the app.

![A native macOS label and Count: 1 button after an AppKit press](examples/counter.png)

## Run the example

From this directory on a Mac with Xcode and Bun installed:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run bundle:counter
swift run EffectCounter dist/counter.js
```

Click the button. `Increment` goes to the TypeScript component's `update`; the renderer patches the existing `NSButton.title`. Swift does not keep a second count. The full component is in [`src/counter.ts`](src/counter.ts).

`bun run test` type-checks TypeScript, builds the counter bundle, and runs the native Swift package tests. The GitHub Actions workflow runs that same command on macOS. SwiftPM itself does not fetch JavaScript tooling or bundle TypeScript.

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

## Supported views and limits

| TypeScript view | Native behavior |
| --- | --- |
| `h.stack.children(...)` | Vertical `NSStackView` with ordered children |
| `h.label.prop("value", text)` or a text child of a stack | Read-only `NSTextField` |
| `h.button.prop("title", text).on("press", message)` | `NSButton` with native target/action |

There is no DOM, HTML/CSS mapping, network client, or general browser environment. Provide any other APIs your own effects need. Unsupported elements and properties are errors, not inert views. Use this for small native surfaces; text editing, outline views, menus, navigation, and a full SwiftUI vocabulary are not implemented.

The host interface upstream is experimental. This project pins [`@effect/ui` at `82a1750`](https://github.com/Effect-TS/ui/tree/82a1750ad26e2b18e321b9c8a56aea552f54197a); update it together with the lockfile and rerun the native tests.

## Publication

This directory stands alone: no InkDesk paths, resources, or history are needed. It is prepared for local evaluation, **not published or licensed for redistribution yet**. Before a public release, choose a license, add its `LICENSE` and package metadata, and publish only this project. The JavaScript package is marked `private` to prevent an accidental npm release; that does not prevent GitHub or local use.
