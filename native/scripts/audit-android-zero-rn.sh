#!/usr/bin/env bash
# Deterministic Zero-RN / Zero-Expo / Zero-Hermes / Zero-Skia & 16 KB ELF
# Certification Audit for Bayaan Native Android (`bayaan-native`).
#
# Performs reproducible, fail-closed checks across:
#   1. Repo root (`-maxdepth 1`) + source tree (`android/`, `crates/`, `scripts/`, `licenses/`)
#      for forbidden RN/Expo/Node/CocoaPods/JS/TS/bundle files, deleted legacy Kotlin/raw files,
#      duplicate `res/font/`, staged `.so` hygiene, and all 5 canonical legal license texts (SHA-256).
#   2. Gradle build files, `libs.versions.toml`, `proguard-rules.pro`, XML configs
#      (`locales_config.xml`, `automotive_app_desc.xml`, `file_paths.xml`, all 12 Glance
#      `widget_*_info.xml`), `Cargo.toml` manifests, and optional resolved `releaseRuntimeClasspath`
#      OkHttp >= 4.12.1 security floor (`--gradle-deps`).
#   3. Source `AndroidManifest.xml` (main + debug): permissions, `supportsRtl`, `localeConfig`,
#      zero `SYSTEM_ALERT_WINDOW`/exact-alarms/`RECORD_AUDIO` (default Release), all 12 Glance
#      widget receivers, 5 `APPWIDGET_CONFIGURE` activities, `WidgetCommandActivity`,
#      `MidnightReceiver`, `ContextClockReceiver`, `ReminderReceiver`, `CarArtworkProvider`, `BayaanMediaService`,
#      `FileProvider`, WorkManager `dataSync`, `AppLocalesMetadataHolderService`, `bayaan://`,
#      and `ACTION_SEND`/`ACTION_SEND_MULTIPLE` (`audio/*`) Share-In.
#   4. Source Kotlin/Java imports & runtime identifiers (zero RN/Expo/Hermes/JSI/FBJNI/Skia/
#      Reanimated/Worklets/ProcessPhoenix/Khatmah/ReminderBootReceiver/PreviewBayaanRepository/
#      QuranCatalog/BayaanAudioArbiter/deleted stores/legacy SharedPreferences/ONNX-when-off).
#   5. Compiled Release APK(s) (`--apk <path>`):
#      - `zipalign -c -P 16 4` + pure-Python 16 KB uncompressed `.so` ZIP payload offset check
#      - 100% 16 KB ELF `PT_LOAD` alignment (`p_align >= 16384`, power-of-two, `p_offset ≡ p_vaddr
#        (mod 16384)`) across EVERY `.so` of all four ABIs (`readelf -lW` + pure-Python ELF32/ELF64)
#      - Zero forbidden `.so` libs & archive entries (`index.android.bundle`, `expo-*`, etc.)
#      - Compiled `AndroidManifest.xml` identity (`applicationId=com.bayaan.app`, `minSdk=24`,
#        `targetSdk=36`, `versionCode >= 2906`, non-debuggable, non-cleartext), permissions, and all
#        required components (`aapt2 dump badging/permissions/xmltree` + pure-Python AXML fallback)
#      - Bundled legal licenses (`assets/licenses/*.txt`) with exact SHA-256 parity
#      - Every `classes*.dex` (`dexdump -f` + pure-Python DEX class/type/string scan + R8 survival)
#   6. Compiled Play Store Release AAB(s) (`--aab <path>`):
#      - 100% 16 KB ELF `PT_LOAD` alignment on EVERY `base/lib/*/*.so`
#      - Zero forbidden `.so` libs & archive entries
#      - Full Protobuf `base/manifest/AndroidManifest.xml` (`aapt.pb.XmlNode`) verification
#      - Bundled legal licenses with exact SHA-256 parity
#      - Every `base/dex/classes*.dex` scan + R8 survival
#   Extra: Optional `--debug-apk <path>` DEX scan and `--mapping <path>` R8 pre-obfuscation scan.
#
# This script reads the command line; the checks are Python modules in scripts/audit-android/.
# Zero third-party Python dependencies; zero `./gradlew` or `cargo ndk` invocations.
# Portable across macOS (Bash 3.2+) and Linux CI / Modal containers.
#
# Usage:
#   ./scripts/audit-android-zero-rn.sh [options]
#
# Exits 0 ONLY when 100% of checks pass with ZERO violations; exits 1 on ANY violation;
# exits 2 on CLI usage error.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

APK_PATHS=()
AAB_PATHS=()
DEBUG_APK=""
MAPPING_FILE=""
GRADLE_DEPS_FILE=""
JSON_OUT=""
ALLOW_RECITATION=0
REQUIRE_SDK_TOOLS=0
ALLOW_PURE_PYTHON_FALLBACK=0
SKIP_BUNDLED_ASSETS=0
SOURCE_ONLY=0

usage() {
  cat <<'EOF'
Usage: ./scripts/audit-android-zero-rn.sh [options]

Options:
  --repo <path>                 Repository/worktree root to audit (default: repo containing this script).
  --source-only                 Run source/Gradle/manifest/Kotlin audit only (default when no --apk/--aab).
  --apk <path>                  Path to a compiled Release APK to audit (repeatable).
  --aab <path>                  Path to a compiled Play Store Release AAB to audit (repeatable).
  --debug-apk <path>            Optional unminified Debug APK for extra DEX class hygiene scan.
  --mapping <path>              Optional Release R8 mapping.txt for pre-obfuscation class scan.
  --gradle-deps <path>          Optional saved `./gradlew :app:dependencies --configuration releaseRuntimeClasspath` output.
  --allow-recitation            Permit opt-in RECITATION_AVAILABLE=true builds (RECORD_AUDIO + libonnxruntime.so).
  --require-sdk-tools           Fail closed if zipalign / aapt2 / dexdump / readelf are absent.
  --allow-pure-python-fallback  Allow pure-Python ELF / 16KB-ZIP / AXML / Protobuf / DEX verifiers when SDK tools are absent.
  --skip-bundled-assets         Skip bundled legal license verification inside APK/AAB (un-staged skeleton builds only).
  --json-out <path>             Write structured JSON audit report to <path>.
  -h, --help                    Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      [[ $# -ge 2 ]] || { echo "ERROR: --repo requires a path argument" >&2; exit 2; }
      REPO_ROOT="$2"
      shift 2
      ;;
    --source-only)
      SOURCE_ONLY=1
      shift
      ;;
    --apk)
      [[ $# -ge 2 ]] || { echo "ERROR: --apk requires a path argument" >&2; exit 2; }
      APK_PATHS+=("$2")
      shift 2
      ;;
    --aab)
      [[ $# -ge 2 ]] || { echo "ERROR: --aab requires a path argument" >&2; exit 2; }
      AAB_PATHS+=("$2")
      shift 2
      ;;
    --debug-apk)
      [[ $# -ge 2 ]] || { echo "ERROR: --debug-apk requires a path argument" >&2; exit 2; }
      DEBUG_APK="$2"
      shift 2
      ;;
    --mapping)
      [[ $# -ge 2 ]] || { echo "ERROR: --mapping requires a path argument" >&2; exit 2; }
      MAPPING_FILE="$2"
      shift 2
      ;;
    --gradle-deps)
      [[ $# -ge 2 ]] || { echo "ERROR: --gradle-deps requires a path argument" >&2; exit 2; }
      GRADLE_DEPS_FILE="$2"
      shift 2
      ;;
    --allow-recitation)
      ALLOW_RECITATION=1
      shift
      ;;
    --require-sdk-tools)
      REQUIRE_SDK_TOOLS=1
      shift
      ;;
    --allow-pure-python-fallback)
      ALLOW_PURE_PYTHON_FALLBACK=1
      shift
      ;;
    --skip-bundled-assets)
      SKIP_BUNDLED_ASSETS=1
      shift
      ;;
    --json-out)
      [[ $# -ge 2 ]] || { echo "ERROR: --json-out requires a path argument" >&2; exit 2; }
      JSON_OUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "${REQUIRE_SDK_TOOLS}" -eq 1 && "${ALLOW_PURE_PYTHON_FALLBACK}" -eq 1 ]]; then
  echo "ERROR: --require-sdk-tools and --allow-pure-python-fallback are mutually exclusive" >&2
  exit 2
fi

if [[ "${SOURCE_ONLY}" -eq 1 && ( ${#APK_PATHS[@]} -gt 0 || ${#AAB_PATHS[@]} -gt 0 ) ]]; then
  echo "ERROR: --source-only cannot be combined with --apk or --aab" >&2
  exit 2
fi

if ! command -v python3 >/dev/null 2>&1; then
  echo "ERROR: python3 is required to run audit-android-zero-rn.sh" >&2
  exit 2
fi

# Build Python CLI arguments safely (Bash 3.2 compatible with empty arrays under set -u).
PY_ARGS=("--repo" "${REPO_ROOT}")
if [[ ${#APK_PATHS[@]} -gt 0 ]]; then
  for apk in "${APK_PATHS[@]}"; do
    PY_ARGS+=("--apk" "${apk}")
  done
fi
if [[ ${#AAB_PATHS[@]} -gt 0 ]]; then
  for aab in "${AAB_PATHS[@]}"; do
    PY_ARGS+=("--aab" "${aab}")
  done
fi
if [[ -n "${DEBUG_APK}" ]]; then
  PY_ARGS+=("--debug-apk" "${DEBUG_APK}")
fi
if [[ -n "${MAPPING_FILE}" ]]; then
  PY_ARGS+=("--mapping" "${MAPPING_FILE}")
fi
if [[ -n "${GRADLE_DEPS_FILE}" ]]; then
  PY_ARGS+=("--gradle-deps" "${GRADLE_DEPS_FILE}")
fi
if [[ "${ALLOW_RECITATION}" -eq 1 ]]; then
  PY_ARGS+=("--allow-recitation")
fi
if [[ "${REQUIRE_SDK_TOOLS}" -eq 1 ]]; then
  PY_ARGS+=("--require-sdk-tools")
fi
if [[ "${ALLOW_PURE_PYTHON_FALLBACK}" -eq 1 ]]; then
  PY_ARGS+=("--allow-pure-python-fallback")
fi
if [[ "${SKIP_BUNDLED_ASSETS}" -eq 1 ]]; then
  PY_ARGS+=("--skip-bundled-assets")
fi
if [[ -n "${JSON_OUT}" ]]; then
  PY_ARGS+=("--json-out" "${JSON_OUT}")
fi

# The checks are the Python parts in audit-android/, next to this script. -B leaves no __pycache__ in the tree.
python3 -B "${SCRIPT_DIR}/audit-android" "${PY_ARGS[@]}"
