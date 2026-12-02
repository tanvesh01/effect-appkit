#!/bin/sh
# Run from the repository root on macOS. Only the fixture bundle gets the assets.
set -eu
fixture=Tests/asset-image
contents=.build/apps/AssetFixture.app/Contents
mkdir -p "$contents/MacOS" "$contents/Resources" dist
swift build --product EffectCounter
cp "$(swift build --show-bin-path)/EffectCounter" "$contents/MacOS/AssetFixture"
cat > "$contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AssetFixture</string>
<key>CFBundleIdentifier</key><string>local.effectswiftui.tests.AssetFixture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
</dict></plist>
EOF
cp -R "$fixture/en.lproj" "$contents/Resources/"
xcrun actool "$fixture/Assets.xcassets" --compile "$contents/Resources" \
  --platform macosx --target-device mac --minimum-deployment-target 14.0
codesign --force --sign - .build/apps/AssetFixture.app
bun build "$fixture/main.ts" --target=browser --format=iife --conditions=production --minify --outfile=dist/asset-image.js
