#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../../.." && pwd -P)
out="$root/.build/benchmarks/native-workflows"
rounds=${ROUNDS:-8}; samples=${SAMPLES:-120}; warmup=${WARMUP:-24}
[[ $rounds =~ ^[1-9][0-9]*$ && $samples =~ ^[1-9][0-9]*$ && $warmup =~ ^(0|[1-9][0-9]*)$ ]] || {
  echo 'ROUNDS and SAMPLES must be positive integers; WARMUP must be a nonnegative integer' >&2; exit 1;
}
mkdir -p "$out"
bun build "$here/workflows.ts" --target=browser --format=iife --conditions=production --minify --outfile="$out/workflows.js"
compile() {
  xcrun swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0" -D NATIVE_WORKFLOWS \
    "$1"/Sources/EffectSwiftUI/*.swift "$here/main.swift" "$here/native.swift" "$here/../RecordBatch.swift" -o "$out/$2"
}
compile "$root" current
if [[ -n ${BASELINE_ROOT:-} ]]; then compile "$BASELINE_ROOT" baseline; fi
paired=${BASELINE_ROOT:-${BASELINE_BUNDLE:-}}
shapes=(task-search task-sort form-save)
csv="$out/samples.csv"
printf 'round,variant,shape,endpoint,sample,events,elapsed_ns,json_bytes\n' > "$csv.pending"
for ((round=1; round<=rounds; round++)); do
  sides=(current)
  if [[ -n $paired ]]; then
    if ((round % 2)); then sides=(baseline current); else sides=(current baseline); fi
  fi
  for shape in "${shapes[@]}"; do for side in "${sides[@]}"; do
    executable=$side; bundle="$out/workflows.js"
    if [[ $side == baseline ]]; then
      bundle=${BASELINE_BUNDLE:-$bundle}
      [[ -n ${BASELINE_ROOT:-} ]] || executable=current
    fi
    if ((round == 1)); then "$out/$executable" "$bundle" "$shape" 1 0 verify >/dev/null; fi
    "$out/$executable" "$bundle" "$shape" "$samples" "$warmup" workflow |
      awk -v prefix="$round,$side,$shape," '{print prefix $0}' >> "$csv.pending"
  done; done
done
mv "$csv.pending" "$csv"
python3 "$here/../report.py" "$csv"
echo "Raw samples: $csv"
