#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)
appkit=$(cd "${APPKIT_ROOT:?Set APPKIT_ROOT to a separate AppKit checkout}" && pwd -P)
[[ $root != "$appkit" ]] || { echo 'APPKIT_ROOT must be a separate checkout' >&2; exit 1; }
out="$root/.build/benchmarks/notebook"
for side in appkit swiftui; do
  dir=$root; [[ $side == swiftui ]] || dir=$appkit
  cd "$dir"; swift build -c release --product EffectCounter >&2
  bin=$(swift build -c release --show-bin-path)
  dest="$out/$side"; app="$dest/NotebookBench.app/Contents"; mkdir -p "$app/MacOS"
  cp "$bin/EffectCounter" "$app/MacOS/NotebookBench"
  /usr/bin/plutil -create xml1 -o - - > "$app/Info.plist"
  for pair in 'CFBundleExecutable NotebookBench' "CFBundleIdentifier local.effectbench.$side.notebook" 'CFBundleName NotebookBench' 'CFBundlePackageType APPL'; do
    /usr/bin/plutil -insert "${pair%% *}" -string "${pair#* }" "$app/Info.plist"
  done
  /usr/bin/codesign --force --sign - "$dest/NotebookBench.app" >&2
  tmp=$(mktemp -d "$dir/.build/notebook-fixture.XXXXXXXX"); trap 'rm -rf "$tmp"' EXIT
  python3 - "$tmp/workspace.ts" <<'PY'
from pathlib import Path
import os, re, sys

# The two checkouts may use different directory names for the notebook.
entries = list(Path('examples').glob('*/workspace.ts'))
if len(entries) != 1:
    sys.exit(f'Expected one examples/*/workspace.ts in {Path.cwd()}, found {entries}')
src = entries[0]
out = Path(sys.argv[1])
s = src.read_text()
mark = '  task("recipe", "naples", "Write down Rosa’s pasta recipe", "", true)'
if s.count(mark) != 1:
    sys.exit(f'Expected one Naples recipe task in {src.resolve()}')
entries = ''.join(',\n  task("bench-%03d", "naples", "Route %s %03d")' %
                  (i, 'A' if i % 2 else 'B', i) for i in range(1, 61))
# Resolve the workspace's relative imports from the generated entry point.
prefix = os.path.relpath(src.parent, out.parent)
s = re.sub(r'''(from ["'])(\.\.?/)''', lambda m: m[1] + prefix + '/' + m[2], s)
out.write_text(s.replace(mark, mark + entries))
PY
  bun build "$tmp/workspace.ts" --target=browser --format=iife --conditions=production --minify --outfile="$dest/workspace.js" >&2
  rm -rf "$tmp"; trap - EXIT
done
cd "$out"
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" -parse-as-library "$here/Benchmark.swift" "$here/Frames.swift" "$here/Interactions.swift" -o window-bench
./window-bench > samples.pending.csv
mv samples.pending.csv samples.csv
python3 "$here/report.py" samples.csv
