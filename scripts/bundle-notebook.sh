#!/bin/sh
set -eu
if command -v bun >/dev/null 2>&1; then bun=bun; else bun="${BUN_INSTALL:-$HOME/.bun}/bin/bun"; fi
case "$1" in
    Workspace) entry=examples/travel-notebook/workspace.ts ;;
    Pocket) entry=examples/pocket/pocket.ts ;;
    *) exit 64 ;;
esac
"$bun" build "$entry" --target=browser --format=iife --conditions=production --minify --outfile="$2"
"$bun" -e 'import window from "./examples/travel-notebook/window.ts"; console.log(JSON.stringify(window))' > "${2%.js}.window.json"
