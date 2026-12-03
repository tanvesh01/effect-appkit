#!/bin/sh
set -eu
cd "$SRCROOT"
export PATH="$PATH:$HOME/.bun/bin:/opt/homebrew/bin:/usr/local/bin"
bun=$(cat .bun-path 2>/dev/null || true)
if [ ! -x "$bun" ]; then bun=$(command -v bun || true); fi
if [ -z "$bun" ]; then echo 'error: Install Bun on this Mac, then build again.' >&2; exit 1; fi
exec "$bun" build src/App.ts --target=browser --format=iife --conditions=production --minify --outfile="$SCRIPT_OUTPUT_FILE_0"
