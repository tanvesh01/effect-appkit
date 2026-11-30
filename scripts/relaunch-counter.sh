#!/bin/sh
set -eu
case "$#:${1:-}" in 0:|1:--watch) ;; *) echo 'Usage: relaunch-counter.sh [--watch]' >&2; exit 64 ;; esac
cd -P "$(dirname "$0")/.."
app="$PWD/.build/apps/EffectCounter.app"
exe="$app/Contents/MacOS/EffectCounter"
bundle="$PWD/dist/counter.js"
mkdir -p .build
lock="$PWD/.build/relaunch-counter.lock"
/usr/bin/shlock -p "$$" -f "$lock" || { echo 'Another counter relaunch is in progress.' >&2; exit 1; }
watchdir= builder= counter=
cleanup() {
    [ -z "$builder" ] || kill "$builder" 2>/dev/null || :
    [ -z "$counter" ] || kill "$counter" 2>/dev/null || :
    [ -z "$watchdir" ] || rm -rf "$watchdir"
    rm -f "$lock"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# Do not touch the running demo until the new bundle is ready.
bun run bundle:counter
if [ "${1:-}" = --watch ] || [ ! -x "$exe" ] || [ ! -s "$app/Contents/Info.plist" ]; then
    sh scripts/package-app.sh EffectCounter
fi

# Presets and the notebook can use the same executable. Match both paths literally.
candidates=$(/usr/bin/pgrep -u "$(id -u)" -x EffectCounter) || [ "$?" -eq 1 ]
for pid in $candidates; do
    command=$(/bin/ps -ww -p "$pid" -o command=) || continue
    [ "$command" = "$exe $bundle" ] || continue
    kill -TERM "$pid" || { ! kill -0 "$pid" 2>/dev/null || exit 1; }
    n=0
    while kill -0 "$pid" 2>/dev/null; do
        [ "$n" -lt 100 ] || { echo 'Previous counter did not quit.' >&2; exit 1; }
        sleep 0.05
        n=$((n + 1))
    done
done
if [ "${1:-}" = --watch ]; then
    watchdir=$(mktemp -d "$PWD/.build/watch-counter.XXXXXXXX")
    mkfifo "$watchdir/bundles"
    # Bun writes only successful builds to stdout; diagnostics stay on stderr.
    footer="// ${watchdir##*/}"
    sh scripts/bundle-counter.sh --watch --no-clear-screen --footer="$footer" > "$watchdir/bundles" &
    builder=$!
    EFFECT_COUNTER_WATCH_FOOTER="$footer" "$exe" "$bundle" < "$watchdir/bundles" &
    counter=$!
    wait "$counter"
    exit $?
fi
/usr/bin/open -n "$app" --args "$bundle"
