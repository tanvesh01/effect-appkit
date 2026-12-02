#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
set -- --src-lang schema --src schema/chrome.schema.json --top-level ChromeWire
qt=./node_modules/.bin/quicktype
"$qt" "$@" --lang typescript --just-types --out src/chrome-wire.ts
"$qt" "$@" --lang swift --struct-or-class struct --access-level internal --no-initializers --out Sources/EffectSwiftUI/ChromeWire.swift
