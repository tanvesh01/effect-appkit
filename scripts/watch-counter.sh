#!/bin/sh
set -eu
case "$#:${1:-counter}" in
    0:counter|1:counter) entry=src/counter.ts ;;
    1:workspace) entry=examples/travel-notebook/workspace.ts ;;
    *) echo 'Usage: bun run demo:watch [counter|workspace]' >&2; exit 64 ;;
esac
cd -P "$(dirname "$0")/.."
example=${1:-counter}
mkdir -p .build
watchdir=$(mktemp -d "$PWD/.build/watch-counter.XXXXXXXX")
builder= app=
cleanup() {
    [ -z "$builder" ] || kill "$builder" 2>/dev/null || :
    [ -z "$app" ] || kill "$app" 2>/dev/null || :
    rm -rf "$watchdir"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

export NODE_ENV=development
bundle="$watchdir/$example.js"
if [ "$example" = workspace ]; then
    bun -e 'import window from "./examples/travel-notebook/window.ts"; console.log(JSON.stringify(window))' > "$watchdir/$example.window.json"
fi
bun scripts/bundle-hot.ts "$entry" "$bundle"
sh scripts/package-app.sh EffectCounter

mkfifo "$watchdir/bundles"
# Bun writes only successful builds to stdout; diagnostics stay on stderr.
boundary="// ${watchdir##*/}"
footer=$(printf '});\n%s' "$boundary")
bun build "$entry" --target=browser --format=cjs --packages=external \
    --watch --no-clear-screen --banner='globalThis.__suReload((require, module) => {' \
    --footer="$footer" > "$watchdir/bundles" &
builder=$!
EFFECT_COUNTER_WATCH_FOOTER="$boundary" .build/apps/EffectCounter.app/Contents/MacOS/EffectCounter \
    "$bundle" < "$watchdir/bundles" &
app=$!
wait "$app"
