#!/usr/bin/env bash
# Builds `BayaanCore.xcframework` from Rust `bayaan-ffi` for iOS device (`aarch64-apple-ios`)
# and Apple Silicon iOS Simulator (`aarch64-apple-ios-sim`), plus syncs Swift UniFFI bindings.
#
# Prerequisites (macOS with Xcode):
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim
#
# Usage:
#   ./scripts/build-xcframework.sh [--simulator-only]
#
# Options:
#   --simulator-only   Build and package only the Apple Silicon simulator slice
#                      (faster; used by CI and for local simulator runs).
#
# Output (gitignored):
#   ios/Frameworks/BayaanCore.xcframework

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

SIMULATOR_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --simulator-only) SIMULATOR_ONLY=1 ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [--simulator-only]" >&2
      exit 1
      ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "build-xcframework.sh requires macOS with Xcode installed." >&2
  exit 1
fi

JOBS="${CARGO_BUILD_JOBS:-2}"
TARGET_DIR="${CARGO_TARGET_DIR:-target}"
OUT_DIR="ios/Frameworks"
XCFRAMEWORK_PATH="${OUT_DIR}/BayaanCore.xcframework"
HEADERS_DIR="ios/Sources/BayaanFFIInternal/include"

echo "==> Ensuring Swift UniFFI headers & bindings are up to date..."
CARGO_BUILD_JOBS="$JOBS" ./scripts/build-uniffi.sh --sync

if [[ "$SIMULATOR_ONLY" -eq 0 ]]; then
  echo "==> Cross-compiling bayaan-ffi staticlib for aarch64-apple-ios (device)..."
  IPHONEOS_DEPLOYMENT_TARGET=17.0 CARGO_BUILD_JOBS="$JOBS" cargo build -p bayaan-ffi \
    --release \
    --no-default-features \
    --lib \
    --target aarch64-apple-ios
fi

echo "==> Cross-compiling bayaan-ffi staticlib for aarch64-apple-ios-sim (simulator)..."
IPHONEOS_DEPLOYMENT_TARGET=17.0 CARGO_BUILD_JOBS="$JOBS" cargo build -p bayaan-ffi \
  --release \
  --no-default-features \
  --lib \
  --target aarch64-apple-ios-sim

mkdir -p "$OUT_DIR"
rm -rf "$XCFRAMEWORK_PATH"

# Stage C headers without module.modulemap so ProcessXCFramework into
# BUILT_PRODUCTS_DIR/include does not redefine SwiftPM's BayaanFFIInternal modulemap.
STAGED_HEADERS="$(mktemp -d)"
trap 'rm -rf "$STAGED_HEADERS"' EXIT
cp "${HEADERS_DIR}/BayaanFFIFFI.h" "${HEADERS_DIR}/BayaanModelsFFI.h" "$STAGED_HEADERS/"

echo "==> Packaging ${XCFRAMEWORK_PATH}..."
XCFRAMEWORK_ARGS=()
if [[ "$SIMULATOR_ONLY" -eq 0 ]]; then
  XCFRAMEWORK_ARGS+=(
    -library "${TARGET_DIR}/aarch64-apple-ios/release/libbayaan_ffi.a"
    -headers "$STAGED_HEADERS"
  )
fi
XCFRAMEWORK_ARGS+=(
  -library "${TARGET_DIR}/aarch64-apple-ios-sim/release/libbayaan_ffi.a"
  -headers "$STAGED_HEADERS"
)
xcodebuild -create-xcframework "${XCFRAMEWORK_ARGS[@]}" -output "$XCFRAMEWORK_PATH"

echo "==> Built ${XCFRAMEWORK_PATH} successfully."
