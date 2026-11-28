# Effect AppKit

Write a component in TypeScript using [Effect UI](https://github.com/Effect-TS/ui). Run its model, updates, and effects in JavaScriptCore and render its view with actual macOS controls. SwiftUI can embed the same AppKit surface. No web view, React Native, or Node process runs in the app.

[![Travel Notebook Example: the trip checklist updating in a native Mac window](docs/public/images/kestrel-workspace.gif)](docs/docs/examples/kestrel-workspace.mdx)

## Install in your macOS app

1. **Swift (Xcode):** Choose **File → Add Package Dependencies**, enter `https://github.com/tanvesh01/effect-appkit.git`, select **Exact Version: 0.2.1**, and link the `EffectAppKit` product to your macOS 14+ app target.
2. **TypeScript (npm registry):** From the directory containing your app’s `package.json`, install the [adapter](https://www.npmjs.com/package/effect-appkit), Effect, and the Effect UI preview it supports:

   ```sh
   bun add --exact effect-appkit@0.2.1 effect@4.1.7 'https://pkg.pr.new/Effect-TS/ui/@effect/ui@dec1ca9'
   ```

Commit `bun.lock`. Only `@effect/ui` comes from a preview URL. You don’t need to clone this repo or log in to npm. Bun builds the JavaScript that ships in your app; people running the app don’t install Bun or npm.

Next: [bundle your component and mount it in AppKit or SwiftUI](https://tanvesh01.github.io/effect-appkit/docs/guides/embedding).

## Documentation website

The [documentation website](https://tanvesh01.github.io/effect-appkit/) includes a [quickstart](docs/docs/quickstart.mdx), the travel notebook example, embedding and custom-view guides, an [Effect UI DevTools walkthrough](docs/docs/guides/devtools.mdx), and a [control reference](docs/docs/reference/controls.mdx). To run the Holocron site locally:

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
bun run demo:workspace
```

[Travel Notebook Example](examples/kestrel/) opens **From Naples to the Alps**, a travel notebook with a checklist shared by the queue and the reader. Changes reset when you quit. Watch the [original Cap recording](docs/public/images/kestrel-workspace.mp4) or follow the [walkthrough](docs/docs/examples/kestrel-workspace.mdx).

`bun run build:gallery` builds eight standalone ports of the [upstream examples](https://github.com/Effect-TS/ui/tree/dec1ca9/examples). Open **Counter**, **Counters**, **Uploads**, **Routing**, **File Preview**, **Auth**, **Domains**, or **Virtual List** from `dist/gallery`, for example:

```sh
open "dist/gallery/Counters.app"
```

Each app uses the standard macOS window background. Its TypeScript view opts individual controls into `controlStyle: "glass"` or `"glassProminent"` and uses `h.glass` for grouped controls. See the [control reference](docs/docs/reference/controls.mdx) for platform fallbacks. The bundles embed their JavaScript; no Bun or Node is needed at runtime. They are ad-hoc signed debug builds for local development, not App Store submissions. Run `swift examples/gallery/smoke.swift` from an Accessibility-enabled terminal to exercise the packaged windows.

The gallery retains the library’s opt-in DevTools. With `bun run devtools --dispatch` running, launch an app with `open -n --env EFFECT_APPKIT_DEVTOOLS=dispatch "dist/gallery/Counter.app"` to inspect it and dispatch messages.

The repository includes two TypeScript demos:

- `bun run demo:form` opens a [TypeScript-authored form](src/form.ts) with [native editing and focus](docs/docs/reference/controls.mdx#editable-forms).
- `bun run demo:desktop` opens a second [rendering of the notebook](examples/kestrel/desktop.ts): a TypeScript-authored split workspace with native menus, toolbar, reusable collections, reader and checklist. It needs **no custom registrations**. See the [workspace API](docs/docs/reference/workspace.mdx).

For the smaller built-in controls example, follow the [counter quickstart](docs/docs/quickstart.mdx).

`bun run test` type-checks TypeScript, builds the example bundles, and runs the native Swift package tests. The GitHub Actions workflow runs that same command on macOS. SwiftPM itself does not fetch JavaScript tooling or bundle TypeScript.

## Drive a debug app from an agent

Start the pinned Effect UI DevTools server first (Node and the repo’s dev dependencies are required). In separate terminals:

```sh
# 1. Start the local MCP server, explicitly allowing dispatch.
bun run devtools --dispatch
```

```sh
# 2. Launch a debug build with control enabled.
EFFECT_APPKIT_DEVTOOLS=dispatch bun run demo:workspace
```

Connect an HTTP MCP client to `http://127.0.0.1:4774/mcp`. Ask it to **find the `WorkspaceDemo` root, toggle the Courmayeur booking, verify the task’s `done` field changed, then restore it**. Or run `node examples/kestrel/check-workspace.mjs` against the running demo. No Accessibility permission or simulated clicks are needed.

For read-only inspection, omit `--dispatch` and launch with `EFFECT_APPKIT_DEVTOOLS=inspect`. The timeline is also available at `http://127.0.0.1:4774`. To change ports, pass `--port N` to the server and `EFFECT_APPKIT_DEVTOOLS_PORT=N` to the app. The transport reconnects with bounded log history; it never replays commands.

DevTools is off by default and its sockets are compiled out of release builds. Use only on a trusted machine: the loopback server has no authentication. Schema-checked dispatch targets a mounted component instance, **not** a native control. See the [inspector and native testing guide](docs/docs/guides/devtools.mdx) for native picking, finding, visual history, recording limits and the local `EffectAppKitTesting` Swift driver (`effect-appkit/testing` fixtures).

## Bundle and mount your component

1. At the top of your TypeScript entry, `import "effect-appkit/runtime"` **before importing Effect modules**. JavaScriptCore does not include the browser UTF-8 globals that Effect initializes at import time. Import `component` and `start` from `effect-appkit`, define your component, and call `start(MyComponent, props)`. See the [counter](src/counter.ts) for a complete entry.
2. Build the entry with `bun build src/main.ts --target=browser --format=iife --conditions=production --minify --outfile=dist/main.js`. Add `dist/main.js` to your app target's **Copy Bundle Resources**. Bundle only code you trust. The host is not a sandbox for downloaded scripts.
3. Load the script once, then choose a surface:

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

Register a **leaf** when Swift owns everything inside it. Use a [native container](docs/docs/guides/custom-views.mdx#native-containers-and-kept-children) when Swift supplies the shell and `defineNativeContainer` places renderer-managed children in it. Both registrations are per surface, not global.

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

## Basic controls and platform limits

Start with these six basic views:

| TypeScript view | Native behavior |
| --- | --- |
| `h.stack.children(...)` | Vertical `NSStackView` with ordered children |
| `h.row.children(...)` | Horizontal `NSStackView` with ordered children |
| `h.label.prop("value", text)` or a text child of a stack | Read-only `NSTextField` |
| `h.button.prop("title", text).on("press", message)` | `NSButton` with native target/action |
| `h.checkbox.prop("title", text).prop("checked", bool).on("change", fn)` | Native checkbox; `fn` receives the new boolean state |
| `h.slider.prop("accessibilityLabel", text).prop("value", n).on("change", fn)` | Continuous native slider; `n` and the event payload range from 0 to 1 |

TypeScript can request focus and declare native keyboard shortcuts. See the [control reference](docs/docs/reference/controls.mdx#keyboard-shortcuts-and-focus) for supported controls, editable fields, modifier keys, and focus ownership.

There is no DOM, HTML/CSS mapping, or general browser environment. Unsupported elements and properties are errors, not inert views. The [workspace vocabulary](docs/docs/reference/workspace.mdx) adds native layout, collections, navigation, menus and input regions; this is not a full SwiftUI vocabulary.

For opt-in HTTP streaming, durable Query persistence, app activity/connectivity, deep links and Back/Forward history, see the [native application services guide](docs/docs/guides/services.mdx). These require a Swift grant and an Effect layer, not ambient network or filesystem access.

Version 0.2.1 pins the UI runtime, kit, and inspector to [`dec1ca9`](https://github.com/Effect-TS/ui/tree/dec1ca9f98b9ab7687cd962bf70e488607239fa3). Keep their lockfile entries in sync and exercise native rendering and MCP dispatch before upgrading.

## Releasing npm and SwiftPM together

Merge a PR into `main` that increases the stable `version` in the root `package.json` and updates the exact install versions in this README and the [embedding guide](docs/docs/guides/embedding.mdx). The [release workflow](.github/workflows/release.yml) runs the macOS suite, publishes the npm tarball as `latest` with provenance, then creates the matching SwiftPM tag and GitHub Release at the tested commit. Ordinary merges do not release. No local `npm publish`, `git tag`, or npm token is needed.

**One-time setup:** In [`effect-appkit` package settings](https://www.npmjs.com/package/effect-appkit/access), add a **Trusted Publisher → GitHub Actions**: owner `tanvesh01`, repository `effect-appkit`, workflow filename `release.yml`, environment `release`. Allow **direct `npm publish`**, not just staging. Restrict the `release` environment to `main` in GitHub's environment settings. Configure npm close to the first CI release: a new trust relationship [expires if unused for two days](https://docs.npmjs.com/trusted-publishers/#trusted-publisher-configuration-expiry).

For a rehearsal, run `gh workflow run release.yml --ref main` (or **Actions → Release npm and SwiftPM → Run workflow**); manual runs default to **dry run**. For an intentional publish of a prepared version, use `gh workflow run release.yml --ref main -f publish=true`. If a release stops between npm and GitHub, **rerun the failed run at its original SHA**. The workflow checks the registry tarball before resuming and never moves an existing tag or overwrites a conflicting asset.

## License

[MIT](LICENSE). Get the Swift library from the [GitHub release](https://github.com/tanvesh01/effect-appkit/releases/latest) and the TypeScript adapter from [npm](https://www.npmjs.com/package/effect-appkit).
