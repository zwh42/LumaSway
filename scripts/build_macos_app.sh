#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${ROOT}/build/LumaSway.app"

echo "[1/4] Building Rust release static library (lumasway-ffi) and CLI (lumasway)..."
export MACOSX_DEPLOYMENT_TARGET="15.0"
if [[ -n "${SSL_CERT_FILE:-}" && -z "${CARGO_HTTP_CAINFO:-}" ]]; then
  export CARGO_HTTP_CAINFO="${SSL_CERT_FILE}"
fi
cargo build --release --manifest-path "${ROOT}/Cargo.toml" -p lumasway-ffi -p lumasway-cli

echo "[2/4] Syncing C FFI header..."
cp "${ROOT}/crates/lumasway-ffi/include/lumasway_ffi.h" \
   "${ROOT}/Apps/Mac/Sources/CLumaSway/include/lumasway_ffi.h"

echo "[3/4] Building macOS SwiftUI executable (release)..."
swift build --package-path "${ROOT}/Apps/Mac" -c release

BIN_DIR="$(swift build --package-path "${ROOT}/Apps/Mac" -c release --show-bin-path)"

echo "[4/4] Assembling ${APP_BUNDLE} with bundled Helpers/lumasway CLI..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" \
         "${APP_BUNDLE}/Contents/Helpers" \
         "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_DIR}/LumaSway" "${APP_BUNDLE}/Contents/MacOS/LumaSway"
cp "${ROOT}/target/release/lumasway" "${APP_BUNDLE}/Contents/Helpers/lumasway"
cp "${ROOT}/THIRD_PARTY_NOTICES" "${APP_BUNDLE}/Contents/Resources/THIRD_PARTY_NOTICES"
cp "${ROOT}/LICENSE" "${APP_BUNDLE}/Contents/Resources/LICENSE"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>LumaSway</string>
    <key>CFBundleIdentifier</key>
    <string>com.lumasway.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LumaSway</string>
    <key>CFBundleDisplayName</key>
    <string>弄影 LumaSway</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

echo "[PASS] Built ${APP_BUNDLE}"
echo "       Bundled CLI: ${APP_BUNDLE}/Contents/Helpers/lumasway"
echo "       Run: open \"${APP_BUNDLE}\""
