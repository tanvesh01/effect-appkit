#!/bin/sh
# Export the edited recording as-is: don't reapply the original project's zooms or padding.
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)
cap=${CAP_CLI:-/Applications/Cap.app/Contents/MacOS/cap-cli}
media="$root/docs/archive/appkit-0.2.x/public/images"
source="$media/travel-notebook-workspace.mp4"
output=${1:-"$media/travel-notebook-workspace.gif"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
project="$tmp/workspace.cap"
mkdir "$project"
ln -s "$source" "$project/display.mp4"
printf '%s\n' '{"platform":"MacOS","pretty_name":"Travel Notebook Example","sharing":null,"segments":[{"display":{"path":"display.mp4","fps":60,"start_time":0.0}}],"cursors":{},"status":{"status":"Complete"}}' > "$project/recording-meta.json"
"$cap" project config set "$project" --settings-json '{"background":{"padding":0,"rounding":0,"shadow":0},"cursor":{"hide":true}}'
"$cap" project validate "$project" --json
"$cap" export "$project" --format gif --fps 12 --resolution 896x567 --output "$output" --completion-json
