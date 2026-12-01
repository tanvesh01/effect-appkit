#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
home=$(mktemp -d)
unset TRIP_SEED
TRIP_DB="$home/trip.sqlite" TRIP_PORT=0 bun examples/sync/server.ts > "$home/url" &
server=$!
trap 'kill "$server" 2>/dev/null || :; wait "$server" 2>/dev/null || :; rm -rf "$home"' EXIT
trap 'exit 130' INT TERM
for delay in $(seq 1 100); do
    [ -s "$home/url" ] && break
    kill -0 "$server" || exit 1
    sleep 0.05
done
IFS= read -r TRIP_SERVER_URL < "$home/url"
export TRIP_SERVER_URL
swift Tests/windows.swift "$@"
