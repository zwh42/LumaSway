#!/bin/bash
# Build the two display-only home previews with the same engine and original.
set -euo pipefail
cd "$(dirname "$0")/.."
app="${LUMASWAY_CLI:-target/release/lumasway}"
source_photo="docs/planning/ios-prototype/rainy-street.jpg"
work="$(mktemp -d "${TMPDIR:-/tmp}/LumaSwayPrints.XXXXXX")"
trap 'rm -rf "$work"' EXIT
project="$work/study.photoproj"
"$app" project create --input "$source_photo" --project "$project" >/dev/null
"$app" preview --project "$project" --max-edge 960 --out "$work/StreetOriginal.jpg"
"$app" preset apply --project "$project" --preset platinum-print --strength 1 >/dev/null
"$app" preview --project "$project" --max-edge 960 --out "$work/StreetPlatinum.jpg"
mkdir -p Apps/Apple/Resources
cp "$work/StreetOriginal.jpg" "$work/StreetPlatinum.jpg" Apps/Apple/Resources/
chmod 644 Apps/Apple/Resources/Street{Original,Platinum}.jpg
