#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
set -- --src-lang schema --src schema/style.schema.json --top-level StyleWire
qt=./node_modules/.bin/quicktype
"$qt" "$@" --lang typescript --just-types --prefer-unions --explicit-unions --out src/style-wire.ts
"$qt" "$@" --lang swift --struct-or-class struct --access-level internal --no-initializers --out Sources/EffectSwiftUI/StyleWire.swift
node scripts/style-bounds.mjs schema/style.schema.json Sources/EffectSwiftUI/StyleBounds.swift
node scripts/style-controls.mjs
node scripts/label-modifiers.mjs
node scripts/presentation-controls.mjs
node scripts/node-controls.mjs
node scripts/input-controls.mjs
node scripts/layout-controls.mjs
