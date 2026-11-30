#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)
appkit=$(cd "${APPKIT_ROOT:?Set APPKIT_ROOT to a separate AppKit checkout}" && pwd -P)
[[ $root != "$appkit" ]] || { echo 'APPKIT_ROOT must be a separate checkout' >&2; exit 1; }
out="$root/.build/benchmarks/renderer"
mkdir -p "$out"

for side in appkit swiftui; do
  if [[ $side == appkit ]]; then dir=$appkit; mod=EffectAppKit; flag=-DAPPKIT; prefix=__ak
  else dir=$root; mod=EffectSwiftUI; flag=-DSWIFTUI; prefix=__su; fi
  cd "$dir"
  swift build -c release --target "$mod" >&2
  bin=$(swift build -c release --show-bin-path)
  tmp=$(mktemp -d "$dir/.build/renderer-fixture.XXXXXXXX"); trap 'rm -rf "$tmp"' EXIT
  sed -e "s/PACKAGE/effect-$side/g" -e "s/PREFIX/$prefix/g" "$here/fixture.ts.in" > "$tmp/fixture.ts"
  bun build "$tmp/fixture.ts" --target=browser --format=iife --conditions=production --minify --outfile="$out/$side.js" >&2
  rm -rf "$tmp"; trap - EXIT
  objects=("$bin/$mod.o")
  if [[ ! -f ${objects[0]} ]]; then objects=("$bin/$mod.build/"*.o); fi
  xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" "$flag" -I "$bin" -I "$bin/Modules" "$here/main.swift" "${objects[@]}" -o "$out/$side"
done

cd "$out"; : > samples.pending.csv
for round in 1 2; do
  if [[ $round == 1 ]]; then sides=(appkit swiftui); else sides=(swiftui appkit); fi
  for mode in builtin custom; do for work in toggle reverse; do for side in "${sides[@]}"; do
    "./$side" "$side.js" "${ROWS:-32}" "$work" "$mode" "${SAMPLES:-32}" > batch.csv
    awk -v pre="$side,$round," '{print pre $0}' batch.csv >> samples.pending.csv
  done; done; done
done
mv samples.pending.csv samples.csv
python3 "$here/report.py" samples.csv
