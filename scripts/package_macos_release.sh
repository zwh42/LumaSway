#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${LUMASWAY_VERSION:-0.1.0}"
ARCH="${LUMASWAY_ARCH:-$(uname -m)}"
APP_BUNDLE="${ROOT}/build/LumaSway.app"
OUT_DIR="${ROOT}/build/release"
STAGE_DIR="${ROOT}/build/dmg-stage"

if [[ ! -d "${APP_BUNDLE}" ]]; then
  echo "App bundle missing at ${APP_BUNDLE}; building first..."
  LUMASWAY_VERSION="${VERSION}" "${ROOT}/scripts/build_macos_app.sh"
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
  -C "${APP_BUNDLE}/Contents/Helpers" lumasway \
  -C "${ROOT}" LICENSE THIRD_PARTY_NOTICES

echo "[4/4] Writing SHA256SUMS.txt..."
(
  cd "${OUT_DIR}"
  shasum -a 256 "${DMG_NAME}" "${ZIP_NAME}" "${CLI_NAME}" > SHA256SUMS.txt
)

echo "[PASS] Packaged macOS release artifacts in ${OUT_DIR}:"
ls -lh "${OUT_DIR}"
