# Effect SwiftUI

Render Effect UI components in native macOS and iOS apps using SwiftUI. Use the `effect-swiftui` npm adapter with the `EffectSwiftUI` Swift package from [this repository](https://github.com/tanvesh01/effect-swiftui). See the [quickstart](https://tanvesh01.github.io/effect-swiftui/docs/quickstart) for installation.

For the SwiftUI API inventory, run `bun run catalog:refresh`. See [catalog inputs, matching rules and coverage evidence](research/swiftui-catalog.md).

![Travel Notebook on macOS and in the iPhone simulator, with the Next Stop widget above the Mac app](docs/public/images/notebook-overview.webp)

**Migrating from Effect AppKit?** The `effect-appkit` npm package and `EffectAppKit` Swift product are deprecated. Existing apps can use the [archived 0.2.x guides](https://tanvesh01.github.io/effect-swiftui/archive/appkit-0.2.x/) and [AppKit 0.2.1 release](https://github.com/tanvesh01/effect-swiftui/releases/tag/0.2.1). SwiftUI is a different renderer: its controls, native registration API and development tools are not drop-in replacements.

This checkout includes built-in Textual Markdown rendering and requires macOS 15+ or iOS 18+. Apps that still target macOS 14 or iOS 17 can stay on 0.6.2.

To run the examples from a source checkout on macOS 15+ with Xcode and Bun:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run demo              # counter, checkbox, slider, keyboard shortcut
bun run demo:watch        # state-preserving TypeScript reload in the counter's Debug window
bun run demo:presets      # a registered SwiftUI leaf
```

With `bun run demo:watch`, increment the counter, change a label in `src/counter.ts`, and save. The same window shows the new label without losing the count. The watcher prints build errors to the terminal and keeps the last good UI running; save a valid edit to recover.

**Embedding hot reload in your own Bun app (0.4.1+):** run `NODE_ENV=development bun run effect-swiftui-bundle-hot src/app.ts dist/bootstrap.js` from the app directory. This installed command builds the JavaScriptCore bootstrap; it does not open a window or watch files. Load the bootstrap once in your Debug host, then feed it each successful application rebuild as in [the example launcher](scripts/watch-counter.sh). If your launcher already calls `node_modules/effect-swiftui/scripts/bundle-hot.ts`, that path ships with the same two arguments.

Label, layout, and handler changes can reload in place when the current model and props still match and mounted children can keep their identities. Keep the same root and export the child components by name so the watcher can match them. Adding a package import, changing mount props, or changing the component so Effect UI cannot reuse its state requires a reset: the watcher reports it and keeps the old preview. Stop and rerun the command to reset the model or pick up changes to Swift, native registrations, or dependencies. The watcher is development-only; supplying a new script to a normal `EffectSwiftUISurface` still replaces its runtime.

**After the counter, copy [Travel Notebook](examples/travel-notebook/workspace.ts)** for a larger macOS app. Run `bun run demo:watch workspace`. TypeScript owns the view tree, state, and style recipes. A native leaf supplies the search field; native containers provide controls such as the synchronized task row around Effect-owned content.

Open **Trip planner** under **From Naples to the Alps** to try the TypeScript style recipes. Check a packing item to update the summary, or move the walking-pace slider to change the suggested route. [See the planner and its controls](docs/docs/notebook/mac.mdx#try-the-trip-planner).

Try **Quick Note** below the reader. Type a title, press Return, then type a body. Press Command-Return or click **Add to Inbox**: the reader opens the note, the draft clears, and its title appears under **Recent Inbox notes**. Add enough notes to scroll, scroll back to an older title, and submit another: the list leaves your place alone. Return to the bottom to follow new notes again. These notes are local to the window; no server or model provider is needed.

The desktop notebook shares TypeScript style recipes across built-in controls. In the watched window, leave an unsent draft, then change a shared fill in the notebook’s tokens. Both consumers should repaint without moving the insertion point. Use **View → Appearance** to switch light/dark without another edit. See [supported style fields and drawing order](docs/docs/guides/swiftui-controls.mdx#style-built-ins-from-typescript).

To try the shared checklist, run `bun run trip:server` in a second terminal, then check “Reserve a bunk near Courmayeur”. Both the queue and the reader reflect the change. The Mac and iPhone examples use the [TypeScript trip client](examples/sync/trip-client.ts) with the Swift host’s HTTP transport.

**Work Brief is an embedding example**, not the template for a TypeScript-authored app: TypeScript drives a registered whole-screen SwiftUI view. To try it, install its backend with `bun install --cwd apps/work-brief/backend --frozen-lockfile --ignore-scripts`, then `bun run work-brief` (Node.js 22.19+). The run script defaults its data directory to `.build/work-brief-home` rather than the original app’s saved briefs.

`effect-swiftui` (TypeScript) runs Effect UI in JavaScriptCore. `EffectSwiftUI` (Swift) translates its host operations into a tree rendered by SwiftUI. To embed it, pass a trusted bundled script to `EffectSwiftUISurface(script:registrations:)`. Registrations supply SwiftUI views for decoded props and send typed events back to Effect; they no longer mount `NSView` instances.

A custom view’s `emit` delivers to its current Effect UI handler. If no handler is listening, or the surface no longer accepts input, the event is discarded without encoding. To measure native `emit` → Effect `update` on your Mac, run `bash benchmarks/events/run.sh` (see [benchmark instructions](benchmarks/README.md)).

For frequent structured events, leaf and container registrations can opt into a reusable [`NativeEventFormat`](docs/docs/guides/swiftui-controls.mdx#send-a-typed-event-without-json). It builds JavaScript values directly; existing registrations keep their JSON encoding.

`start` owns the mounted Effect scope. When the surface disappears or its script changes, input stops and the JavaScript context stays alive until scoped cleanup finishes. A replacement waits for that cleanup. To stop early from JavaScript, call the function returned by `start` and await its promise. With lower-level `mount`, closing either the caller’s scope or the native surface releases the tree; the surface does not close unrelated caller resources.

An unhandled root failure renders a diagnostic in the surface. A child with its own fallback still recovers locally, and a Command error matched to a message remains normal model behavior.

`bun run test` type-checks the adapter, bundles fixtures, and runs the native host tests. `bun run test:windows` exercises the actual counter, notebook, and Work Brief windows; install the backend dependencies first and run from an Accessibility-authorized macOS terminal.

## Inspect a SwiftUI app

From the 0.4.0 checkout, run `bun run devtools` and, in another terminal, `EFFECT_SWIFTUI_DEVTOOLS=inspect bun run demo:watch workspace`. Open `http://127.0.0.1:4774` to inspect the notebook’s component models and messages. Use matching Swift and TypeScript versions; only Debug builds install the inspector.

The [SwiftUI DevTools guide](docs/docs/guides/swiftui-devtools.mdx) covers dispatch mode, simulator picking and the local WidgetKit relay. Keep the unauthenticated server private. Release builds do not install the bridge.

## Local sync demo: Mac notebook, iPhone simulator, and Next Stop widget

Run `bun run trip:server` in one terminal and leave it running. In another, run `bun run pocket:mac` and `bun run pocket:ios`. The signed, three-pane Mac app includes the existing widget. The Mac build uses a local Apple Development identity; `DEVELOPMENT_TEAM` and `IOS_SIMULATOR_UDID` override the defaults.

Check a task in **From Naples to the Alps** on either device. Both apps receive the committed checklist from the Effect server. Add a task to that itinerary on the Mac and it appears on the phone. Other desktop notebooks, filters, and selection stay local. If the server stops, the apps reconnect and get the latest snapshot when it returns; edits aren’t queued offline.

The server listens only on `127.0.0.1:47831` and persists changes in `.build/trip-sync/trip.sqlite`. `TRIP_DB` selects another database. To keep an existing checklist when starting with an empty database, set `TRIP_SEED` to its saved `trip.json`. On later launches the database wins.

Add **Travel Notebook → Next Stop** in the Mac’s Edit Widgets gallery or the iPhone Home Screen gallery. Each open app writes the committed snapshot to its local App Group and requests a reload. The widget can display that snapshot with the app closed; WidgetKit schedules the redraw. It doesn’t keep a server connection.

The desktop reader and companion use the same interactive checklist row. The widget uses its read-only label and the same itinerary heading and progress ring, without running the JavaScript renderer.

This loopback setup is for the iPhone simulator on the same Mac, not a physical iPhone. The simulator doesn’t require a paid signing identity. The app and its widget must use the same `TRIP_APP_GROUP` on each platform.

### Inspect the widget provider

Start DevTools, then run `bun run devtools:widget ios <simulator-UDID>` or `bun run devtools:widget mac`. For a Mac build outside the default demo directory, append the path to `TravelNotebook.app`. Open the widget gallery or add **Next Stop**. Select **Next Stop (iOS provider)** or **Next Stop (macOS provider)** in the timeline. In MCP, use `get_state` on `/NextStopProvider` and read `props`.

The Debug extension saves its latest snapshot or timeline callback in the App Group. The relay sends the callback time, family, preview flag, state, and checklist counts and revision when available. It sends no titles, task IDs, or task text. The relay reports nothing until the provider has run. A provider callback is not proof that the OS displayed the widget. WidgetKit controls scheduling. The extension opens no socket, runs no JavaScript, and accepts no dispatch. The relay reads a local Mac or simulator App Group, not a physical phone.

## Comparing the renderers

The [benchmarks](benchmarks/README.md) include raw samples from a real notebook window as well as isolated renderer updates. They measure different things: input to a changed captured frame versus input through an offscreen layout/display flush.
