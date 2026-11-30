#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
out="$PWD/.build/benchmarks/notebook-costs"; mkdir -p "$out"
xcrun swiftc -O -whole-module-optimization Sources/NotebookSync/TripSnapshot.swift benchmarks/notebook/SnapshotCosts.swift -o "$out/snapshot-costs"
"$out/snapshot-costs" > "$out/snapshot.pending.csv"
mv "$out/snapshot.pending.csv" "$out/snapshot.csv"
echo "Raw samples: $out/snapshot.csv"
[[ ${INSPECTOR:-0} == 1 ]] || exit 0
[[ -f Sources/EffectSwiftUI/SwiftUIDevTools.swift ]] || {
  echo 'INSPECTOR=1 requires the separately maintained DevTools integration (#36).' >&2; exit 2;
}
xcrun swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" -D DEBUG Sources/NotebookSync/TripSnapshot.swift Sources/EffectSwiftUI/*.swift benchmarks/notebook/DevToolsCosts.swift -o "$out/devtools-costs"
bun build examples/kestrel/workspace.ts --target=browser --format=iife --conditions=production --minify --outfile="$out/workspace.js"
# Use a local dispatch-enabled server. Never send the synthetic benchmark session to a configured remote origin.
unset EFFECT_SWIFTUI_DEVTOOLS_ORIGIN
printf 'round,mode,rows,action,sample,elapsed_ns\n' > "$out/devtools.pending.csv"
for round in 1 2 3; do
  case $round in 1) modes=(off inspect dispatch);; 2) modes=(inspect dispatch off);; 3) modes=(dispatch off inspect);; esac
  for mode in "${modes[@]}"; do
    EFFECT_SWIFTUI_DEVTOOLS=$mode "$out/devtools-costs" "$out/workspace.js" "${ROWS:-128}" |
      awk -v round="$round" '{print round "," $0}' >> "$out/devtools.pending.csv"
  done
done
mv "$out/devtools.pending.csv" "$out/devtools.csv"
echo "Raw samples: $out/devtools.csv"
