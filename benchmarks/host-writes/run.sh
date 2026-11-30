#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD; here="$root/benchmarks/host-writes"; out=${OUT:-$root/.build/benchmarks/host-writes}
rounds=${ROUNDS:-4}; samples=${SAMPLES:-9}; sizes=${SIZES:-'128 1000'}
[[ $rounds =~ ^[1-9][0-9]*$ && $samples =~ ^[1-9][0-9]*$ ]] || exit 2
mkdir -p "$out"
bun build "$here/micro.ts" src/counter.ts --target=browser --format=iife --conditions=production --minify --entry-naming='[name].js' --outdir="$out"
if [[ -n ${WORKSPACE_BUNDLE:-} ]]; then cp "$WORKSPACE_BUNDLE" "$out/workspace.js"; else
  bun build examples/kestrel/workspace.ts --target=browser --format=iife --conditions=production --minify --outfile="$out/workspace.js"
fi
scratch="$root/.build/host-writes-native"
swift build --scratch-path "$scratch" -c release --target KestrelExample -Xswiftc -enable-testing
bin=$(swift build --scratch-path "$scratch" -c release --show-bin-path)
objs=(); for m in EffectSwiftUI KestrelExample NotebookUI NotebookSync; do
  if [[ -f "$bin/$m.o" ]]; then objs+=("$bin/$m.o"); else objs+=("$bin/$m.build/"*.o); fi
done
xcrun swiftc -O -target "$(uname -m)-apple-macos14.0" -I "$bin" -I "$bin/Modules" "$here/main.swift" "${objs[@]}" -o "$out/driver"
printf '%s\n' 'variant,rows,action,create,insert,remove,unlisten,label,same_label,checked,slider,props,props_utf8_bytes' > "$out/counts.csv"
printf '%s\n' 'round,variant,sample,ops,elapsed_ns' > "$out/decoder.csv"
printf '%s\n' 'round,variant,rows,action,sample,ops,elapsed_ns' > "$out/samples.csv"
for ((r=1; r<=rounds; r++)); do
  "$out/driver" decoder '' '' 0 "$samples" | awk -v p="$r," '{print p $0}' >> "$out/decoder.csv"
  sides=(current); if [[ -n ${BASELINE_DIR:-} ]]; then
    if ((r % 2)); then sides=(baseline current); else sides=(current baseline); fi
  fi
  for side in "${sides[@]}"; do
    bundles=$out; [[ $side != baseline ]] || bundles=$BASELINE_DIR
    run() { "$out/driver" "$1" "$bundles/$2.js" "$here/count.js" "$3" "$samples"; }
    if ((r == 1)); then run counter counter 0 | awk -v p="$side,0," '{print p $0}' >> "$out/counts.csv"; fi
    run micro micro 0 | awk -v p="$r,$side,0," '{print p $0}' >> "$out/samples.csv"
    for n in $sizes; do
      [[ $n =~ ^[0-9]+$ ]] && ((n > 4)) || { echo 'SIZES must contain row counts above four' >&2; exit 2; }
      if ((r == 1)); then run counts workspace "$n" | awk -v p="$side,$n," '{print p $0}' >> "$out/counts.csv"; fi
      run filter workspace "$n" | awk -v p="$r,$side,$n," '{print p $0}' >> "$out/samples.csv"
    done
  done
done
printf 'Raw host counts and uninstrumented samples: %s/{counts,samples,decoder}.csv\n' "$out"
