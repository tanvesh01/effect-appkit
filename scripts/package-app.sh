#!/bin/sh
set -eu
product=$1
case "$product" in EffectCounter|WorkBrief) ;; *) exit 64 ;; esac
swift build --product "$product" >&2
bin=$(swift build --show-bin-path)
app="$PWD/.build/apps/$product.app"
contents="$app/Contents"
mkdir -p "$contents/MacOS"
mkdir -p "$contents/Resources"
for bundle in "$bin"/*.bundle; do ditto "$bundle" "$contents/Resources/$(basename "$bundle")"; done
cp -f "$bin/$product" "$contents/MacOS/$product.new"
mv -f "$contents/MacOS/$product.new" "$contents/MacOS/$product"
cat > "$contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$product</string>
<key>CFBundleIdentifier</key><string>local.effectswiftui.prototype.$product</string>
<key>CFBundleName</key><string>$product</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
EOF
if [ "$#" -gt 1 ]; then
    shift
    exec /usr/bin/open -n -W --env "EFFECT_SWIFTUI_DEVTOOLS=${EFFECT_SWIFTUI_DEVTOOLS:-}" \
        --env "EFFECT_SWIFTUI_DEVTOOLS_PORT=${EFFECT_SWIFTUI_DEVTOOLS_PORT-4774}" "$app" --args "$@"
fi
