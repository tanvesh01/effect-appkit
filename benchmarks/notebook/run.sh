#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)
cd "$root"
rows=${ROWS:-128}
trace=${TRACE:-0}
suffix=""; case $trace in 0) ;; 1) suffix="-trace";; *) echo 'TRACE must be 0 or 1' >&2; exit 1;; esac
[[ ${INSTRUMENTS:-0} != 1 ]] || suffix="$suffix-instruments"
out="${NOTEBOOK_OUT:-$root/.build/benchmarks/notebook/$rows$suffix}"
sides=(swiftui)
if [[ -n ${BASELINE_WORKSPACE:-}${BASELINE_BINARY:-} ]]; then sides=(baseline swiftui); fi
if [[ -n ${APPKIT_ROOT:-} ]]; then
  appkit=$(cd "$APPKIT_ROOT" && pwd -P)
  [[ $root != "$appkit" && $trace == 0 && ${#sides[@]} == 1 ]] || {
    echo 'AppKit comparison needs a separate checkout and cannot use TRACE or BASELINE_*' >&2; exit 2;
  }
  sides=(appkit swiftui); rows=${ROWS:-64}
  out="${NOTEBOOK_OUT:-$root/.build/benchmarks/notebook}"
fi
mkdir -p "$out"; out=$(cd "$out" && pwd -P)
for side in "${sides[@]}"; do
  dir=$root; [[ $side != appkit ]] || dir=$appkit
  cd "$dir"
  swift build -c release --product EffectCounter >&2
  bin=$(swift build -c release --show-bin-path)
  dest="$out/$side"; app="$dest/NotebookBench.app/Contents"; mkdir -p "$app/MacOS"
  binary=$bin/EffectCounter
  if [[ $side == baseline && -n ${BASELINE_BINARY:-} ]]; then binary=$BASELINE_BINARY; fi
  /usr/bin/plutil -create xml1 -o - - > "$app/Info.plist"
  app_id=$(printf '%s' "$(cd "$dest" && pwd -P)" | shasum -a 256 | cut -c1-12)
  name=NotebookBench
  [[ ${INSTRUMENTS:-0} != 1 ]] || name="NotebookTrace-$app_id"
  cp "$binary" "$app/MacOS/$name"
  for pair in "CFBundleExecutable $name" "CFBundleIdentifier local.effectbench.notebook.$app_id" "CFBundleName $name" 'CFBundlePackageType APPL'; do
    /usr/bin/plutil -insert "${pair%% *}" -string "${pair#* }" "$app/Info.plist"
  done
  /usr/bin/codesign --force --sign - "$dest/NotebookBench.app" >&2
  tmp=$(mktemp -d "$dir/.build/notebook-fixture.XXXXXXXX"); trap 'rm -rf "$tmp"' EXIT
  src=examples/kestrel/workspace.ts; [[ $side != baseline ]] || src=${BASELINE_WORKSPACE:-$src}
  python3 - "$tmp/workspace.ts" "$src" "$rows" "$trace" <<'PY'
from pathlib import Path
import os, re, sys

src = Path(sys.argv[2])
rows = int(sys.argv[3])
if rows < 8:
    sys.exit('ROWS must allow four original tasks and two adjacent filtered Route B tasks')
out = Path(sys.argv[1])
s = src.read_text()
mark = '  task("recipe", "naples", "Write down Rosa’s pasta recipe", "", true)'
if s.count(mark) != 1:
    sys.exit(f'Expected one Naples recipe task in {src.resolve()}')
entries = ''.join(',\n  task("bench-%03d", "naples", "Route %s %03d")' %
                  (i, 'A' if i % 2 else 'B', i) for i in range(1, rows - 3))
# Resolve the workspace's relative imports from the generated entry point.
prefix = os.path.relpath('examples/kestrel', out.parent)
s = re.sub(r'''(from ["'])(\.\.?/)''', lambda m: m[1] + prefix + '/' + m[2], s)
s = s.replace(mark, mark + entries)
if sys.argv[4] == '1':
    launch = 'start(TravelNotebook, {})'
    if s.count(launch) != 1:
        sys.exit('Could not isolate the diagnostic mount')
    probe = os.path.relpath('benchmarks/notebook/trace.ts', out.parent)
    s = s.replace(launch, f'import {{ trace }} from "{probe}"\ntrace(TravelNotebook)')
out.write_text(s)
PY
  bun build "$tmp/workspace.ts" --target=browser --format=iife --conditions=production --minify --outfile="$dest/workspace.js" >&2
  rm -rf "$tmp"; trap - EXIT
done
cd "$out"
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" -parse-as-library "$here/Benchmark.swift" "$here/Frames.swift" "$here/Interactions.swift" -o window-bench
[[ ${PREPARE_ONLY:-0} != 1 ]] || exit 0
./window-bench "${sides[@]}" > samples.pending.csv
mv samples.pending.csv samples.csv
if [[ $trace == 1 ]]; then
  python3 "$here/report.py" samples.csv --trace
elif [[ ${INSTRUMENTS:-0} != 1 ]]; then
  python3 "$here/report.py" samples.csv
fi
