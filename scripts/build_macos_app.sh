#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${ROOT}/build/LumaSway.app"
BUILD_NUMBER="${LUMASWAY_BUILD_NUMBER:-1}"
ICON_SRC="${ROOT}/Apps/Mac/Resources/AppIcon.icns"

echo "[1/4] Building Rust release static library (lumasway-ffi) and CLI (lumasway)..."
export MACOSX_DEPLOYMENT_TARGET="15.0"
if [[ -n "${SSL_CERT_FILE:-}" && -z "${CARGO_HTTP_CAINFO:-}" ]]; then
  export CARGO_HTTP_CAINFO="${SSL_CERT_FILE}"
fi
cargo build --locked --release --manifest-path "${ROOT}/Cargo.toml" -p lumasway-ffi -p lumasway-cli
CLI_VERSION="$("${ROOT}/target/release/lumasway" --version)"
VERSION="${LUMASWAY_VERSION:-${CLI_VERSION##* }}"
if [[ "${VERSION}" != "${CLI_VERSION##* }" ]]; then
  echo "Release version ${VERSION} differs from ${CLI_VERSION}" >&2
  exit 1
fi

echo "[2/4] Checking the shared C ABI header..."
clang -fsyntax-only "${ROOT}/Apps/Mac/Sources/CLumaSway/shim.c" \
  -I "${ROOT}/Apps/Mac/Sources/CLumaSway/include"

echo "[3/4] Building macOS SwiftUI executable and on-device scene helper (release)..."
swift build --package-path "${ROOT}/Apps/Mac" -c release
swiftc -parse-as-library -swift-version 6 -O -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" \
  "${ROOT}/Apps/Apple/Shared/Vision/LibrarySceneAnalyzer.swift" \
  "${ROOT}/Apps/Mac/Tools/LumaSwayScenes.swift" \
  -o "${ROOT}/target/release/lumasway-scenes"

swiftc -parse-as-library -swift-version 6 -O -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" \
  "${ROOT}/Apps/Apple/Shared/Bridge/HDRGainMap.swift" \
  "${ROOT}/Apps/Mac/Tools/LumaSwayHDR.swift" \
  -o "${ROOT}/target/release/lumasway-hdr"

swiftc -parse-as-library -swift-version 6 -O -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" \
  "${ROOT}/Apps/Apple/Shared/Bridge/ApplePhotoSource.swift" \
  "${ROOT}/Apps/Mac/Tools/LumaSwayDecode.swift" \
  -o "${ROOT}/target/release/lumasway-decode"

swiftc -parse-as-library -swift-version 6 -O -D LUMASWAY_MASK_HELPER -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" \
  "${ROOT}/Apps/Apple/Shared/Views/VisionMaskView.swift" \
  "${ROOT}/Apps/Mac/Tools/LumaSwayPortrait.swift" \
  -o "${ROOT}/target/release/lumasway-portrait"

BIN_DIR="$(swift build --package-path "${ROOT}/Apps/Mac" -c release --show-bin-path)"

echo "[4/4] Assembling ${APP_BUNDLE} (v${VERSION}, build ${BUILD_NUMBER})..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" \
         "${APP_BUNDLE}/Contents/Helpers" \
         "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_DIR}/LumaSway" "${APP_BUNDLE}/Contents/MacOS/LumaSway"
cp "${ROOT}/target/release/lumasway" "${APP_BUNDLE}/Contents/Helpers/lumasway"
cp "${ROOT}/target/release/lumasway-decode" "${APP_BUNDLE}/Contents/Helpers/lumasway-decode"
cp "${ROOT}/target/release/lumasway-hdr" "${APP_BUNDLE}/Contents/Helpers/lumasway-hdr"
cp "${ROOT}/target/release/lumasway-portrait" "${APP_BUNDLE}/Contents/Helpers/lumasway-portrait"
cp "${ROOT}/target/release/lumasway-scenes" "${APP_BUNDLE}/Contents/Helpers/lumasway-scenes"
cp "${ROOT}/THIRD_PARTY_NOTICES" "${APP_BUNDLE}/Contents/Resources/THIRD_PARTY_NOTICES"
cp "${ROOT}/LICENSE" "${APP_BUNDLE}/Contents/Resources/LICENSE"

cp "${ROOT}/docs/planning/ios-prototype/rainy-street.jpg" "${APP_BUNDLE}/Contents/Resources/"
cp "${ROOT}/Apps/Apple/Resources/"Street*.jpg "${APP_BUNDLE}/Contents/Resources/"

ICON_PLIST_ENTRY=""
if [[ -f "${ICON_SRC}" ]]; then
  cp "${ICON_SRC}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
  ICON_PLIST_ENTRY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
fi

cat > "${APP_BUNDLE}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
        <string>zh_CN</string>
    </array>
    <key>CFBundleExecutable</key>
    <string>LumaSway</string>
    <key>CFBundleIdentifier</key>
    <string>com.lumasway.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LumaSway</string>
    <key>CFBundleDisplayName</key>
    <string>LumaSway</string>
${ICON_PLIST_ENTRY}
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.photography</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
PLIST

if command -v codesign >/dev/null 2>&1; then
  SIGN_ID="${LUMASWAY_CODESIGN_IDENTITY:--}"
  codesign --force --sign "${SIGN_ID}" "${APP_BUNDLE}/Contents/Helpers/lumasway-decode"
  codesign --force --sign "${SIGN_ID}" "${APP_BUNDLE}/Contents/Helpers/lumasway-hdr"
  codesign --force --sign "${SIGN_ID}" "${APP_BUNDLE}/Contents/Helpers/lumasway-portrait"
  codesign --force --deep --sign "${SIGN_ID}" "${APP_BUNDLE}"
fi

echo "[PASS] Built ${APP_BUNDLE} (v${VERSION})"
echo "       Bundled CLI: ${APP_BUNDLE}/Contents/Helpers/lumasway"
echo "       Run: open \"${APP_BUNDLE}\""
