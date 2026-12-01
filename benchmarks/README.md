# Benchmarks

To regenerate the SVG charts from the checked-in CSVs, run `python3 benchmarks/plot.py` from the repository root. This uses only the Python standard library; no Mac, app launch, or permissions are needed.

## Native event delivery (headless)

On macOS 14+ with the Xcode command-line tools, Bun and Python 3, run from the repository root:

```sh
bun install --frozen-lockfile
bash benchmarks/events/run.sh
```

To compare revisions, install the locked Bun dependencies in the baseline checkout too, then run **one copy of the harness** against both. The baseline needs `Sources/EffectSwiftUI`, `Sources/NotebookSync/TripSnapshot.swift`, `src`, `package.json` and the corresponding `node_modules`; it need not contain the benchmark. The runner compiles each checkout's actual Swift sources with `swiftc -O -whole-module-optimization` and bundles its TypeScript host with production conditions. It alternates which build runs first each round.

```sh
BASELINE_ROOT=/path/to/before bash benchmarks/events/run.sh
# Optional separate run: timestamp the event handler instead of update.
PROBE=handler BASELINE_ROOT=/path/to/before bash benchmarks/events/run.sh
# Swift serialization only; no JavaScript bundle or renderer.
PROBE=encode bash benchmarks/events/run.sh
```

Each event starts at the Swift call to a registered custom view's `emit`. The observed event passes through JavaScriptCore and the shipping `makeHost`/`Renderer.mount` path. The first timestamp is a native monotonic clock read called as the **first statement of `update`** (or of the handler in the separate run). The second is the renderer's commit hook, after patching the native label; it includes the first probe's overhead. Neither measurement includes window creation, SwiftUI layout, drawing or display. The fixture checks one entry, one update, one commit and the expected cumulative label for every event. Payloads alternate between two integers, two `{step}` objects, or two revisions of a 32-task snapshot; the handler reads every snapshot field. A separate registered view with no listener receives 32-event batches and must leave those counts and the label unchanged.

`records` and `snapshot` carry the same fields and values. `records` uses compiler-synthesized `Encodable` throughout; `snapshot` uses the notebook’s production encoder. Use `records` to judge gains that do not require changes to an app’s event types.

`PROBE=encode` times the registered view’s default event-encoding closure, from a fresh `RecordBatch` revision to a JSON string. Every result is decoded and checked against the input outside the timer. It writes `.build/benchmarks/events/encode.csv`. A baseline must support lazy event encoding. This probe does not measure JavaScript delivery or direct formats.

Run `PROBE=direct ROUNDS=12 bash benchmarks/events/run.sh` to compare the default registration (`json`), the public typed registration with a reusable `RecordBatch` schema (`format`), and a benchmark-only, hand-written JavaScriptCore builder for that payload (`handwritten`). All three run the same optimized binary, bundle, handler and update. Schema setup is outside the timer; projection and value construction on each `emit` are inside. Before timing, each variant checks the handler's keys, prototypes, array order, types and values against Foundation, including empty and Unicode/NUL cases. Process order rotates across rounds; raw samples replace `direct.csv`.

For this comparison the runner compiles `EffectSwiftUI` and its client as separate optimized Swift modules. The schema imports only the public API; the harness uses `@testable` access for headless delivery instrumentation and the hand-written reference.

`PROBE=matrix` compares the JSON and typed-format paths on six payloads: `scalar`, `picker`, `text`, `nested`, `numbers` and `records`. To compare a library change, point `BASELINE_ROOT` at the version **before** the change and run from the **after** checkout:

```sh
PROBE=matrix ROUNDS=6 bash benchmarks/events/run.sh
PROBE=matrix ROUNDS=6 BASELINE_ROOT=/path/to/before bash benchmarks/events/run.sh
```

The paired run labels the current default transport `json`, the baseline typed format `before`, and the current typed format `after`. Without a baseline the labels are `json` and `format`. For this probe the baseline needs only compatible `Sources/EffectSwiftUI/*.swift` (including the format API and the internals used by the headless harness). Both separately compiled clients use the current checkout’s payloads, schemas, snapshot source and **one shared production JS bundle**; Bun dependencies are needed only in the current checkout.

Before timing, every shape/variant is checked against the Foundation JSON payload at the JS handler. Observed samples measure from native `emit` to entry into the real Effect update and to the subsequent native commit, not just JS value construction. Schema setup, verification and display are outside the timer. Unobserved sends are measured separately in batches. Each shape runs all variants each round: two variants alternate order, and three visit every permutation over six rounds. The summary pools rounds for p50/p95 by shape, endpoint and variant; raw samples replace `.build/benchmarks/events/matrix.csv`.

Defaults per build and payload: `ROUNDS=4`, `WARMUP=64` discarded deliveries and batches per round, `SAMPLES=512` measured deliveries and `max(1, SAMPLES/8)` measured batches per round (integer division). Each round starts a fresh process for each payload/build. Raw CSVs live in `.build/benchmarks/events/{update,handler}.csv` and replace the previous run of that probe. `elapsed_ns` is **nanoseconds for the whole sample**; divide by `events` for per-event time. `json_bytes` is the reference JSON payload size, not measured traffic. The terminal summary reports pooled median and nearest-rank p95 in **µs/event**; for unobserved input these are percentiles of batch averages, not individual event latencies.

## Renderer and notebook measurements

Use a logged-in macOS 14+ desktop, Swift 5.10+ with the macOS SDK and Xcode command-line tools, Bun, and Python 3. `APPKIT_ROOT` must name a **separate** compatible `effect-appkit` checkout with its Travel Notebook example; this repository supplies the SwiftUI side. From this repository's root:

```sh
export APPKIT_ROOT=/absolute/path/to/effect-appkit
(cd "$APPKIT_ROOT" && bun install --frozen-lockfile)
bun install --frozen-lockfile
bash benchmarks/renderer/run.sh                         # 32 rows, 32 measured steps per pass
ROWS=128 SAMPLES=16 bash benchmarks/renderer/run.sh    # larger measured configuration
bash benchmarks/notebook/run.sh                         # optional interactive run
```

Each runner writes `samples.csv` under `.build/benchmarks/{renderer,notebook}/`, replacing only its previous local run. Copy that CSV elsewhere before rerunning to keep it. Fixtures are generated under each checkout's ignored `.build/`; neither runner updates `benchmarks/results/`.

- **Renderer:** An offscreen window alternates a one-checkbox toggle or keyed row reversal through the built-in stack or a custom container. Each case discards eight warm-ups; the second pass reverses renderer order. Patch timing ends at an observed bridge write; total timing includes synchronous layout, display and transaction flush, **not** presentation to a monitor. Bitmap checks and bridge counts verify state changes without timing the checks.
- **Notebook:** This opens and activates real benchmark windows. Grant the driver or its launching terminal **Accessibility** and **Screen Recording** access in System Settings; leave the Mac unlocked and undisturbed. The queue must expose an accessible scrollbar (set *Show scroll bars* to *Always* if necessary). The driver adds 60 local Naples tasks to a generated fixture, sets the scrollbar at 60 Hz, types/removes a filter, and presses a checkbox verified in both panes. ScreenCaptureKit tracks changed frames in the queue crop, capped at 60 Hz. These are capture-based latencies and cadence, not physical display or trackpad measurements.

The samples in `results/` came from the SwiftUI prototype and a **working tree with uncommitted AppKit changes** based on `71a0d5c`, using `@effect/ui` snapshot `82a1750`. Checking out that commit alone does not recreate the measured baseline; current `main` is not a substitute. Results describe those two builds on the measured machine, not a general performance ranking.
