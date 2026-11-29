# Effect SwiftUI renderer prototype

This branch of [Effect AppKit](https://github.com/tanvesh01/effect-appkit) replaces the renderer with SwiftUI on macOS and iOS. It is an experiment, not a new npm release or a drop-in upgrade for `EffectAppKit`. For the released AppKit library, use the [existing releases](https://github.com/tanvesh01/effect-appkit/releases).

Run on macOS 14+ with Xcode and Bun:

```sh
bun install --frozen-lockfile --ignore-scripts
bun run demo              # counter, checkbox, slider, keyboard shortcut
bun run demo:presets      # a registered SwiftUI leaf
```

Try checking “Reserve a bunk near Courmayeur” in the notebook. The task appears in both the queue and the reader; both read the same TypeScript model. For the Work Brief window, install its backend with `bun install --cwd apps/work-brief/backend --frozen-lockfile --ignore-scripts`, then `bun run work-brief` (Node.js 22.19+). The run script defaults its data directory to `.build/work-brief-home` rather than the original app’s saved briefs.

`effect-swiftui` (TypeScript) runs Effect UI in JavaScriptCore. `EffectSwiftUI` (Swift) translates its host operations into a tree rendered by SwiftUI. Demo windows are SwiftUI scenes. To embed, pass a trusted bundled script to `EffectSwiftUISurface(script:registrations:)`. Registrations supply SwiftUI views for decoded props and send typed events back to Effect. There is no AppKit renderer or `NSView` embedding API in this prototype.

`bun run test` type-checks the adapter, bundles fixtures, and runs the native host tests. `bun run test:windows` exercises the actual counter, notebook, and Work Brief windows; install the backend dependencies first and run from an Accessibility-authorized macOS terminal.

## Local sync demo: Mac notebook, iPhone simulator, and Next Stop widget

Run `bun run trip:server` in one terminal and leave it running. In another, run `bun run pocket:mac` and `bun run pocket:ios`. The signed, three-pane Mac app includes the existing widget. The Mac build uses a local Apple Development identity; `DEVELOPMENT_TEAM` and `IOS_SIMULATOR_UDID` override the defaults.

Check a task in **From Naples to the Alps** on either device. Both apps receive the committed checklist from the Effect server. Add a task to that itinerary on the Mac and it appears on the phone. Other desktop notebooks, filters, and selection stay local. If the server stops, the apps reconnect and get the latest snapshot when it returns; edits aren’t queued offline.

The server listens only on `127.0.0.1:47831` and persists changes in `.build/trip-sync/trip.sqlite`. `TRIP_DB` selects another database. To keep an existing checklist when starting with an empty database, set `TRIP_SEED` to its saved `trip.json`. On later launches the database wins.

Add **Travel Notebook → Next Stop** in the Mac’s Edit Widgets gallery or the iPhone Home Screen gallery. Each open app writes the committed snapshot to its local App Group and requests a reload. The widget can display that snapshot with the app closed; WidgetKit schedules the redraw. It doesn’t keep a server connection.

The desktop reader and companion use the same interactive checklist row. The widget uses its read-only label and the same itinerary heading and progress ring, without running the JavaScript renderer.

This loopback setup is for the iPhone simulator on the same Mac, not a physical iPhone. The simulator doesn’t require a paid signing identity. The app and its widget must use the same `TRIP_APP_GROUP` on each platform.

## Comparing the renderers

The [benchmarks](benchmarks/README.md) include raw samples from a real notebook window as well as isolated renderer updates. They measure different things: input to a changed captured frame versus input through an offscreen layout/display flush.

This branch does not port the AppKit DevTools transport, native test driver, services, or controlled text/selection and IME support. It uses the Effect UI preview at `82a1750`, not the newer pin on `main`. The [AppKit documentation](https://tanvesh01.github.io/effect-appkit/) describes the released renderer.
