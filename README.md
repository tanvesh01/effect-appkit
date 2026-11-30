# Effect SwiftUI

Render Effect UI components in native macOS and iOS apps using SwiftUI. Use the `effect-swiftui` npm adapter with the `EffectSwiftUI` Swift package from [this repository](https://github.com/tanvesh01/effect-swiftui). See the [quickstart](https://tanvesh01.github.io/effect-swiftui/docs/quickstart) for installation.

**Migrating from Effect AppKit?** The `effect-appkit` npm package and `EffectAppKit` Swift product are deprecated. [AppKit 0.2.1](https://github.com/tanvesh01/effect-swiftui/releases/tag/0.2.1) remains available for existing apps. SwiftUI 0.3 is a new renderer, not a drop-in replacement. Controlled text/selection and IME, native services, and the AppKit test driver are not ported. DevTools requires the matching Swift and TypeScript code from this checkout, not the published 0.3.0 pair.

To run the examples from a source checkout on macOS 14+ with Xcode and Bun:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run demo              # counter, checkbox, slider, keyboard shortcut
bun run demo:presets      # a registered SwiftUI leaf
```

Try checking “Reserve a bunk near Courmayeur” in the notebook. The task appears in both the queue and the reader; both read the same TypeScript model. For the Work Brief window, install its backend with `bun install --cwd apps/work-brief/backend --frozen-lockfile --ignore-scripts`, then `bun run work-brief` (Node.js 22.19+). The run script defaults its data directory to `.build/work-brief-home` rather than the original app’s saved briefs.

`effect-swiftui` (TypeScript) runs Effect UI in JavaScriptCore. `EffectSwiftUI` (Swift) translates its host operations into a tree rendered by SwiftUI. To embed it, pass a trusted bundled script to `EffectSwiftUISurface(script:registrations:)`. Registrations supply SwiftUI views for decoded props and send typed events back to Effect; they no longer mount `NSView` instances.

`start` owns the mounted Effect scope. When the surface disappears or its script changes, input stops and the JavaScript context stays alive until scoped cleanup finishes. A replacement waits for that cleanup. To stop early from JavaScript, call the function returned by `start` and await its promise. With lower-level `mount`, closing either the caller’s scope or the native surface releases the tree; the surface does not close unrelated caller resources.

An unhandled root failure renders a diagnostic in the surface. A child with its own fallback still recovers locally, and a Command error matched to a message remains normal model behavior.

`bun run test` type-checks the adapter, bundles fixtures, and runs the native host tests. `bun run test:windows` exercises the actual counter, notebook, and Work Brief windows; install the backend dependencies first and run from an Accessibility-authorized macOS terminal.

## Inspect a SwiftUI app

1. Run `bun run devtools`. On the Mac, open `http://127.0.0.1:4774` in a separate browser window. For a window without browser tabs or an address bar, run `open -na "Google Chrome" --args --app=http://127.0.0.1:4774`. MCP clients connect to `http://127.0.0.1:4774/mcp`.
2. In another terminal, run `EFFECT_SWIFTUI_DEVTOOLS=inspect bun run demo`, `EFFECT_SWIFTUI_DEVTOOLS=inspect bun run pocket:mac`, or `EFFECT_SWIFTUI_DEVTOOLS=inspect bun run pocket:ios`. For an Xcode app, set the same variable in the **Debug** Run scheme. Sandboxed Mac apps need outgoing network access.
3. Select the session by app name in the desktop window. The app shows its normal content. `list_instances`, `get_state`, and `list_entries` read the component tree, model, and message history. Each mounted surface has a separate session. Swift-local state inside custom views does not appear in the Effect model.

For control, restart the server with `bun run devtools --dispatch` and launch the app with `EFFECT_SWIFTUI_DEVTOOLS=dispatch`. Select a connected session and instance, call `get_message_schema`, then `dispatch`. For the counter, send `[{"_tag":"Count"}]` and read `get_state`. The native button updates too. `find_instances` searches Effect-owned nodes, not private controls inside custom views. To pick an owner, right-click the app surface on Mac or touch and hold it on iOS, choose **Pick a control**, then select the control. `show_entry` shows a retained rendering of built-in nodes, not a screenshot or a replay of side effects. Use `resume` to return to the live view.

For hover picking on the iPhone simulator, run `bun run devtools:hover` on the Mac and enable **Pick a control** in the simulated app. With the simulator window active, move the mouse without clicking. The hovered native node is outlined; `get_picked` returns its Effect owner. The desktop timeline does not auto-select that row. The helper needs macOS Accessibility access for the launching terminal. It invokes only the debug picker action, never the control's default action. Tap to finish or choose **Cancel pick**. Stop the helper with Ctrl-C.

The default endpoint is loopback. For another port, pass `--port N` to the server and `EFFECT_SWIFTUI_DEVTOOLS_PORT=N` to the client. The iOS simulator can reach the Mac on loopback. On a physical iPhone, loopback points to the phone. Set `EFFECT_SWIFTUI_DEVTOOLS_ORIGIN` in Xcode to a trusted `wss://host[:port]` origin that privately proxies to the Mac server with a certificate the phone trusts. Never expose the unauthenticated server to a public network. Release builds do not install the bridge.

Run `bun run test:devtools` on a Mac with a GUI login to test read-only and dispatch sessions against the pinned MCP server.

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
