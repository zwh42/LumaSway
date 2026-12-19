#!/bin/bash
# Native Mac App Store archive, isolated from the direct-download SwiftPM build.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
out="$root/target/mac-store"
src="$root/distribution/mac-app-store"
team="${LUMASWAY_TEAM_ID:?Set LUMASWAY_TEAM_ID to the signing team}"
number="${LUMASWAY_BUILD_NUMBER:?Set a new Mac build number}"
bundle="${LUMASWAY_STORE_BUNDLE_ID:-com.lumasway.ios}"
version="$(cargo metadata --no-deps --format-version 1 | python3 -c 'import json,sys;print(next(p["version"] for p in json.load(sys.stdin)["packages"] if p["name"]=="lumasway-ffi"))')"
[[ "$number" =~ ^[1-9][0-9]*$ ]] || { echo 'Invalid build number.' >&2; exit 2; }
[[ "$(uname -m)" = arm64 ]] || { echo 'Run on Apple silicon.' >&2; exit 2; }
action="${1:-archive}"
case "$action" in archive|export|build) ;; *) echo 'Expected build, archive or export.' >&2; exit 2;; esac
# Xcode creates CodeResources during signing and embeds a profile on export.
# Keep a private caller umask (e.g. 077) from making these root-only in the PKG.
store_xcodebuild() (
  umask 022
  exec xcodebuild "$@"
)
mkdir -p "$out"
dest="$out/$version-$number"
mkdir -p "$dest"
auth=(-allowProvisioningUpdates)
if [[ "${LUMASWAY_USE_ASC_KEY:-0}" == 1 ]]; then
  keyid="$(asc auth status --output json | python3 -c 'import sys,json;print(next(x["keyId"] for x in json.load(sys.stdin)["credentials"] if x["isDefault"]))')"
  keypath="${ASC_PRIVATE_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$keyid.p8}"
  [[ -f "$keypath" ]] || { echo 'Set ASC_PRIVATE_KEY_PATH to the active ASC key file.' >&2; exit 1; }
  auth+=(-authenticationKeyPath "$keypath" -authenticationKeyID "$keyid" -authenticationKeyIssuerID "$(asc auth issuer-id)")
fi
archive="$dest/LumaSway.xcarchive"
if [[ "$action" == export ]]; then
  # Export never uploads. Validate the signed PKG before submitting to Apple.
  python3 - "$dest/ExportOptions.plist" "$team" <<'PY'
import plistlib,sys
with open(sys.argv[1],"wb") as f:
    plistlib.dump(dict(method="app-store-connect", destination="export", teamID=sys.argv[2],
                       signingStyle="automatic", manageAppVersionAndBuildNumber=False,
                       uploadSymbols=True, testFlightInternalTestingOnly=False),f)
PY
  store_xcodebuild -exportArchive -archivePath "$archive" -exportPath "$dest/export" \
    -exportOptionsPlist "$dest/ExportOptions.plist" "${auth[@]}"
  pkgutil --check-signature "$dest/export/LumaSway.pkg"
  python3 "$src/verify.py" "$dest/export/LumaSway.pkg" "$bundle" "$version" "$number"
  shasum -a 256 "$dest/export/LumaSway.pkg"
  exit 0
fi
MACOSX_DEPLOYMENT_TARGET=15.0 cargo build --release --locked --target-dir "$out/engine" \
  -p lumasway-ffi --features lumasway-ffi/local-advisor-only
(cd "$src" && xcodegen generate)
args=(-project "$src/LumaSwayStore.xcodeproj" -scheme LumaSway -configuration Release
      -destination 'generic/platform=macOS' -derivedDataPath "$out/Xcode"
      "DEVELOPMENT_TEAM=$team" "PRODUCT_BUNDLE_IDENTIFIER=$bundle"
      "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$number")
if [[ "$action" == archive ]]; then
  store_xcodebuild "${args[@]}" "${auth[@]}" -archivePath "$archive" archive
  app="$archive/Products/Applications/LumaSway.app"
else
  store_xcodebuild "${args[@]}" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual build
  app="$out/Xcode/Build/Products/Release/LumaSway.app"
fi
codesign --verify --deep --strict "$app"
python3 "$src/verify.py" "$app" "$bundle" "$version" "$number"
