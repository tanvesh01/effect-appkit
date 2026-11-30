#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../.." && pwd -P)
out="$root/.build/benchmarks/events"
probe=${PROBE:-update}; samples=${SAMPLES:-512}; warmup=${WARMUP:-64}; rounds=${ROUNDS:-4}
case $probe in
  update|handler) shapes=(scalar picker records snapshot) ;;
  encode|direct) shapes=(records) ;;
  matrix) shapes=(scalar picker text nested numbers records) ;;
  *) echo 'PROBE must be update, handler, encode, direct or matrix' >&2; exit 1 ;;
esac
[[ $samples =~ ^[1-9][0-9]*$ && $rounds =~ ^[1-9][0-9]*$ && $warmup =~ ^(0|[1-9][0-9]*)$ ]] || {
  echo 'SAMPLES and ROUNDS must be positive integers; WARMUP must be a nonnegative integer' >&2; exit 1;
}
mkdir -p "$out"
compile() (
  dir=$1; side=$2
  shift 2
  swiftc=(xcrun swiftc -O -whole-module-optimization -target "$(uname -m)-apple-macos14.0")
  if [[ $probe == encode ]]; then
    if [[ -f "$dir/Sources/EffectSwiftUI/NativeEventFormat.swift" ]]; then
      set -- -D NATIVE_EVENT_FORMAT
    fi
    "${swiftc[@]}" \
      "$dir"/Sources/EffectSwiftUI/*.swift "$here/RecordBatch.swift" "$here/encoding.swift" "$@" -o "$out/$side-encode"
    return
  fi
  scratch="$dir/.build"; snapshot="$dir/Sources/NotebookSync/TripSnapshot.swift"
  if [[ $probe == matrix ]]; then
    scratch="$root/.build"; snapshot="$root/Sources/NotebookSync/TripSnapshot.swift"
  fi
  mkdir -p "$scratch"
  tmp=$(mktemp -d "$scratch/event-fixture.XXXXXXXX"); trap 'rm -rf "$tmp"' EXIT
  if [[ $probe != matrix || $side == current ]]; then
    cp "$here/fixture.ts" "$tmp/fixture.ts"
    bun build "$tmp/fixture.ts" --target=browser --format=iife --conditions=production --minify --outfile="$out/$side.js" >&2
  fi
  runtime=("$dir"/Sources/EffectSwiftUI/*.swift)
  if [[ $probe == direct || $probe == matrix ]]; then
    "${swiftc[@]}" -enable-testing -emit-library -static -emit-module -module-name EffectSwiftUI \
      -emit-module-path "$tmp/EffectSwiftUI.swiftmodule" "${runtime[@]}" -o "$tmp/libEffectSwiftUI.a"
    runtime=(-I "$tmp" -L "$tmp" -lEffectSwiftUI)
  fi
  "${swiftc[@]}" "${runtime[@]}" "$snapshot" \
    "$here/RecordBatch.swift" "$here/main.swift" "$@" -o "$out/$side"
)
run_sample() {
  local side=$1 shape=$2 count=$3 discard=$4 endpoint=$5
  local build=$side transport=$side fixture=$side
  case $probe in
    direct) build=direct; fixture=direct ;;
    matrix)
      build=current; fixture=current
      [[ $side != before ]] || build=baseline
      [[ $side == json ]] || transport=format ;;
    encode) build=$side-encode ;;
  esac
  "$out/$build" "$out/$fixture.js" "$shape" "$count" "$discard" "$endpoint" "$transport"
}
endpoint=$probe
if [[ $probe == matrix || $probe == direct ]]; then
  endpoint=update
  client=(-D FORMAT_BENCH "$here"/direct/*.swift)
  if [[ $probe == direct ]]; then
    [[ -z ${BASELINE_ROOT:-} ]] || { echo 'direct compares transports in the same checkout' >&2; exit 1; }
    compile "$root" direct "${client[@]}"
    variants=(json format handwritten)
  else
    compile "$root" current "${client[@]}"
    variants=(json format)
    if [[ -n ${BASELINE_ROOT:-} ]]; then
      compile "$(cd "$BASELINE_ROOT" && pwd -P)" baseline "${client[@]}"
      variants=(json before after)
    fi
  fi
  for shape in "${shapes[@]}"; do for side in "${variants[@]}"; do
    run_sample "$side" "$shape" 4 0 verify >/dev/null
  done; done
  echo 'All transports matched the Foundation payloads at the handler.'
else
  compile "$root" current
  if [[ -n ${BASELINE_ROOT:-} ]]; then compile "$(cd "$BASELINE_ROOT" && pwd -P)" baseline; fi
fi
csv="$out/$probe.csv"
printf 'round,variant,shape,endpoint,sample,events,elapsed_ns,json_bytes\n' > "$csv.pending"
for ((round=1; round<=rounds; round++)); do
  sides=(current)
  if [[ $probe == matrix || $probe == direct ]]; then
    if ((${#variants[@]} == 2)); then
      if ((round % 2)); then sides=("${variants[@]}"); else sides=("${variants[1]}" "${variants[0]}"); fi
    else
      order=("${variants[@]}")
      if ((round % 2 == 0)); then order=("${variants[2]}" "${variants[1]}" "${variants[0]}"); fi
      sides=("${order[round%3]}" "${order[(round+1)%3]}" "${order[(round+2)%3]}")
    fi
  elif [[ -n ${BASELINE_ROOT:-} ]]; then
    if ((round % 2)); then sides=(baseline current); else sides=(current baseline); fi
  fi
  for shape in "${shapes[@]}"; do for side in "${sides[@]}"; do
    run_sample "$side" "$shape" "$samples" "$warmup" "$endpoint" |
      awk -v pre="$round,$side,$shape," '{print pre $0}' >> "$csv.pending"
  done; done
done
mv "$csv.pending" "$csv"
python3 "$here/report.py" "$csv"
echo "Raw samples: $csv"
