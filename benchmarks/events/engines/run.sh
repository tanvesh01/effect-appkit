#!/bin/bash
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
root=$(cd "$here/../../.." && pwd -P)
out="$root/.build/benchmarks/hermes"
version=250829098.0.7
sdk="$out/sdk/destroot"
framework="$sdk/Library/Frameworks/macosx"
suite=${SUITE:-payloads}
case $suite in
  payloads) fixture=entry; report=engines; shapes=(scalar picker text nested numbers records); endpoints=(handler update) ;;
  workflows) fixture=workflow-entry; report=workflows; shapes=(task-search task-sort form-save); endpoints=(workflow) ;;
  *) echo 'SUITE must be payloads or workflows' >&2; exit 1 ;;
esac
rounds=${ROUNDS:-8}; samples=${SAMPLES:-512}; warmup=${WARMUP:-96}
if [[ $suite == workflows ]]; then samples=${SAMPLES:-120}; warmup=${WARMUP:-24}; fi
[[ $rounds =~ ^[1-9][0-9]*$ && $samples =~ ^[1-9][0-9]*$ && $warmup =~ ^(0|[1-9][0-9]*)$ ]] || {
  echo 'ROUNDS and SAMPLES must be positive integers; WARMUP must be a nonnegative integer' >&2; exit 1;
}
if [[ ! -f "$framework/hermesvm.framework/hermesvm" ]]; then
  mkdir -p "$out/sdk"
  curl -fsSL --retry 2 "https://repo.maven.apache.org/maven2/com/facebook/hermes/hermes-ios/$version/hermes-ios-$version-hermes-ios-release.tar.gz" -o "$out/hermes.tar.gz"
  tar -xzf "$out/hermes.tar.gz" -C "$out/sdk"
fi
bun build "$here/$fixture.ts" --target=browser --format=iife --conditions=production --minify --outfile="$out/$suite.js"
"$sdk/bin/hermesc" -O -emit-binary -out "$out/$suite.hbc" "$out/$suite.js"
for side in jsc hermes; do
  cpp=(); link=()
  if [[ $side == jsc ]]; then
    link=(-framework JavaScriptCore)
  else
    cpp=(-DHERMES -I "$sdk/include")
    link=(-F "$framework" -framework hermesvm -Xlinker -rpath -Xlinker "$framework")
  fi
  target="$(uname -m)-apple-macos14.0"
  xcrun clang++ -std=c++20 -O3 -target "$target" ${cpp[@]+"${cpp[@]}"} -c "$here/engine.cpp" -o "$out/$side.o"
  xcrun swiftc -O -whole-module-optimization -target "$target" -import-objc-header "$here/engine.h" \
    "$here/main.swift" "$here/../RecordBatch.swift" "$out/$side.o" -lc++ "${link[@]}" -o "$out/$side"
done
run() {
  local side=$1 bundle="$out/$suite.js"
  shift
  if [[ $side == hermes ]]; then bundle="$out/$suite.hbc"; fi
  "$out/$side" "$bundle" "$@"
}
for shape in "${shapes[@]}"; do
  for side in jsc hermes; do run "$side" "$shape" 4 0 verify >/dev/null; done
done
if [[ $suite == workflows ]]; then
  echo 'Both engines rendered the expected workflow states, including keyed row identity and save completion.'
else
  echo 'Both engines matched the Foundation payload at the handler for all six shapes.'
fi
csv="$out/$report.csv"
printf 'round,variant,shape,endpoint,sample,events,elapsed_ns,json_bytes\n' > "$csv.pending"
for ((round=1; round<=rounds; round++)); do
  if ((round % 2)); then sides=(jsc hermes); else sides=(hermes jsc); fi
  for shape in "${shapes[@]}"; do
    for endpoint in "${endpoints[@]}"; do
      for side in "${sides[@]}"; do
        run "$side" "$shape" "$samples" "$warmup" "$endpoint" |
          awk -v prefix="$round,$side,$shape," '{print prefix $0}' >> "$csv.pending"
      done
    done
  done
done
mv "$csv.pending" "$csv"
python3 "$here/../report.py" "$csv"
echo "Raw samples: $csv"
