# Main-bundle image fixture (macOS)

From the repository root, run `sh Tests/asset-image/prepare.sh`. This copies the example executable into an isolated `AssetFixture.app`. `actool` puts the fixture's image sets in its main bundle, next to `en.lproj/Localizable.strings`. No SwiftPM resource bundle is involved.

Run `swift Tests/windows.swift asset-image` from an Accessibility-authorized terminal. The window check presses the buttons and checks the localized image labels, including removal and restoration.

To check pixels, run `open -n .build/apps/AssetFixture.app --args "$PWD/dist/asset-image.js"`:

1. Fit: a 120 × 40 strip in a 120 × 120 frame, with red and yellow ends.
2. **Crop**: a blue square with an off-center white mark. Both ends disappear; nothing extends beyond the frame.
3. **Change source**: a green square with a white mark near the left edge.
4. **Clear source**: no image. **Restore** returns to the original strip.
