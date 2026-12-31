#!/usr/bin/env bash
# Deterministically stages pinned `onnxruntime.xcframework` (onnxruntime-c 1.24.3,
# matching origin/develop `ios/Podfile.lock`) into gitignored
# `ios/Frameworks/onnxruntime.xcframework`.
#
# Resolution order (deterministic, pinned to origin/develop):
#   1. `BAYAAN_ORT_XCFRAMEWORK` explicit directory override
#   2. `${BAYAAN_RN_DIR}/ios/Pods/onnxruntime-c/onnxruntime.xcframework`
#      (`BAYAAN_RN_DIR` defaults to the enclosing checkout `..` if present,
#      else `../Bayaan`)
#   3. Sibling `../Bayaan/ios/Pods/onnxruntime-c/onnxruntime.xcframework`
#   4. Local CocoaPods Release cache (`~/Library/Caches/CocoaPods/Pods/Release/onnxruntime-c/1.24.3-*/`)
#   5. Local Bayaan ORT cache (`~/.cache/bayaan/ort/1.24.3/onnxruntime.xcframework`)
#   6. Optional local offload cache (`BAYAAN_ASSETS_OFFLOAD_DIR/ort/1.24.3/onnxruntime.xcframework`)
#   7. Pinned official release archive download (`pod-archive-onnxruntime-c-1.24.3.zip`)
#      verified against pinned slice SHA-256 digests before staging
#   8. When that download fails, the same version from Microsoft's NuGet package: the package is
#      verified against its own pinned SHA-256, and its slices, whose binaries differ from the pod's,
#      against pinned digests of their own
#
# Usage:
#   ./scripts/stage-ios-ort.sh [--dry-run] [--check] [-h|--help]

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PARENT_DIR="$(cd "${REPO_ROOT}/.." && pwd)"
GRANDPARENT_DIR="$(cd "${PARENT_DIR}/.." && pwd)"
GDRIVE_OFFLOAD="${BAYAAN_ASSETS_OFFLOAD_DIR:-${HOME}/.cache/bayaan/assets-offload}"

# Pinned ONNX Runtime C pod version & cryptographic slice digests (origin/develop Podfile.lock).
ORT_VERSION="1.24.3"
ORT_IOS_ARM64_SHA256="369642f5b3241d2e4ebdc03aab5f5c62bc40bb24d9e87ba72ee543a2c72a4cd5"
ORT_IOS_SIM_SHA256="e9ee37d55892cf74ce9bd276c618e82537a3a21f3b1172517fca6f791f226d39"
ORT_ARCHIVE_URL="${BAYAAN_ORT_ARCHIVE_URL:-https://download.onnxruntime.ai/pod-archive-onnxruntime-c-${ORT_VERSION}.zip}"
ORT_ARCHIVE_SHA256="${BAYAAN_ORT_ARCHIVE_SHA256:-}"
ORT_CACHE_DIR="${BAYAAN_ORT_CACHE_DIR:-${HOME}/.cache/bayaan/ort/${ORT_VERSION}}"
DEST="${REPO_ROOT}/ios/Frameworks/onnxruntime.xcframework"
SKIP_VERIFY="${BAYAAN_ORT_SKIP_VERIFY:-0}"

# The second source of the same version. The host of the archive above has served a certificate for another domain.
ORT_NUPKG_URL="https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/${ORT_VERSION}/microsoft.ml.onnxruntime.${ORT_VERSION}.nupkg"
ORT_NUPKG_SHA256="e4ab3b236c1b803e1e7167fe9a75caa1b82a2fd4ae82abbd130937c07517bcdb"
ORT_NUGET_IOS_ARM64_SHA256="6e369e48d5c12efc0f9622fa308010c7be7fb31b1b84fd8f23a72df2a380630e"
ORT_NUGET_IOS_SIM_SHA256="2d5dd5e68ee912ae74e8a5c541190bf7e2464c6af8c64dabbef4070d143889dc"

DRY_RUN=0
CHECK_ONLY=0

usage() {
  sed -n '2,23p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --check)
      CHECK_ONLY=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -n "${BAYAAN_RN_DIR:-}" ]]; then
  RN_DIR="${BAYAAN_RN_DIR}"
elif [[ -f "${PARENT_DIR}/package.json" && -d "${PARENT_DIR}/ios" ]]; then
  RN_DIR="${PARENT_DIR}"
else
  RN_DIR="${PARENT_DIR}/Bayaan"
fi

sha256_file() {
  local f="$1"
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$f" | awk '{print $1}'
  else
    sha256sum "$f" | awk '{print $1}'
  fi
}

verify_xcframework() {
  local xcf="$1"
  local arm64_bin="${xcf}/ios-arm64/onnxruntime.framework/onnxruntime"
  local sim_bin="${xcf}/ios-arm64_x86_64-simulator/onnxruntime.framework/onnxruntime"
  local plist="${xcf}/ios-arm64/onnxruntime.framework/Info.plist"

  if [[ ! -f "${arm64_bin}" || ! -f "${sim_bin}" ]]; then
    echo "error: incomplete onnxruntime.xcframework at ${xcf} (missing iOS device or simulator slice)." >&2
    return 1
  fi

  if [[ "${SKIP_VERIFY}" -eq 1 ]]; then
    return 0
  fi

  if [[ -f "${plist}" ]] && command -v plutil >/dev/null 2>&1; then
    local ver
    ver="$(plutil -extract CFBundleShortVersionString raw "${plist}" 2>/dev/null || true)"
    if [[ -n "${ver}" && "${ver}" != "${ORT_VERSION}" ]]; then
      echo "error: onnxruntime.xcframework version mismatch at ${xcf} (got ${ver}, expected ${ORT_VERSION})." >&2
      return 1
    fi
  fi

  local got_arm64 got_sim
  got_arm64="$(sha256_file "${arm64_bin}")"
  got_sim="$(sha256_file "${sim_bin}")"

  # Both slices of the NuGet package of this version are as good as both slices of the pod's archive.
  if [[ "${got_arm64} ${got_sim}" == "${ORT_NUGET_IOS_ARM64_SHA256} ${ORT_NUGET_IOS_SIM_SHA256}" ]]; then
    return 0
  fi

  if [[ "${got_arm64}" != "${ORT_IOS_ARM64_SHA256}" ]]; then
    echo "error: ios-arm64 SHA-256 mismatch at ${xcf}" >&2
    echo "  expected: ${ORT_IOS_ARM64_SHA256}" >&2
    echo "  actual:   ${got_arm64}" >&2
    return 1
  fi
  if [[ "${got_sim}" != "${ORT_IOS_SIM_SHA256}" ]]; then
    echo "error: ios-simulator SHA-256 mismatch at ${xcf}" >&2
    echo "  expected: ${ORT_IOS_SIM_SHA256}" >&2
    echo "  actual:   ${got_sim}" >&2
    return 1
  fi
  return 0
}

if [[ "${CHECK_ONLY}" -eq 1 ]]; then
  if [[ ! -d "${DEST}" ]]; then
    echo "error: ${DEST} does not exist." >&2
    exit 1
  fi
  verify_xcframework "${DEST}"
  echo "Verified ${DEST} (onnxruntime-c ${ORT_VERSION}, pinned SHA-256 OK)."
  exit 0
fi

CANDIDATES=(
  "${BAYAAN_ORT_XCFRAMEWORK:-}"
  "${RN_DIR}/ios/Pods/onnxruntime-c/onnxruntime.xcframework"
  "${PARENT_DIR}/Bayaan/ios/Pods/onnxruntime-c/onnxruntime.xcframework"
  "${GRANDPARENT_DIR}/Bayaan/ios/Pods/onnxruntime-c/onnxruntime.xcframework"
  "${ORT_CACHE_DIR}/onnxruntime.xcframework"
  "${GDRIVE_OFFLOAD}/ort/${ORT_VERSION}/onnxruntime.xcframework"
)

# Append any local CocoaPods Release cache matches for pinned version 1.24.3.
PODS_CACHE_BASE="${HOME}/Library/Caches/CocoaPods/Pods/Release/onnxruntime-c"
if [[ -d "${PODS_CACHE_BASE}" ]]; then
  while IFS= read -r -d '' cached_xcf; do
    CANDIDATES+=("${cached_xcf}")
  done < <(find "${PODS_CACHE_BASE}" -maxdepth 2 -type d -path "*/${ORT_VERSION}*/onnxruntime.xcframework" -print0 2>/dev/null | sort -z)
fi

SRC=""
for c in "${CANDIDATES[@]}"; do
  if [[ -n "$c" && -d "$c" ]]; then
    if verify_xcframework "$c" 2>/dev/null; then
      SRC="$c"
      break
    fi
  fi
done

if [[ -z "${SRC}" ]]; then
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    echo "[dry-run] would download ${ORT_ARCHIVE_URL} (the pinned NuGet package when that fails) -> ${ORT_CACHE_DIR}/onnxruntime.xcframework (verify pinned SHA-256) and stage to ${DEST}"
    exit 0
  fi

  echo "==> No verified local onnxruntime-c ${ORT_VERSION} found; downloading pinned release archive..."
  mkdir -p "${ORT_CACHE_DIR}"
  TMP_DIR="$(mktemp -d "${ORT_CACHE_DIR}/.stage-ort.XXXXXX")"
  trap 'rm -rf "${TMP_DIR}"' EXIT
  ARCHIVE_PART="${TMP_DIR}/pod-archive-onnxruntime-c-${ORT_VERSION}.zip.part"

  if curl -fsSL --retry 3 --retry-delay 2 -o "${ARCHIVE_PART}" "${ORT_ARCHIVE_URL}"; then
    if [[ -n "${ORT_ARCHIVE_SHA256}" ]]; then
      GOT_ARCHIVE_SHA="$(sha256_file "${ARCHIVE_PART}")"
      if [[ "${GOT_ARCHIVE_SHA}" != "${ORT_ARCHIVE_SHA256}" ]]; then
        echo "error: downloaded archive SHA-256 mismatch (expected ${ORT_ARCHIVE_SHA256}, got ${GOT_ARCHIVE_SHA})." >&2
        exit 1
      fi
    fi
    unzip -q "${ARCHIVE_PART}" -d "${TMP_DIR}/extracted"
  else
    echo "warning: failed to download ${ORT_ARCHIVE_URL}; taking the same version from Microsoft's NuGet package." >&2
    NUPKG_PART="${TMP_DIR}/onnxruntime-${ORT_VERSION}.nupkg.part"
    if ! curl -fsSL --retry 3 --retry-delay 2 -o "${NUPKG_PART}" "${ORT_NUPKG_URL}"; then
      echo "error: failed to download ${ORT_NUPKG_URL}." >&2
      echo "Provide a verified local framework via BAYAAN_ORT_XCFRAMEWORK or run 'pod install' in ${RN_DIR}/ios." >&2
      exit 1
    fi
    GOT_NUPKG_SHA="$(sha256_file "${NUPKG_PART}")"
    if [[ "${GOT_NUPKG_SHA}" != "${ORT_NUPKG_SHA256}" ]]; then
      echo "error: NuGet package SHA-256 mismatch (expected ${ORT_NUPKG_SHA256}, got ${GOT_NUPKG_SHA})." >&2
      exit 1
    fi
    NUPKG_XCF_ZIP="runtimes/ios/native/onnxruntime.xcframework.zip"
    unzip -q "${NUPKG_PART}" "${NUPKG_XCF_ZIP}" -d "${TMP_DIR}/nupkg"
    unzip -q "${TMP_DIR}/nupkg/${NUPKG_XCF_ZIP}" -d "${TMP_DIR}/extracted"
  fi

  EXTRACTED_XCF="${TMP_DIR}/extracted/onnxruntime.xcframework"
  if [[ ! -d "${EXTRACTED_XCF}" ]]; then
    EXTRACTED_XCF="$(find "${TMP_DIR}/extracted" -maxdepth 3 -type d -name 'onnxruntime.xcframework' | head -n 1 || true)"
  fi
  if [[ -z "${EXTRACTED_XCF}" || ! -d "${EXTRACTED_XCF}" ]]; then
    echo "error: onnxruntime.xcframework not found inside downloaded archive." >&2
    exit 1
  fi

  verify_xcframework "${EXTRACTED_XCF}"
  rm -rf "${ORT_CACHE_DIR}/onnxruntime.xcframework"
  mv "${EXTRACTED_XCF}" "${ORT_CACHE_DIR}/onnxruntime.xcframework"
  SRC="${ORT_CACHE_DIR}/onnxruntime.xcframework"
fi

if [[ "${DRY_RUN}" -eq 1 ]]; then
  echo "[dry-run] would stage verified onnxruntime.xcframework (${ORT_VERSION}) from ${SRC} -> ${DEST}"
  exit 0
fi

verify_xcframework "${SRC}"
mkdir -p "$(dirname "${DEST}")"
STAGE_TMP="${DEST}.part.$$"
rm -rf "${STAGE_TMP}"
cp -R "${SRC}" "${STAGE_TMP}"
rm -rf "${DEST}"
mv "${STAGE_TMP}" "${DEST}"
if [[ "${SKIP_VERIFY}" -eq 1 ]]; then
  echo "Staged ${DEST} (onnxruntime-c ${ORT_VERSION}, SHA-256 NOT verified: BAYAAN_ORT_SKIP_VERIFY=1) from ${SRC}"
else
  echo "Staged ${DEST} (onnxruntime-c ${ORT_VERSION}, pinned SHA-256 verified) from ${SRC}"
fi
