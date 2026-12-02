#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out=dist/swiftui-catalog
rev=f0c2a3613bdf62cbb99cddf8e107f7a137a5a1b7
base=https://raw.githubusercontent.com/NucleusFramework/ComposeSwiftUI/$rev
mkdir -p "$out"
tmp=$(mktemp -d "$out/.refresh.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
curl -fsSL https://developer.apple.com/tutorials/data/index/swiftui -o "$tmp/apple.json"
for name in coverage coverage_overlays; do
  curl -fsSL "$base/generator/$name.json" -o "$tmp/$name.json"
done
curl -fsSL "$base/LICENSE" -o "$tmp/ComposeSwiftUI-LICENSE"
node scripts/swiftui-catalog.mjs "$tmp/apple.json" "$tmp/coverage.json" "$tmp/coverage_overlays.json" schema/swiftui-evidence.json > "$tmp/catalog.json"
mv "$tmp"/* "$out/"
echo "$out/catalog.json"
