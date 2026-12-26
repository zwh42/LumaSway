#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="${LUMASWAY_ARCH:-$(uname -m)}"
APP_BUNDLE="${ROOT}/build/LumaSway.app"
OUT_DIR="${ROOT}/build/release"
STAGE_DIR="${ROOT}/build/dmg-stage"

if [[ ! -x "${APP_BUNDLE}/Contents/Helpers/lumasway-portrait" || ! -x "${APP_BUNDLE}/Contents/Helpers/lumasway-scenes" || ! -x "${APP_BUNDLE}/Contents/Helpers/lumasway-hdr" || ! -x "${APP_BUNDLE}/Contents/Helpers/lumasway-decode" ]]; then
  echo "App bundle or scene helper missing at ${APP_BUNDLE}; building first..."
  "${ROOT}/scripts/build_macos_app.sh"
fi

BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${APP_BUNDLE}/Contents/Info.plist")"
VERSION="${LUMASWAY_VERSION:-${BUNDLE_VERSION}}"
if [[ "${VERSION}" != "${BUNDLE_VERSION}" ]]; then
  echo "Requested version ${VERSION} differs from app bundle ${BUNDLE_VERSION}" >&2
  exit 1
fi

rm -rf "${OUT_DIR}" "${STAGE_DIR}"
mkdir -p "${OUT_DIR}" "${STAGE_DIR}"

DMG_NAME="LumaSway-${VERSION}-macos-${ARCH}.dmg"
ZIP_NAME="LumaSway-${VERSION}-macos-${ARCH}.zip"
CLI_NAME="lumasway-cli-${VERSION}-macos-${ARCH}.tar.gz"

echo "[1/4] Creating ${ZIP_NAME}..."
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${OUT_DIR}/${ZIP_NAME}"

echo "[2/4] Creating ${DMG_NAME}..."
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/LumaSway.app"
ln -s /Applications "${STAGE_DIR}/Applications"
hdiutil create \
  -volname "LumaSway ${VERSION}" \
  -srcfolder "${STAGE_DIR}" \
  -ov \
  -format UDZO \
  "${OUT_DIR}/${DMG_NAME}" >/dev/null
rm -rf "${STAGE_DIR}"

echo "[3/4] Creating standalone CLI archive ${CLI_NAME}..."
tar -czf "${OUT_DIR}/${CLI_NAME}" \
  -C "${APP_BUNDLE}/Contents/Helpers" lumasway lumasway-scenes lumasway-portrait lumasway-hdr lumasway-decode \
  -C "${ROOT}" LICENSE THIRD_PARTY_NOTICES

echo "[4/4] Writing SHA256SUMS.txt..."
(
  cd "${OUT_DIR}"
  shasum -a 256 "${DMG_NAME}" "${ZIP_NAME}" "${CLI_NAME}" > SHA256SUMS.txt
)

echo "[PASS] Packaged macOS release artifacts in ${OUT_DIR}:"
ls -lh "${OUT_DIR}"
