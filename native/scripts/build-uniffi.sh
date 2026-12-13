#!/usr/bin/env bash
# Generates Kotlin (Android) and Swift (iOS/macOS) UniFFI bindings from `bayaan-ffi`.
#
# Usage:
#   ./scripts/build-uniffi.sh [--release] [--sync | --check]
#
# Modes:
#   (default) Generates fresh bindings into gitignored `bindings/kotlin` and `bindings/swift`.
#   --sync    Generates bindings and copies them into `android/` and `ios/` source trees.
#   --check   Generates bindings and verifies `android/` and `ios/` copies are 100% in sync.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

PROFILE="debug"
CARGO_PROFILE_FLAG=""
MODE="generate"

for arg in "$@"; do
  case "$arg" in
    --release)
      PROFILE="release"
      CARGO_PROFILE_FLAG="--release"
      ;;
    --sync)
      MODE="sync"
      ;;
    --check)
      MODE="check"
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [--release] [--sync | --check]" >&2
      exit 1
      ;;
  esac
done

UNAME_S="$(uname -s)"
case "$UNAME_S" in
  Darwin) LIB_EXT="dylib" ;;
  Linux)  LIB_EXT="so" ;;
  *)
    echo "Unsupported host OS: $UNAME_S" >&2
    exit 1
    ;;
esac

TARGET_DIR="${CARGO_TARGET_DIR:-target}"
LIB_PATH="${TARGET_DIR}/${PROFILE}/libbayaan_ffi.${LIB_EXT}"
KOTLIN_OUT="bindings/kotlin"
SWIFT_OUT="bindings/swift"

ANDROID_KOTLIN_DIR="android/app/src/main/java/com/bayaan/core"
IOS_C_INCLUDE_DIR="ios/Sources/BayaanFFIInternal/include"
IOS_SWIFT_DIR="ios/Sources/BayaanFFI"

echo "==> Building bayaan-ffi (${PROFILE})..."
CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}" cargo build -p bayaan-ffi ${CARGO_PROFILE_FLAG}

if [[ ! -f "$LIB_PATH" ]]; then
  echo "Expected compiled cdylib at ${LIB_PATH}, but it was not found." >&2
  exit 1
fi

rm -rf "$KOTLIN_OUT" "$SWIFT_OUT"
mkdir -p "$KOTLIN_OUT" "$SWIFT_OUT"

echo "==> Generating Kotlin UniFFI bindings -> ${KOTLIN_OUT}"
CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}" cargo run -p bayaan-ffi --bin uniffi-bindgen -- generate \
  --library "$LIB_PATH" \
  --language kotlin \
  --no-format \
  --out-dir "$KOTLIN_OUT"

echo "==> Generating Swift UniFFI bindings -> ${SWIFT_OUT}"
CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}" cargo run -p bayaan-ffi --bin uniffi-bindgen -- generate \
  --library "$LIB_PATH" \
  --language swift \
  --out-dir "$SWIFT_OUT"

# Combine generated C modulemaps into one clean SwiftPM `module.modulemap`.
COMBINED_MODULEMAP="${SWIFT_OUT}/module.modulemap"
{
  cat "${SWIFT_OUT}/BayaanFFIFFI.modulemap"
  echo ""
  echo ""
  cat "${SWIFT_OUT}/BayaanModelsFFI.modulemap"
  echo ""
} > "$COMBINED_MODULEMAP"

if [[ "$MODE" == "sync" ]]; then
  if [[ -d "android" ]]; then
    echo "==> Syncing generated Kotlin bindings -> ${ANDROID_KOTLIN_DIR}"
    mkdir -p "${ANDROID_KOTLIN_DIR}/ffi" "${ANDROID_KOTLIN_DIR}/models"
    cp "${KOTLIN_OUT}/com/bayaan/core/ffi/bayaan_ffi.kt" "${ANDROID_KOTLIN_DIR}/ffi/bayaan_ffi.kt"
    cp "${KOTLIN_OUT}/com/bayaan/core/models/bayaan_models.kt" "${ANDROID_KOTLIN_DIR}/models/bayaan_models.kt"
  fi

  echo "==> Syncing generated Swift & C bindings -> ${IOS_C_INCLUDE_DIR} & ${IOS_SWIFT_DIR}"
  mkdir -p "${IOS_C_INCLUDE_DIR}" "${IOS_SWIFT_DIR}"
  cp "${SWIFT_OUT}/BayaanFFIFFI.h" "${IOS_C_INCLUDE_DIR}/BayaanFFIFFI.h"
  cp "${SWIFT_OUT}/BayaanModelsFFI.h" "${IOS_C_INCLUDE_DIR}/BayaanModelsFFI.h"
  cp "${COMBINED_MODULEMAP}" "${IOS_C_INCLUDE_DIR}/module.modulemap"
  cp "${SWIFT_OUT}/BayaanFFI.swift" "${IOS_SWIFT_DIR}/BayaanFFI.swift"
  cp "${SWIFT_OUT}/BayaanModels.swift" "${IOS_SWIFT_DIR}/BayaanModels.swift"
  echo "==> Sync complete."
elif [[ "$MODE" == "check" ]]; then
  echo "==> Checking checked-in bindings match freshly generated output..."
  if [[ -d "android" ]]; then
    diff -u "${KOTLIN_OUT}/com/bayaan/core/ffi/bayaan_ffi.kt" "${ANDROID_KOTLIN_DIR}/ffi/bayaan_ffi.kt"
    diff -u "${KOTLIN_OUT}/com/bayaan/core/models/bayaan_models.kt" "${ANDROID_KOTLIN_DIR}/models/bayaan_models.kt"
  fi
  diff -u "${SWIFT_OUT}/BayaanFFIFFI.h" "${IOS_C_INCLUDE_DIR}/BayaanFFIFFI.h"
  diff -u "${SWIFT_OUT}/BayaanModelsFFI.h" "${IOS_C_INCLUDE_DIR}/BayaanModelsFFI.h"
  diff -u "${COMBINED_MODULEMAP}" "${IOS_C_INCLUDE_DIR}/module.modulemap"
  diff -u "${SWIFT_OUT}/BayaanFFI.swift" "${IOS_SWIFT_DIR}/BayaanFFI.swift"
  diff -u "${SWIFT_OUT}/BayaanModels.swift" "${IOS_SWIFT_DIR}/BayaanModels.swift"
  echo "==> All generated bindings are 100% up to date."
else
  echo "==> Generated bindings:"
  find "$KOTLIN_OUT" "$SWIFT_OUT" -type f | sort
fi
