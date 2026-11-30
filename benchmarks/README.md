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

### JavaScriptCore vs. Hermes on macOS

```sh
bash benchmarks/events/engines/run.sh
```

This downloads the pinned React Native Hermes V1 release framework and compiler into `.build/benchmarks/hermes`. Both engines get the same production-bundled Effect fixture and the same JSON payloads. JavaScriptCore loads the source; Hermes runs optimized bytecode compiled from that source. The shared headless bridge keeps the renderer and `makeHost` but doesn't create SwiftUI views. The timer starts at native string conversion, after Swift's `JSONEncoder`, and stops at handler entry or the first line of `update` in separate runs. This is neither shipping SwiftUI bridge timing nor an iPhone result.

Every shape is checked against Foundation before timing; every delivery must update the model, patch the label, and commit once. The runner alternates engine order and writes p50/p95 samples to `.build/benchmarks/hermes/engines.csv`. Override `ROUNDS`, `SAMPLES`, and `WARMUP` to change the defaults of 8, 512, and 96.

Run `SUITE=workflows bash benchmarks/events/engines/run.sh` for app-like interactions instead of payload probes. The notebook-style workloads type and erase a task search (editing a list of up to 128 items), then in a separate process toggle tasks between open and completed sections of a keyed list. The form workload submits a draft, renders a saving state, and uses an asynchronous Effect command to save it in memory and render confirmation. No disk, network, or SwiftUI drawing is timed.

This suite reports native handoff to the first Effect `update` and to the final renderer commit, taken on the same event. Preflight verifies rendered rows and keyed node identity, and checks both form states. Defaults are eight rounds with 120 samples and 24 warm-ups per workflow and engine. Raw measurements are in `.build/benchmarks/hermes/workflows.csv`.

To measure the same workflows through the **shipping Swift bridge**, run:

```sh
bash benchmarks/events/engines/native.sh
BASELINE_ROOT=/path/to/before bash benchmarks/events/engines/native.sh
```

This uses the same Effect bundle for both builds and includes Swift event encoding and mutations of the native node tree. It does not create a window or measure SwiftUI layout or drawing. `BASELINE_ROOT` only needs compatible `Sources/EffectSwiftUI` sources. Preflight verifies the native tree, including child order and identity across keyed moves. Raw samples are in `.build/benchmarks/native-workflows/samples.csv`.

To compare changes in the TypeScript host alone, save the previous run's `workflows.js` and pass its path as `BASELINE_BUNDLE`. Both bundles then run in the same Swift executable.

## Renderer and notebook measurements

The [notebook pipeline report](results/notebook-pipeline/report.md) separates Effect processing, native writes, window frames and developer feedback, with raw samples for each. Use a logged-in Mac, the macOS SDK, Bun and Python 3 for the window runner. No AppKit checkout is needed to measure SwiftUI.

```sh
NODE_ENV=production bun benchmarks/notebook/model.mjs time 1000 15  # Effect; no Swift
bash benchmarks/host-writes/run.sh                                 # shipping native tree; no window
bash benchmarks/notebook/costs.sh                                  # decoder and snapshot file costs; no DevTools
ROWS=128 bash benchmarks/notebook/run.sh                           # actual window
ROWS=128 BASELINE_WORKSPACE=/path/to/old/workspace.ts bash benchmarks/notebook/run.sh
```

For Effect phase diagnostics, replace `time` with `phases`; for the window trace, set `TRACE=1`. Keep diagnostic runs separate from headline timings. The window runner writes `.build/benchmarks/notebook/<rows>[-trace]/samples.csv`; the host runner writes `.build/benchmarks/host-writes/`. Copy samples before repeating a run.

For the historical AppKit/SwiftUI notebook comparison, install dependencies in both checkouts, then run `APPKIT_ROOT=/path/to/compatible/effect-appkit bash benchmarks/notebook/run.sh`. This defaults to 64 rows and writes `.build/benchmarks/notebook/samples.csv`.

`costs.sh` writes `.build/benchmarks/notebook-costs/snapshot.csv` without any server. The historical inspector comparison requires the separate #36 integration and a running local dispatch-enabled DevTools server; only in that configuration, use `INSPECTOR=1 bash benchmarks/notebook/costs.sh`.

- **Renderer:** `APPKIT_ROOT=/path/to/compatible/effect-appkit bash benchmarks/renderer/run.sh` compares SwiftUI and AppKit in an offscreen window. It alternates a checkbox toggle or keyed row reversal through a built-in stack or custom container. Bitmap checks verify changes. The endpoint includes layout, display and transaction flush, not presentation to a monitor.
- **Notebook:** The driver opens real windows. Grant the launching terminal Accessibility and Screen Recording access; leave the Mac unlocked and undisturbed. The default fixture has 128 Naples tasks (`ROWS` includes the four original tasks). The driver scrolls the queue, applies and removes a filter, and edits a task visible in both panes. ScreenCaptureKit samples changed pixels in a queue crop at up to 60 Hz; it does not measure the physical display.

The historical `results/notebook-window.csv` and `results/renderer-*.csv` came from the SwiftUI prototype and a **working tree with uncommitted AppKit changes** based on `71a0d5c`, using `@effect/ui` snapshot `82a1750`. Checking out that commit alone does not recreate the measured AppKit baseline. Those files are separate from the [SwiftUI pipeline measurements](results/notebook-pipeline/report.md).
