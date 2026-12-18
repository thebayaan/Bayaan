#!/usr/bin/env bash
# Builds `BayaanCore.xcframework` from Rust `bayaan-ffi` for iOS device (`aarch64-apple-ios`)
# and Apple Silicon iOS Simulator (`aarch64-apple-ios-sim`), plus syncs Swift UniFFI bindings.
#
# Prerequisites (macOS with Xcode):
#   rustup target add aarch64-apple-ios aarch64-apple-ios-sim
#
# Usage:
#   ./scripts/build-xcframework.sh
#
# Output (gitignored):
#   ios/Frameworks/BayaanCore.xcframework

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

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

echo "==> Cross-compiling bayaan-ffi staticlib for aarch64-apple-ios (device)..."
IPHONEOS_DEPLOYMENT_TARGET=17.0 CARGO_BUILD_JOBS="$JOBS" cargo build -p bayaan-ffi \
  --release \
  --no-default-features \
  --lib \
  --target aarch64-apple-ios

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
xcodebuild -create-xcframework \
  -library "${TARGET_DIR}/aarch64-apple-ios/release/libbayaan_ffi.a" \
  -headers "$STAGED_HEADERS" \
  -library "${TARGET_DIR}/aarch64-apple-ios-sim/release/libbayaan_ffi.a" \
  -headers "$STAGED_HEADERS" \
  -output "$XCFRAMEWORK_PATH"

echo "==> Built ${XCFRAMEWORK_PATH} successfully."
