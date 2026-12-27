#!/bin/bash
# Capture only the store edition of the editor, using the bundled sample.
# Requires a logged-in Mac desktop that can fit a 1440 x 900 pt window.
set -euo pipefail

cd "$(dirname "$0")/.."
export LUMASWAY_MAC_APP_STORE=1 MACOSX_DEPLOYMENT_TARGET=15.0
engine="$PWD/target/mac-store/engine"
scratch="$PWD/target/mac-store/screenshot-swift"
destination="$PWD/distribution/mac-app-store/screenshots"
cargo build --locked --release --target-dir "$engine" -p lumasway-ffi --features local-advisor-only
swift build --package-path Apps/Mac -c release --scratch-path "$scratch"
products="$(swift build --package-path Apps/Mac -c release --scratch-path "$scratch" --show-bin-path)"

work="$(mktemp -d "${TMPDIR:-/tmp}/LumaSwayCapture.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
app="$work/StoreCapture.app"
binary="$app/Contents/MacOS/StoreCapture"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp docs/planning/ios-prototype/rainy-street.jpg "$app/Contents/Resources/"
cp Apps/Apple/Resources/Street*.jpg "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.lumasway.local.capture</string>
<key>CFBundleExecutable</key><string>StoreCapture</string>
<key>CFBundleName</key><string>StoreCapture</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
swiftc -parse-as-library -swift-version 6 -I "$products" -I crates/lumasway-ffi/include \
    -L "$products" -lLumaSwayCore -L "$engine/release" -llumasway_ffi \
    -framework Security -framework CoreGraphics -framework CoreImage -framework ImageIO \
    -framework Vision -framework AppKit -framework ScreenCaptureKit -framework Metal -framework QuartzCore \
    scripts/capture_mac_store.swift -o "$binary"
codesign --force --sign - "$app"

# Keep the real library, preferences and projects out of the capture session.
for locale in zh-Hans en-US; do
    home="$work/home-$locale"
    mkdir -p "$home/tmp" "$work/output/$locale"
    HOME="$home" CFFIXED_USER_HOME="$home" TMPDIR="$home/tmp/" \
        LUMASWAY_AUTH_FILE="$home/auth.json" LUMASWAY_CAPTURE_DIR="$work/output/$locale" "$binary"
done

for locale in zh-Hans en-US; do
    mkdir -p "$destination/$locale"
    cp "$work/output/$locale/"*.png "$destination/$locale/"
done
