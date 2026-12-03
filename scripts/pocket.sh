#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
out="$PWD/.build/pocket-xcode"
project=Apple/TravelNotebook.xcodeproj
build() {
    xcodebuild -project "$project" -scheme TravelNotebook -configuration Debug -derivedDataPath "$out" -quiet "$@" build
}
case "${1:-}" in
    ios)
        device=${IOS_SIMULATOR_UDID:-$(xcrun simctl list devices available -j | bun -e 'const {devices} = await Bun.stdin.json(); const phones = Object.entries(devices).filter(([k]) => Number(k.match(/\.iOS-(\d+)/)?.[1]) >= 18).flatMap(([,ds]) => ds).filter(d => d.name.startsWith("iPhone")); console.log((phones.find(d => d.state === "Booted") ?? phones[0])?.udid ?? "")')}
        if [ -z "$device" ]; then echo 'Install an iOS 18+ simulator runtime in Xcode first.' >&2; exit 1; fi
        xcrun simctl bootstatus "$device" -b
        build -sdk iphonesimulator -destination "generic/platform=iOS Simulator" ARCHS="$(uname -m)" CODE_SIGN_IDENTITY=-
        xcrun simctl install "$device" "$out/Build/Products/Debug-iphonesimulator/TravelNotebook.app"
        SIMCTL_CHILD_EFFECT_SWIFTUI_DEVTOOLS="${EFFECT_SWIFTUI_DEVTOOLS:-}" \
        SIMCTL_CHILD_EFFECT_SWIFTUI_DEVTOOLS_PORT="${EFFECT_SWIFTUI_DEVTOOLS_PORT-4774}" \
            xcrun simctl launch --terminate-running-process "$device" local.effectswiftui.tripnotebook
        dev=${DEVELOPER_DIR:-$(xcode-select -p)}
        if [ -d "$dev/../Applications/DeviceHub.app" ]; then
            pgrep -x DeviceHub >/dev/null || open "$dev/../Applications/DeviceHub.app"
        elif [ -d "$dev/Applications/Simulator.app" ]; then
            open -a "$dev/Applications/Simulator.app" --args -CurrentDeviceUDID "$device"
        fi
        ;;
    mac)
        team=${DEVELOPMENT_TEAM:-$(security find-certificate -c 'Apple Development' -p | openssl x509 -noout -subject -nameopt sep_multiline | awk -F= '/^[[:space:]]*OU=/{print $2;exit}')}
        if [ -z "$team" ]; then echo 'Select a local Apple Development signing team in Xcode to run the macOS widget.' >&2; exit 1; fi
        build -destination "platform=macOS,arch=$(uname -m)" DEVELOPMENT_TEAM="$team" CODE_SIGN_STYLE=Manual 'CODE_SIGN_IDENTITY=Apple Development'
        app="$out/Build/Products/Debug/TravelNotebook.app"
        swift scripts/reopen-notebook.swift "$app"
        pluginkit -a "$app/Contents/PlugIns/NextStop.appex"
        ;;
    *) echo 'Usage: scripts/pocket.sh ios|mac' >&2; exit 64 ;;
esac
