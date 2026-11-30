# Effect SwiftUI: notebook rendering and edit latency

**The largest visible win came from changing the notebook's native layout, not the JavaScript engine.** Making the checklist lazy per row rather than per group cut clear-search latency from 372 ms to 145 ms in a real 128-row window. Avoiding redundant Effect and bridge work helped at earlier stages. For developers, editing a label and seeing its new text went from 1.83 s to 0.28 s with a running watcher.

Apple M4, macOS 27.3 arm64, Xcode 27.0, Swift 6.4, Bun 1.3.14, Effect 4.1.7 and `@effect/ui` `82a1750`. Native measurements run Effect in JavaScriptCore; only the explicitly headless model experiment runs it in Bun. No user data or networked notebook server is involved. Medians unless noted. Compare variants within a row, not durations across experiments: the inputs, clocks and endpoints differ.

These are the original paired measurements from the development checkout, not new timings against `main`. The renderer changes do not depend on the debug inspector. Developer feedback describes the companion development-loop branch; the inspector experiment used the separate [DevTools implementation](https://github.com/tanvesh01/effect-swiftui/pull/36). The [library-only PR](https://github.com/tanvesh01/effect-swiftui/pull/40) has its own paired comparison against `main`.

## What changed on screen

Same 128-task fixture and final JavaScript bundle in both release builds; only the checklist layout varied (`VStack` vs `LazyVStack` in `WorkspacePanes.swift`). Effect still owns keyed children and their lifetimes. SwiftUI can now defer offscreen row layout within a large group.

| Input → first changed queue frame | Eager median | Lazy median | Eager p95 | Lazy p95 |
|---|---:|---:|---:|---:|
| Type filter, 128 → 63 rows | 122.70 ms | 102.26 ms | 152.92 ms | 113.31 ms |
| Clear filter, 63 → 128 rows | 372.08 ms | 145.22 ms | 406.40 ms | 157.02 ms |

[Paired window samples](layout-128.csv). Ten observations per action/layout across three ABBA cycles; one warm-up search/clear per process discarded. ScreenCaptureKit sampled a cropped task list at up to 60 Hz. The driver verified the filter via Accessibility. This is input to first changed captured frame, **not** final paint, physical display latency or average frame time. A separate [model-only A/B](window-model.csv) held the lazy layout fixed and showed **no visible win** from the JS change alone: clear was 134 → 152 ms (only two observations per arm).

With 1,000 rows the [optimized window](window-1000.csv) produced one verified search at 290 ms and one clear at 514 ms. Accessibility setup could not complete a matched eager run; there is **no 1,000-row before/after frame claim**. In the [128-row interaction run](window-interactions.csv), a local toggle verified in both panes had median/p95 65.90/72.00 ms (16 samples); scrolling produced 51.85 changed frames/s for 59.91 inputs/s (six sequences). These are current-build reference points, not improvements against a baseline.

The [separate instrumented runs](trace.csv) explain why clear remains costly. At 128 rows, clear created and inserted 65 nodes, sent 9,187 bytes of props, and took 7.34 ms in the Effect renderer flush. At 1,000 it created and inserted 501, sent 503 props writes (66,735 bytes), and took 52.78 ms in the flush, including 14.47 ms inside timed native calls. Updates totaled 0.056 ms and view declarations 4.34 ms on that action. Two measured clears per size. These timings overlap and instrumentation adds cost: do not sum them or subtract them from the uninstrumented frame measurements.

Instruments attached to both release builds. Its SwiftUI update table contained no rows, so this report does not infer a view-body count. The layout result rests on the verified window frames, not a profiler proxy.

## Effect: what changed in the notebook

The real notebook reducer now returns the same model for true no-ops. It reuses its task index, counts and normalized search titles for unchanged inputs, and preserves unchanged task objects across snapshot revisions. Selection still resets the filter and search; an accepted change updates both queue and reader. Stable keys and Effect's existing reconciliation own row lifetimes. None of this changes a Swift event payload or the public library interface.

| Action | 128 tasks: before → after (µs) | 1,000 tasks: before → after (µs) | 1,000 tasks: p95 before → after (µs) |
|---|---:|---:|---:|
| Type a filter | 301 → 94 | 2,207 → 434 | 3,158 → 837 |
| Repeat identical query | 248 → 5 | 1,784 → 12 | 2,252 → 38 |
| Clear filter | 341 → 334 | 2,185 → 2,227 | 4,417 → 4,574 |
| Toggle one local task | 101 → 99 | 430 → 354 | 1,125 → 739 |
| Apply a full synced snapshot with one task toggled | 234 → 167 | 1,111 → 706 | 1,483 → 1,516 |

[Raw model samples](model.csv). Three runs × 15 measured actions per cell, five warm-ups per action/run. Sizes exclude four local tasks. From delivery of an already serialized event to the end of the renderer's scheduled microtask, through the real `Renderer.mount` with a JS-only bridge. Not time to enter `update`, native JSON serialization, drawing or network sync. `baseline` is the original notebook; `plain` is the selected change. The duplicate went from one commit to zero. Clearing at 1,000 still mounts 752 rows: projection reuse does **not** cache rows removed from the tree.

**Trial not kept:** adding `h.lazy` per row (`lazy` in the CSV) helped the 1,000-task local toggle (354 → 299 µs), but made typing (434 → 588 µs) and clearing (2,227 → 2,748 µs) slower than the simpler optimized version. An earlier smaller run gave a different clear result. There is no consistent list-restoration win here.

## Library: avoid crossing into Swift for unchanged label text

A real counter press previously wrote three unchanged label values; now it writes zero. Moving its slider went from three label writes to one and still applied the controlled slider correction. Initial mount wrote three labels in both variants. This optimization is per native label; it does not skip slider/checkbox rollback, focus, custom-prop validation, or event delivery.

| Host operation | Before (ns/write) | After (ns/write) |
|---|---:|---:|
| Repeat same label value | 644 | 174 |
| Change label value | 695 | 715 |
| Repeat equivalent custom props | 665 | 667 |
| Change custom props | 3,564 | 3,542 |

[Host timings](host.csv) · [bridge counts](host-counts.csv) · [decoder trial](decoder.csv). Four alternating rounds, nine batches per variant, 256 writes per batch. These are medians of batch averages in optimized Swift/JSC, not individual-event tail latencies. Changed labels paid a small cost; repeated labels benefited. Custom props still validate and encode before comparing bytes: an object previously sent may have been mutated. Reusing a Swift decoder saved about 28 ns on this payload (1,162 → 1,134 ns/decode); no production decoder change.

## Shipping native tree: clear is still expensive

These runs pair the original notebook and host bundle with the optimized notebook and host in **the same Swift executable**. The event string already exists; the clock covers JSC dispatch, Effect rendering, native props decoding and native tree mutation. Stop when the queue has the expected children. No window or display. Four alternating rounds × six measured samples per case. Input hides all queue rows (unlike the partial filter above).

| Queue size | Action | Median before → after (ms) | p95 before → after (ms) |
|---|---|---:|---:|
| 128 | Filter to zero | 0.425 → 0.361 | 0.762 → 0.459 |
| 128 | Restore all | 2.361 → 2.346 | 3.051 → 2.515 |
| 1,000 | Filter to zero | 2.985 → 2.523 | 5.464 → 2.983 |
| 1,000 | Restore all | 19.934 → 19.351 | 25.673 → 21.547 |

[Raw native-tree samples](native-tree.csv). In a separate counting pass, hiding 1,000 rows removed 1,000 nodes, unregistered 1,000 listeners and sent two props payloads totaling 497 bytes. Restoring them created and inserted 1,000 nodes and sent 134,305 bytes of custom props. The reader and its rows retained identity. Neither the [pinned adapter](https://github.com/Effect-TS/ui/blob/82a1750ad26e2b18e321b9c8a56aea552f54197a/packages/ui/src/internal/runtime.ts#L178-L190) nor the [newer upstream revision examined](https://github.com/Effect-TS/ui/blob/6679263b0b1ee6560c71656d39a2ae559b06a27c/packages/ui/src/internal/runtime.ts#L181-L193) forwards the bulk-remove hook. No bulk speedup is claimed, and bulk removal would not make restoration cheaper.

### Follow-up: restoring rows with only the library changed

`defineNativeView` and `defineNativeContainer` now put props and the optional event handler on one immutable builder using Effect UI's `View.withFields`. Previously adding an event handler copied the builder a second time. No notebook, Swift runtime, validation, wire format, or reconciliation change in this comparison.

| Rows restored | Before median | After median | Before p95 | After p95 |
|---|---:|---:|---:|---:|
| 128 | 2.235 ms | 2.097 ms | 2.470 ms | 3.541 ms |
| 1,000 | 18.092 ms | 17.111 ms | 20.682 ms | 19.930 ms |

[Raw paired samples](restore-library.csv) · [separate bridge counts](restore-library-counts.csv). Both variants ran the same notebook source in the same release Swift/JSC executable. Eight alternating-order rounds × 12 measured restorations, three warm-ups per process. The 1,000-row median improved by **0.98 ms (5.4%)**, with lower medians in six of eight rounds. The 128-row median improved but its tail worsened. The 1,000-row removal control was essentially flat (2.238 → 2.253 ms). The earlier 19.351 ms was from a different run, not the denominator for this comparison. No visible-frame speedup measured here.

Both variants recreated and inserted 1,000 rows and wrote 134,305 UTF-8 bytes of props. The untimed preflight compared restored row order and props to the seeded tree and checked reader identity and removed-node cleanup. Swift-side conversion and insertion trials did not consistently help at 256 rows and were reverted. To reproduce, build baseline bundles in a disposable checkout using the [pre-change host diff](restore-library-baseline.patch), then run `BASELINE_DIR=/path/to/baseline-bundles ROUNDS=8 SAMPLES=12 SIZES='128 1000' bash benchmarks/host-writes/run.sh` from the current tree.

## Developer feedback

| Case | Before → after | What was measured |
|---|---:|---|
| Counter TS edit → new text visible | 1.832 s packaged → 0.512 s relaunched → 0.279 s watching | Three edits per path. ScreenCaptureKit + OCR verified the new text, not just a window appearing. |
| Warm macOS Xcode build | 1.51 s → 1.53 s | Five no-op builds per variant; bundle phase went from 5 executions (38 ms median) to zero |
| Warm iOS Simulator Xcode build | 1.53 s → 1.50 s | Five no-op builds per variant; bundle phase went from 5 executions (37 ms median) to zero |

[Relaunch samples](edit-loop.csv) · [watch samples](watch.csv) · [Xcode timings and bundle hashes](xcode.csv). `bun run demo:relaunch` uses the packaged binary. `bun run demo:watch` pays for packaging once (9.49 s to the first captured text in one run); subsequent edits used the same PID and binary. An intentional syntax error left the last good UI visible; fixing it updated that window. Successful replacements wait for scoped cleanup and reset the Effect model. This watch is Debug-only, not a release script loader.

Xcode skipped bundling on Swift-only edits, rebuilt for transitive changes and changed imports, and tracked its Bun launcher across symlink swaps. Restoring sources reproduced the baseline bundle hashes on both SDKs. **No material whole-build speedup** was established; avoiding the unnecessary phase is the repeatable result.

`bun run test:quick` took 0.67 s locally (one warm run): TypeScript, five host/sync tests, and the mounted notebook identity/selection/snapshot checks. It does not replace native tests. Across [five prior successful CI runs](ci.csv), the full tests and the two Apple builds took medians of 36 s and 115 s, previously sequential. They can now run in parallel; the existing `check` job requires both to succeed. `actionlint` passed. No post-change hosted CI wall time is available; runner queueing and setup are not subtracted to claim a speedup.

## Debug inspector and persistence: separate costs

| Real notebook action, native send → return | Inspector off | Inspect connected | Dispatch connected |
|---|---:|---:|---:|
| Filter 128 synced tasks to half (ms) | 0.670 | 0.786 | 0.771 |
| Clear and restore (ms) | 1.622 | 1.939 | 1.808 |

[DevTools samples](devtools.csv). One optimized, debug-enabled native executable; three rotated passes, 48 samples per cell. The bridge verified synchronous row counts and an uninterrupted connection to a local dispatch-capable server. Events were spaced 125 ms apart. A separate stress run with 8 ms spacing exhausted the inspector’s 1,024-frame send queue and reconnected; those samples were excluded. The inspector numbers are not release frame measurements and do not include server acknowledgement.

[Storage samples](snapshot.csv). Encoding the widget's snapshot and atomically writing a temporary local file took 0.186 / 0.272 / 0.885 ms median for 1 / 128 / 1,000 tasks (72 samples per size); at 1,000 the p95 was 0.977 ms. This does not time App Group lookup, WidgetKit scheduling or iPhone storage. No asynchronous writer or timeline policy change was justified by this probe. No speedup is attributed to unmeasured Work Brief remounts.

## Reproduce

From the repository root, with the locked dependencies installed:

```sh
# Exact original TS notebook source used in the model comparison.
git show 1754f3c0efbf252e3077d73bd05431482bfc1a65:examples/kestrel/workspace.ts > /tmp/notebook-before.ts
WORKSPACE_SOURCE=/tmp/notebook-before.ts NODE_ENV=production bun benchmarks/notebook/model.mjs time 1000 15
NODE_ENV=production bun benchmarks/notebook/model.mjs time 1000 15
SEARCH_ONLY=1 ROWS=128 BASELINE_BINARY=/path/to/eager/EffectCounter bash benchmarks/notebook/run.sh
NODE_ENV=production bun benchmarks/notebook/model.mjs phases 128 10
ROUNDS=4 SAMPLES=6 SIZES='128 1000' bash benchmarks/host-writes/run.sh
# To compare native runs, save micro.js, counter.js and workspace.js from a before run
# in a separate directory, then pass BASELINE_DIR=/path/to/that/directory.
# Snapshot persistence; add INSPECTOR=1 only with #36 and a local dispatch-enabled server.
bash benchmarks/notebook/costs.sh
```

The original audit's library baseline was a working host with DevTools, not an unmodified release. To isolate the same changes in a disposable checkout, apply the [pre-single-copy diff](restore-library-baseline.patch), then the [reverse label-write diff](host-baseline.patch) and use the original notebook source above. The original baseline bundle had SHA-256 `58b86b1c0d009fa040fca68b509ffdf7260ebd0b96cafdeac80d550005e35775`; a checkout without DevTools will not have that hash. Comparisons are local, with small native-window and edit-loop sample counts; p95 values are nearest rank, not confidence intervals. No Android, physical iPhone, or alternative-engine speedup is inferred.
