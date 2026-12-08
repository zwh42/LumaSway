#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

case "${PLATFORM_NAME:-iphonesimulator}" in
  iphonesimulator) target=aarch64-apple-ios-sim ;;
  iphoneos) target=aarch64-apple-ios ;;
  *) echo "Unsupported iOS build platform: $PLATFORM_NAME" >&2; exit 1 ;;
esac

export PATH="${LUMASWAY_RUST_BIN:-$HOME/.cargo/bin}:/opt/homebrew/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-18.0}"
export CARGO_PROFILE_RELEASE_DEBUG=0
# Cargo uses the target SDK selected by its linker. Xcode supplies a different
# SDKROOT for host-side Rust build scripts and proc-macros.
unset SDKROOT
args=(build --locked --release --target "$target" --target-dir "$root/target" -p lumasway-ffi)
if [[ "${CONFIGURATION:-}" == AppStore ]]; then
  args+=(--features lumasway-ffi/local-advisor-only)
fi
cargo "${args[@]}"
