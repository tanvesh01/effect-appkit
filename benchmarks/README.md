# Renderer and notebook benchmarks

To regenerate the SVG charts from the checked-in CSVs, run `python3 benchmarks/plot.py` from the repository root. This uses only the Python standard library; no Mac, app launch, or permissions are needed.

## Run new measurements

Use a logged-in macOS 14+ desktop, Swift 5.10+ with the macOS SDK and Xcode command-line tools, Bun, and Python 3. `APPKIT_ROOT` must name a **separate** compatible `effect-appkit` checkout with the Kestrel notebook; this repository supplies the SwiftUI side. From this repository's root:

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
