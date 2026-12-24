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
#      `MidnightReceiver`, `ContextClockReceiver`, `CarArtworkProvider`, `BayaanMediaService`,
#      `FileProvider`, WorkManager `dataSync`, `AppLocalesMetadataHolderService`, `bayaan://`,
#      and `ACTION_SEND`/`ACTION_SEND_MULTIPLE` (`audio/*`) Share-In.
#   4. Source Kotlin/Java imports & runtime identifiers (zero RN/Expo/Hermes/JSI/FBJNI/Skia/
#      Reanimated/Worklets/ProcessPhoenix/Khatmah/ReminderReceiver/PreviewBayaanRepository/
#      QuranCatalog/BayaanAudioArbiter/deleted stores/legacy SharedPreferences/ONNX-when-off).
#   5. Compiled Release APK(s) (`--apk <path>`):
#      - `zipalign -c -P 16 4` + pure-Python 16 KB uncompressed `.so` ZIP payload offset check
#      - 100% 16 KB ELF64 `PT_LOAD` alignment (`p_align >= 16384`, power-of-two, `p_offset ≡ p_vaddr
#        (mod 16384)`) across EVERY `arm64-v8a` & `x86_64` `.so` (`readelf -lW` + pure-Python ELF64)
#      - Zero forbidden `.so` libs & archive entries (`index.android.bundle`, `expo-*`, etc.)
#      - Compiled `AndroidManifest.xml` identity (`applicationId=com.bayaan.app`, `minSdk=24`,
#        `targetSdk=36`, `versionCode >= 2906`, non-debuggable, non-cleartext), permissions, and all
#        required components (`aapt2 dump badging/permissions/xmltree` + pure-Python AXML fallback)
#      - Bundled legal licenses (`assets/licenses/*.txt`) with exact SHA-256 parity
#      - Every `classes*.dex` (`dexdump -f` + pure-Python DEX class/type/string scan + R8 survival)
#   6. Compiled Play Store Release AAB(s) (`--aab <path>`):
#      - 100% 16 KB ELF64 `PT_LOAD` alignment on EVERY `base/lib/*/*.so`
#      - Zero forbidden `.so` libs & archive entries
#      - Full Protobuf `base/manifest/AndroidManifest.xml` (`aapt.pb.XmlNode`) verification
#      - Bundled legal licenses with exact SHA-256 parity
#      - Every `base/dex/classes*.dex` scan + R8 survival
#   Extra: Optional `--debug-apk <path>` DEX scan and `--mapping <path>` R8 pre-obfuscation scan.
#
# Self-contained (zero third-party Python dependencies; zero `./gradlew` or `cargo ndk` invocations).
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
  --allow-pure-python-fallback  Allow pure-Python ELF64 / 16KB-ZIP / AXML / Protobuf / DEX verifiers when SDK tools are absent.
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

python3 - "${PY_ARGS[@]}" <<'PY'
from __future__ import annotations

import argparse
import dataclasses
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path
from typing import Any

# ---------------------------------------------------------------------------
# Authoritative Production Constants (`ANDROID_SPEC.md` & `ANDROID_MILESTONE_PLANS.md`)
# ---------------------------------------------------------------------------

EXPECTED_APPLICATION_ID = "com.bayaan.app"
EXPECTED_NAMESPACE = "com.bayaan.nativeapp"
EXPECTED_MIN_SDK = 24
EXPECTED_COMPILE_SDK = 36
EXPECTED_TARGET_SDK = 36
MIN_VERSION_CODE = 2906
MIN_OKHTTP_VERSION = (4, 12, 1)
OKHTTP_USER_AGENT_RE = re.compile(r"^okhttp/\d+\.\d+")
PAGE_SIZE_16KB = 16384  # 0x4000

REQUIRED_ABIS = ("arm64-v8a", "x86_64")
ALLOWED_ABIS = frozenset(REQUIRED_ABIS)
ABI_ELF_MACHINE = {
    "arm64-v8a": 183,  # EM_AARCH64
    "x86_64": 62,      # EM_X86_64
}

REQUIRED_LOCALES = frozenset({"en", "ar"})

# Exact 5 canonical legal license files + byte sizes + SHA-256 digests
REQUIRED_LEGAL_LICENSES: dict[str, tuple[int, str]] = {
    "NPL-1.2.txt": (
        7041,
        "77526bdbfac94132e5114c3a34492c33f915e4b7f310f00b9995500d3610cab5",
    ),
    "quran-asr-small-MIT.txt": (
        1062,
        "3a9d79091d3c680c22dfa9af3dc8dfa12e62f6f9eb94bad36361393453a5583c",
    ),
    "NoorBayan-Quranic-MIT.txt": (
        1066,
        "67fecc5f5049dedccb8b2a27b5d589eae359e795fbe88b70d438a90bb1e33f9c",
    ),
    "quranic-arabic-corpus-notice.txt": (
        929,
        "1e9ee924029eb8b76e81b7584310b894d847f7caa9c8e27b282a41ba43675c03",
    ),
    "GPL-3.0.txt": (
        35149,
        "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986",
    ),
}

# All 12 canonical Jetpack Glance AppWidget receivers
# Android ties a placed widget to its receiver's class name, so the native receivers may keep the
# names the React Native app registered. Every other class under expo.modules stays forbidden.
WIDGET_RECEIVER_CLASSES: tuple[str, ...] = (
    "continuelistening.ContinueListeningReceiver",
    "continuereading.ContinueReadingReceiver",
    "quicksurah.QuickSurahReceiver",
    "pinnedreciter.PinnedReciterReceiver",
    "ayahoftheday.AyahOfTheDayReceiver",
    "tasbeeh.TasbeehReceiver",
    "recentlyplayed.RecentlyPlayedReceiver",
    "libraryshelf.LibraryShelfReceiver",
    "bedtime.BedtimeReceiver",
    "spotlight.ReciterSpotlightReceiver",
    "adhkar.AdhkarReceiver",
    "bayaannow.BayaanNowReceiver",
)
UPGRADE_WIDGET_PACKAGE = "expo.modules.bayaanwidgets"
WIDGET_RECEIVER_PACKAGE = "com.bayaan.nativeapp.widget"
REQUIRED_GLANCE_WIDGET_RECEIVERS: tuple[str, ...] = tuple(
    f"{WIDGET_RECEIVER_PACKAGE}.{name}" for name in WIDGET_RECEIVER_CLASSES
)
_UPGRADE_WIDGET_NAMES = "|".join(
    rf"{package}(?:\.{cls})?" for package, cls in (name.split(".") for name in WIDGET_RECEIVER_CLASSES)
)
FORBIDDEN_EXPO_MODULES = rf"expo\.modules(?!\.bayaanwidgets\.(?:{_UPGRADE_WIDGET_NAMES})(?![\w.]))"
_UPGRADE_WIDGET_TYPES = "|".join(name.replace(".", "/") for name in WIDGET_RECEIVER_CLASSES)
FORBIDDEN_EXPO_DEX_TYPE = rf"Lexpo/modules/(?!bayaanwidgets/(?:{_UPGRADE_WIDGET_TYPES})(?:\$[\w$]*)?;)"

# All 5 canonical APPWIDGET_CONFIGURE activities
REQUIRED_WIDGET_CONFIG_ACTIVITIES: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.quicksurah.QuickSurahConfigActivity",
    "com.bayaan.nativeapp.widget.pinnedreciter.PinnedReciterConfigActivity",
    "com.bayaan.nativeapp.widget.tasbeeh.TasbeehConfigActivity",
    "com.bayaan.nativeapp.widget.libraryshelf.LibraryShelfConfigActivity",
    "com.bayaan.nativeapp.widget.bedtime.BedtimeConfigActivity",
)

REQUIRED_WIDGET_INFO_XMLS: tuple[str, ...] = (
    "widget_continue_listening_info.xml",
    "widget_continue_reading_info.xml",
    "widget_quick_surah_info.xml",
    "widget_pinned_reciter_info.xml",
    "widget_ayah_of_the_day_info.xml",
    "widget_tasbeeh_info.xml",
    "widget_recently_played_info.xml",
    "widget_library_shelf_info.xml",
    "widget_bedtime_info.xml",
    "widget_reciter_spotlight_info.xml",
    "widget_adhkar_info.xml",
    "widget_bayaan_now_info.xml",
)

REQUIRED_WIDGET_INFRA_RECEIVERS: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.MidnightReceiver",
    "com.bayaan.nativeapp.widget.ContextClockReceiver",
)

REQUIRED_GLANCE_ACTION_CALLBACKS: tuple[str, ...] = (
    "com.bayaan.nativeapp.widget.tasbeeh.IncrementTasbeehAction",
    "com.bayaan.nativeapp.widget.tasbeeh.ResetTasbeehAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarNextAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarPrevAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarCountAction",
    "com.bayaan.nativeapp.widget.adhkar.AdhkarRestartAction",
)

REQUIRED_WORKMANAGER_WORKERS: tuple[str, ...] = (
    "com.bayaan.nativeapp.data.download.AssetDownloadWorker",
    "com.bayaan.nativeapp.widget.OverrideExpiryWorker",
    "com.bayaan.nativeapp.widget.bayaannow.BayaanNowTrackEndWorker",
)

WIDGET_COMMAND_ACTIVITY = "com.bayaan.nativeapp.widget.WidgetCommandActivity"
CAR_ARTWORK_PROVIDER = "com.bayaan.nativeapp.media.car.CarArtworkProvider"
BAYAAN_MEDIA_SERVICE = "com.bayaan.nativeapp.media.BayaanMediaService"
APP_LOCALES_SERVICE = "androidx.appcompat.app.AppLocalesMetadataHolderService"
FILE_PROVIDER = "androidx.core.content.FileProvider"
WORK_FGS_SERVICE = "androidx.work.impl.foreground.SystemForegroundService"
MAIN_ACTIVITY = "com.bayaan.nativeapp.MainActivity"
BAYAAN_APPLICATION = "com.bayaan.nativeapp.core.BayaanApplication"
BAYAAN_ENGINE_CLASS = "com.bayaan.core.ffi.BayaanEngine"

REQUIRED_PERMISSIONS: tuple[str, ...] = (
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    "android.permission.RECEIVE_BOOT_COMPLETED",
)

FORBIDDEN_PERMISSIONS_ALWAYS: tuple[str, ...] = (
    "android.permission.SYSTEM_ALERT_WINDOW",
    "android.permission.SCHEDULE_EXACT_ALARM",
    "android.permission.USE_EXACT_ALARM",
)

FORBIDDEN_PERMISSION_RECITATION_OFF = "android.permission.RECORD_AUDIO"

ROOT_FORBIDDEN_NAMES = frozenset(
    {
        "Podfile",
        "Podfile.lock",
        "Pods",
        "node_modules",
        "package.json",
        "package-lock.json",
        "yarn.lock",
        "pnpm-lock.yaml",
        "app.json",
        "index.android.bundle",
    }
)
ROOT_FORBIDDEN_GLOBS = (
    "metro.config.*",
    "babel.config.*",
    "app.config.*",
    "index.android.bundle*",
    "expo-*",
    "Expo*",
    "*.podspec",
    "*.jsbundle",
    "*.jsbundle.map",
    "*.hbc",
    "*.hermes",
    "*.ts",
    "*.tsx",
    "*.jsx",
    "*.js",
)

DELETED_NON_PARITY_PATHS: tuple[str, ...] = (
    "android/app/src/main/res/raw/widget_ayat.json",
    "android/app/src/main/res/xml/widget_daily_verse_info.xml",
    "android/app/src/main/res/xml/widget_quick_adhkar_info.xml",
    "android/app/src/main/res/xml/widget_khatmah_info.xml",
    "android/app/src/main/java/com/bayaan/nativeapp/notifications",
    "android/app/src/main/java/com/bayaan/nativeapp/ui/khatmah",
    "android/app/src/main/java/com/bayaan/nativeapp/ui/onboarding",
    "android/app/src/main/java/com/bayaan/nativeapp/data/network",
)

DELETED_NON_PARITY_FILENAMES = frozenset(
    {
        "PreviewBayaanRepository.kt",
        "QuranCatalog.kt",
        "BayaanAudioArbiter.kt",
        "HifzRecitationScreen.kt",
        "TilawaModelManager.kt",
        "LibraryStore.kt",
        "CollectionLogic.kt",
        "CollectionSections.kt",
        "ListeningHistoryRecorder.kt",
        "UploadStore.kt",
        "ShareCardPlanner.kt",
        "ShareThemes.kt",
        "HomeLogic.kt",
        "HomeStrings.kt",
        "HomeKit.kt",
        "HomeSections.kt",
        "BayaanNowHero.kt",
        "RecentSearchStore.kt",
        "SearchQueryClassifier.kt",
        "AdhkarAudio.kt",
        "AdhkarCatalog.kt",
        "AdhkarProgressStore.kt",
        "TasbihState.kt",
        "SurahBrowse.kt",
        "ReciterFilters.kt",
        "SurahDownloader.kt",
        "DailyVerseWidgetProvider.kt",
        "QuickAdhkarWidgetProvider.kt",
        "BayaanWidgetProvider.kt",
        "AyahCatalog.kt",
        "DayMath.kt",
        "WidgetLogic.kt",
        "WidgetStateStore.kt",
        "WidgetUpdateReceiver.kt",
        "WidgetUpdateScheduler.kt",
        "KhatmahContinueReadingWidgetProvider.kt",
        "RemindersPage.kt",
        "ReminderReceiver.kt",
        "AppSettingsStore.kt",
        "LanguageMetadata.kt",
        "BayaanDownloadManager.kt",
        "LocalPersistence.kt",
        "TajweedRules.kt",
        "MushafMetadata.kt",
        "MushafReadingThemes.kt",
        "ReadingThemes.kt",
        "SettingsPages.kt",
    }
)

FORBIDDEN_MANIFEST_DEPS_RE = re.compile(
    r"(react[-._]?native|com\.facebook\.react|com\.facebook\.hermes|"
    r"\bhermes\b|libhermes|libfbjni|\bfbjni\b|\bmetro\b|reanimated|"
    r"worklets|\bskia\b|rnskia|jsc-android|libjsc|processphoenix|"
    r"process-phoenix|exp\+bayaan|expo-|expo_public_|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp\.exponent|"
    r"node_modules|\byoga\b)",
    re.IGNORECASE,
)

FORBIDDEN_KOTLIN_IMPORT_RE = re.compile(
    r"^\s*import\s+("
    r"com\.facebook\.react|com\.facebook\.hermes|com\.facebook\.jni|"
    r"com\.facebook\.yoga|com\.facebook\.soloader|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp|"
    r"com\.jakewharton\.processphoenix|"
    r"com\.swmansion\.reanimated|com\.shopify\.reactnative\.skia|"
    r"org\.chromium"
    r")\b"
)

FORBIDDEN_SOURCE_FQCN_RE = re.compile(
    r"(?:com\.facebook\.(?:hermes|jni|yoga|soloader)|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp\.exponent|"
    r"com\.jakewharton\.processphoenix|"
    r"com\.swmansion\.reanimated|com\.shopify\.reactnative\.skia|"
    r"\b(?:libreactnative|libhermes|libjsi|libfbjni|libskia|libreanimated|libworklets)\b|"
    r"/car-artwork/surah-001)",
    re.IGNORECASE,
)

FORBIDDEN_LEGACY_PREFS_RE = re.compile(
    r'"(?:bayaan_home_recents|bayaan_library|bayaan_uploads|'
    r'bayaan_recent_searches|bayaan_adhkar|bayaan_app_settings|bayaan_khatmah)"'
)

FORBIDDEN_SOURCE_RUNTIME_RE = re.compile(
    r"\b("
    r"EXPO_PUBLIC_[A-Z0-9_]*|"
    r"ProcessPhoenix|"
    r"PreviewBayaanRepository|"
    r"QuranCatalog|"
    r"BayaanAudioArbiter|"
    r"ReminderReceiver|ReminderBootReceiver|BayaanReminderScheduler|RemindersPage|"
    r"KhatmahContinueReadingWidgetProvider|"
    r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager|"
    r"OnboardingScreen|OnboardingDefaults|"
    r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager|"
    r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder|"
    r"UploadStore|ShareCardPlanner|ShareThemes|"
    r"HomeLogic|HomeStrings|HomeKit|HomeSections|BayaanNowHero|"
    r"RecentSearchStore|SearchQueryClassifier|"
    r"AdhkarCatalog|AdhkarProgressStore|TasbihState|"
    r"SurahBrowse|ReciterFilters|SurahDownloader|"
    r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider|"
    r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog|"
    r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes|"
    r"SettingsPages|DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|"
    r"MutashabihatDiffHelper|DefaultBookmarkFolders|AutoScrollState|BookmarkFolder"
    r")\b"
)

FORBIDDEN_KHATMAH_DECL_OR_ROUTE_RE = re.compile(
    r"(\b(?:class|object|interface|enum\s+class|data\s+class)\s+\w*Khatmah\w*|"
    r"\bBayaanRoutes\.KHATMAH\b|bayaan://khatmah|\bui\.khatmah\b)",
    re.IGNORECASE,
)

FORBIDDEN_SO_RE_BASE = (
    r"^(?:"
    r"libreactnative.*|"
    r"libreact_.*|"
    r"libhermes.*|"
    r"libjsi.*|"
    r"libjscexecutor.*|"
    r"libjsc.*|"
    r"libfbjni.*|"
    r"libskia.*|"
    r"libreanimated.*|"
    r"libworklets.*|"
    r"libyoga.*|"
    r"libfabricjni.*|"
    r"libturbomodule.*|"
    r"libexpo.*|"
    r"libfolly.*|"
    r"libglog.*|"
    r"libmmkv.*"
    r")\.so$"
)

FORBIDDEN_SO_ONNX_RE = r"^libonnxruntime.*\.so$"

FORBIDDEN_ARCHIVE_ENTRY_RE = re.compile(
    r"(?:^|/)(?:index\.android\.bundle(?:\.map)?|main\.jsbundle(?:\.map)?|"
    r"widget_ayat\.json|expo-[^/]+|node_modules(?:/|$)|.*processphoenix.*)|"
    r"\.(?:jsbundle(?:\.map)?|hbc|hermes|jsx?|tsx?)$",
    re.IGNORECASE,
)

FORBIDDEN_MANIFEST_COMPONENT_RE = re.compile(
    r"(?:com\.facebook\.react|"
    + FORBIDDEN_EXPO_MODULES
    + r"|host\.exp|processphoenix|"
    r"Khatmah|ReminderReceiver|ReminderBootReceiver|"
    r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|WidgetUpdateReceiver|"
    r"BayaanWidgetProvider|PreviewBayaanRepository|QuranCatalog|BayaanAudioArbiter)",
    re.IGNORECASE,
)

ALLOWED_DEX_STRINGS = frozenset(
    {
        "com.facebook.react.modules.i18nmanager.I18nUtil",
        "com.facebook.react.modules.i18nmanager.I18nUtil.xml",
    }
)


def build_forbidden_so_regex(allow_recitation: bool) -> re.Pattern[str]:
    if allow_recitation:
        return re.compile(FORBIDDEN_SO_RE_BASE, re.IGNORECASE)
    return re.compile(f"(?:{FORBIDDEN_SO_RE_BASE})|(?:{FORBIDDEN_SO_ONNX_RE})", re.IGNORECASE)


def build_forbidden_dex_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"Lcom/facebook/react/",
        r"Lcom/facebook/hermes/",
        r"Lcom/facebook/jni/",
        r"Lcom/facebook/yoga/",
        r"Lcom/facebook/soloader/",
        FORBIDDEN_EXPO_DEX_TYPE,
        r"Lhost/exp/",
        r"Lorg/chromium/",
        r"Lcom/jakewharton/processphoenix/",
        r"Lcom/swmansion/reanimated/",
        r"Lcom/shopify/reactnative/skia/",
        r"Lcom/bayaan/nativeapp/.*Khatmah",
        r"KhatmahContinueReadingWidgetProvider",
        r"ReminderReceiver|ReminderBootReceiver|BayaanReminderScheduler|RemindersPage",
        r"PreviewBayaanRepository",
        r"QuranCatalog",
        r"BayaanAudioArbiter",
        r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager",
        r"OnboardingScreen|OnboardingDefaults",
        r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager",
        r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder",
        r"UploadStore|ShareCardPlanner|ShareThemes|HomeLogic|HomeStrings|HomeKit|BayaanNowHero",
        r"Lcom/bayaan/nativeapp/ui/home/HomeSections(?:Kt)?[$;]",
        r"RecentSearchStore|SearchQueryClassifier|AdhkarCatalog|AdhkarProgressStore|TasbihState",
        r"Lcom/bayaan/nativeapp/ui/surahs/SurahBrowse[;$]",
        r"ReciterFilters|SurahDownloader",
        r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider",
        r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog",
        r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes",
        r"Lcom/bayaan/nativeapp/ui/settings/SettingsPages(?:Kt)?[$;]",
        r"DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|MutashabihatDiffHelper|DefaultBookmarkFolders",
        r"AutoScrollState|BookmarkFolder",
    ]
    if not allow_recitation:
        parts.append(r"Lai/onnxruntime/")
    return re.compile("|".join(parts), re.IGNORECASE)


def build_forbidden_dex_string_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"EXPO_PUBLIC_",
        r"(?:^|/)index\.android\.bundle\b",
        r"\blibreactnative\b",
        r"\blibhermes\b",
        r"\blibjsi\b",
        r"\blibfbjni\b",
        r"\blibskia\b",
        r"\blibreanimated\b",
        r"\blibworklets\b",
        r"com\.jakewharton\.processphoenix",
        FORBIDDEN_EXPO_MODULES,
        r"com\.facebook\.react\.",
    ]
    if not allow_recitation:
        parts.append(r"\blibonnxruntime\b")
    return re.compile("|".join(parts), re.IGNORECASE)


def build_forbidden_mapping_regex(allow_recitation: bool) -> re.Pattern[str]:
    parts = [
        r"^com\.facebook\.react\.",
        r"^com\.facebook\.hermes\.",
        r"^com\.facebook\.jni\.",
        r"^com\.facebook\.yoga\.",
        r"^com\.facebook\.soloader\.",
        "^" + FORBIDDEN_EXPO_MODULES,
        r"^host\.exp\.",
        r"^org\.chromium\.",
        r"^com\.jakewharton\.processphoenix\.",
        r"^com\.swmansion\.reanimated\.",
        r"^com\.shopify\.reactnative\.skia\.",
        r"^com\.bayaan\.nativeapp\..*Khatmah",
        r"KhatmahContinueReadingWidgetProvider",
        r"ReminderReceiver|ReminderBootReceiver|BayaanReminderScheduler|RemindersPage",
        r"PreviewBayaanRepository",
        r"QuranCatalog",
        r"BayaanAudioArbiter",
        r"FallbackHifzEngine|HifzRecitationScreen|TilawaModelManager",
        r"OnboardingScreen|OnboardingDefaults",
        r"JsonLocaleStore|AppSettingsStore|BayaanApiClient|BayaanDownloadManager",
        r"LibraryStore|CollectionLogic|CollectionSections|ListeningHistoryRecorder",
        r"UploadStore|ShareCardPlanner|ShareThemes|HomeLogic|HomeStrings|HomeKit|BayaanNowHero",
        r"^com\.bayaan\.nativeapp\.ui\.home\.HomeSections(?:Kt)?(?:\$|$)",
        r"RecentSearchStore|SearchQueryClassifier|AdhkarCatalog|AdhkarProgressStore|TasbihState",
        r"^com\.bayaan\.nativeapp\.ui\.surahs\.SurahBrowse(?:\$|$)",
        r"ReciterFilters|SurahDownloader",
        r"DailyVerseWidgetProvider|QuickAdhkarWidgetProvider|BayaanWidgetProvider",
        r"WidgetStateStore|WidgetUpdateReceiver|WidgetUpdateScheduler|AyahCatalog",
        r"LocalPersistence|TajweedRules|MushafMetadata|MushafReadingThemes",
        r"^com\.bayaan\.nativeapp\.ui\.settings\.SettingsPages(?:Kt)?(?:\$|$)",
        r"DefaultMushafStudyDataSource|CanonicalAyahThemesCatalog|MutashabihatDiffHelper|DefaultBookmarkFolders",
        r"AutoScrollState|BookmarkFolder",
    ]
    if not allow_recitation:
        parts.append(r"^ai\.onnxruntime\.")
    return re.compile("|".join(parts), re.IGNORECASE)


# ---------------------------------------------------------------------------
# Audit Recorder
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class CheckResult:
    section: str
    status: str
    message: str
    details: list[str] = dataclasses.field(default_factory=list)


class AuditRecorder:
    def __init__(self) -> None:
        self.results: list[CheckResult] = []
        self.telemetry: dict[str, Any] = {}
        self._section = "general"

    def section(self, title: str) -> None:
        self._section = title
        print(f"\n{title}", flush=True)

    def pass_(self, message: str) -> None:
        self.results.append(CheckResult(self._section, "PASS", message))
        print(f"  [PASS] {message}", flush=True)

    def fail(self, message: str, details: list[str] | None = None) -> None:
        clean_details = list(details or [])
        self.results.append(CheckResult(self._section, "FAIL", message, clean_details))
        print(f"  [FAIL] {message}", file=sys.stderr, flush=True)
        for item in clean_details[:25]:
            print(f"         - {item}", file=sys.stderr, flush=True)
        if len(clean_details) > 25:
            print(
                f"         ... and {len(clean_details) - 25} more",
                file=sys.stderr,
                flush=True,
            )

    def info(self, message: str) -> None:
        self.results.append(CheckResult(self._section, "INFO", message))
        print(f"  [INFO] {message}", flush=True)

    @property
    def pass_count(self) -> int:
        return sum(1 for r in self.results if r.status == "PASS")

    @property
    def violation_count(self) -> int:
        return sum(1 for r in self.results if r.status == "FAIL")

    def to_dict(self) -> dict[str, Any]:
        return {
            "ok": self.violation_count == 0,
            "passed": self.pass_count,
            "violations": self.violation_count,
            "checks": [dataclasses.asdict(r) for r in self.results],
            "telemetry": self.telemetry,
        }


# ---------------------------------------------------------------------------
# SDK / Binutils Discovery & Semver Helpers
# ---------------------------------------------------------------------------

def _version_sort_key(name: str) -> tuple[int, ...]:
    nums = re.findall(r"\d+", name)
    return tuple(int(n) for n in nums) if nums else (0,)


def find_sdk_tool(name: str) -> str | None:
    direct = shutil.which(name)
    if direct:
        return direct
    for env_key in ("ANDROID_SDK_ROOT", "ANDROID_HOME"):
        root = os.environ.get(env_key)
        if not root:
            continue
        bt_dir = Path(root) / "build-tools"
        if not bt_dir.is_dir():
            continue
        versions = sorted(
            (p for p in bt_dir.iterdir() if p.is_dir()),
            key=lambda p: _version_sort_key(p.name),
            reverse=True,
        )
        for ver_dir in versions:
            cand = ver_dir / name
            if cand.is_file() and os.access(cand, os.X_OK):
                return str(cand)
    return None


def find_readelf_tool() -> str | None:
    for cand in ("readelf", "llvm-readelf", "greadelf"):
        found = shutil.which(cand)
        if found:
            return found
    return None


def run_tool(cmd: list[str]) -> tuple[int, str, str]:
    proc = subprocess.run(
        cmd,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    return proc.returncode, proc.stdout, proc.stderr


def parse_semver(version: str) -> tuple[int, ...] | None:
    m = re.match(r"^\s*(\d+)(?:\.(\d+))?(?:\.(\d+))?", version.strip())
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2) or 0), int(m.group(3) or 0))


def strip_trailing_line_comment(line: str) -> str:
    """Drop a trailing `// comment`, but keep a `//` inside a string literal or a URL."""
    in_string = False
    idx = 0
    while idx < len(line):
        char = line[idx]
        if in_string and char == "\\":
            idx += 2
            continue
        if not in_string and line.startswith("'\"'", idx):
            idx += 3
            continue
        if char == '"':
            in_string = not in_string
        elif not in_string and line.startswith("//", idx) and (idx == 0 or line[idx - 1] != ":"):
            return line[:idx]
        idx += 1
    return line


def parse_resolved_okhttp_versions(gradle_deps_text: str) -> list[str]:
    resolved: set[str] = set()
    arrow_re = re.compile(
        r"com\.squareup\.okhttp3:okhttp(?::[^\s]+)?\s+->\s+([0-9]+(?:\.[0-9]+)+)"
    )
    direct_re = re.compile(r"com\.squareup\.okhttp3:okhttp:([0-9]+(?:\.[0-9]+)+)")
    for raw_line in gradle_deps_text.splitlines():
        if "(c)" in raw_line:
            continue
        m_arrow = arrow_re.search(raw_line)
        if m_arrow:
            resolved.add(m_arrow.group(1))
            continue
        m_direct = direct_re.search(raw_line)
        if m_direct:
            resolved.add(m_direct.group(1))
    return sorted(resolved)


# ---------------------------------------------------------------------------
# Pure-Python Binary Parsers: ELF64, 16 KB APK ZIP, DEX, AXML, AAB Protobuf
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class Elf64LoadReport:
    valid: bool
    error: str | None = None
    e_machine: int = 0
    load_aligns: list[int] = dataclasses.field(default_factory=list)


def inspect_elf64_load_segments(data: bytes, expected_abi: str | None = None) -> Elf64LoadReport:
    if len(data) < 64 or data[:4] != b"\x7fELF":
        return Elf64LoadReport(False, "Not a valid ELF binary (bad magic or truncated header)")
    if data[4] != 2:
        return Elf64LoadReport(False, f"Expected 64-bit ELF (EI_CLASS=2), got {data[4]}")
    if data[5] != 1:
        return Elf64LoadReport(False, f"Expected little-endian ELF (EI_DATA=1), got {data[5]}")

    (e_machine,) = struct.unpack_from("<H", data, 18)
    if expected_abi in ABI_ELF_MACHINE and e_machine != ABI_ELF_MACHINE[expected_abi]:
        return Elf64LoadReport(
            False,
            f"ELF machine mismatch for ABI {expected_abi}: expected {ABI_ELF_MACHINE[expected_abi]}, got {e_machine}",
            e_machine=e_machine,
        )

    (e_phoff,) = struct.unpack_from("<Q", data, 32)
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54)
    if e_phnum == 0 or e_phentsize < 56:
        return Elf64LoadReport(
            False,
            f"Invalid program header table (e_phnum={e_phnum}, e_phentsize={e_phentsize})",
            e_machine=e_machine,
        )
    if e_phoff + e_phnum * e_phentsize > len(data):
        return Elf64LoadReport(False, "Truncated ELF program header table", e_machine=e_machine)

    load_aligns: list[int] = []
    misaligned: list[str] = []
    for idx in range(e_phnum):
        off = e_phoff + idx * e_phentsize
        p_type, _p_flags, p_offset, p_vaddr, _p_paddr, _p_filesz, _p_memsz, p_align = (
            struct.unpack_from("<IIQQQQQQ", data, off)
        )
        if p_type == 1:  # PT_LOAD
            load_aligns.append(p_align)
            if (p_offset % PAGE_SIZE_16KB) != (p_vaddr % PAGE_SIZE_16KB):
                misaligned.append(f"PT_LOAD[{idx}](off=0x{p_offset:x}, vaddr=0x{p_vaddr:x})")

    if not load_aligns:
        return Elf64LoadReport(False, "Zero PT_LOAD segments found in ELF", e_machine=e_machine)

    bad_aligns = [a for a in load_aligns if a < PAGE_SIZE_16KB or (a & (a - 1)) != 0]
    if bad_aligns:
        return Elf64LoadReport(
            False,
            f"Non-16KB PT_LOAD alignment(s): {', '.join(hex(a) for a in bad_aligns)} (required power-of-two >= 0x4000)",
            e_machine=e_machine,
            load_aligns=load_aligns,
        )
    if misaligned:
        return Elf64LoadReport(
            False,
            f"16 KB p_offset/p_vaddr congruence violation: {', '.join(misaligned)}",
            e_machine=e_machine,
            load_aligns=load_aligns,
        )
    return Elf64LoadReport(True, None, e_machine=e_machine, load_aligns=load_aligns)


def check_readelf_16kb(readelf_bin: str, so_path: Path) -> tuple[bool, str]:
    rc, out, err = run_tool([readelf_bin, "-lW", str(so_path)])
    if rc != 0:
        return False, f"readelf failed (rc={rc}): {err.strip()}"
    aligns: list[int] = []
    for line in out.splitlines():
        cols = line.split()
        if cols and cols[0] == "LOAD":
            try:
                aligns.append(int(cols[-1], 0))
            except ValueError:
                return False, f"Unparseable LOAD align token {cols[-1]!r}"
    if not aligns:
        return False, "Zero PT_LOAD segments reported by readelf"
    bad = [a for a in aligns if a < PAGE_SIZE_16KB or (a & (a - 1)) != 0]
    if bad:
        return False, f"Non-16KB PT_LOAD align(s) from readelf: {[hex(a) for a in bad]}"
    return True, ", ".join(hex(a) for a in aligns)


def inspect_apk_zip_16kb_offsets(apk_path: Path) -> tuple[list[str], list[str]]:
    ok_entries: list[str] = []
    errors: list[str] = []
    with zipfile.ZipFile(apk_path, "r") as zf, apk_path.open("rb") as raw:
        for info in zf.infolist():
            if not (info.filename.startswith("lib/") and info.filename.endswith(".so")):
                continue
            if info.compress_type != zipfile.ZIP_STORED:
                errors.append(
                    f"{info.filename}: compressed (method={info.compress_type}); must be ZIP_STORED (useLegacyPackaging=false)"
                )
                continue
            raw.seek(info.header_offset)
            lfh = raw.read(30)
            if len(lfh) != 30 or lfh[:4] != b"PK\x03\x04":
                errors.append(f"{info.filename}: corrupt ZIP local file header at {info.header_offset}")
                continue
            fname_len, extra_len = struct.unpack_from("<HH", lfh, 26)
            data_offset = info.header_offset + 30 + fname_len + extra_len
            if data_offset % PAGE_SIZE_16KB != 0:
                errors.append(
                    f"{info.filename}: payload offset 0x{data_offset:x} is NOT 16 KB aligned (mod 16384 = {data_offset % PAGE_SIZE_16KB})"
                )
            else:
                ok_entries.append(f"{info.filename}@0x{data_offset:x}")
    return ok_entries, errors


def _read_uleb128(data: bytes, offset: int) -> tuple[int, int]:
    result = 0
    shift = 0
    pos = offset
    while pos < len(data):
        byte = data[pos]
        pos += 1
        result |= (byte & 0x7F) << shift
        if (byte & 0x80) == 0:
            break
        shift += 7
    return result, pos


def parse_dex_descriptors(data: bytes) -> tuple[set[str], set[str], list[str]]:
    if len(data) < 112 or data[:4] != b"dex\n" or data[7:8] != b"\x00":
        raise ValueError("Invalid DEX header magic or truncated DEX file")
    string_ids_size, string_ids_off, type_ids_size, type_ids_off = struct.unpack_from("<IIII", data, 56)
    class_defs_size, class_defs_off = struct.unpack_from("<II", data, 96)
    if string_ids_off + string_ids_size * 4 > len(data):
        raise ValueError("Truncated DEX string_ids table")
    if type_ids_off + type_ids_size * 4 > len(data):
        raise ValueError("Truncated DEX type_ids table")
    if class_defs_off + class_defs_size * 32 > len(data):
        raise ValueError("Truncated DEX class_defs table")

    all_strings: list[str] = []
    for idx in range(string_ids_size):
        (str_data_off,) = struct.unpack_from("<I", data, string_ids_off + idx * 4)
        if str_data_off >= len(data):
            all_strings.append("")
            continue
        _, pos = _read_uleb128(data, str_data_off)
        nul = data.find(b"\x00", pos)
        raw_bytes = data[pos:nul] if nul != -1 else data[pos:]
        all_strings.append(raw_bytes.decode("utf-8", errors="replace"))

    type_list: list[str] = []
    for i in range(type_ids_size):
        (desc_idx,) = struct.unpack_from("<I", data, type_ids_off + i * 4)
        type_list.append(all_strings[desc_idx] if desc_idx < len(all_strings) else "")

    class_defs: set[str] = set()
    for i in range(class_defs_size):
        (class_idx,) = struct.unpack_from("<I", data, class_defs_off + i * 32)
        if class_idx < len(type_list):
            class_defs.add(type_list[class_idx])

    return class_defs, set(type_list), all_strings


# ---------------------------------------------------------------------------
# Unified Manifest Model (Source XML, AAPT2 xmltree, AXML, AAB Protobuf XML)
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class XmlNodeModel:
    tag: str
    attrs: dict[str, Any] = dataclasses.field(default_factory=dict)
    children: list["XmlNodeModel"] = dataclasses.field(default_factory=list)


@dataclasses.dataclass
class ComponentRecord:
    kind: str
    name: str
    exported: bool | None = None
    authorities: str | None = None
    foreground_service_type: str | None = None
    actions: set[str] = dataclasses.field(default_factory=set)
    categories: set[str] = dataclasses.field(default_factory=set)
    schemes: set[str] = dataclasses.field(default_factory=set)
    hosts: set[str] = dataclasses.field(default_factory=set)
    mime_types: set[str] = dataclasses.field(default_factory=set)
    meta_data: dict[str, str] = dataclasses.field(default_factory=dict)


@dataclasses.dataclass
class ManifestInfo:
    source_kind: str
    package_name: str | None = None
    version_code: int | None = None
    version_name: str | None = None
    min_sdk: int | None = None
    target_sdk: int | None = None
    permissions: set[str] = dataclasses.field(default_factory=set)
    application_name: str | None = None
    debuggable: bool | None = None
    profileable: bool = False
    uses_cleartext_traffic: bool | None = None
    supports_rtl: bool | None = None
    locale_config: str | None = None
    app_meta_data: dict[str, str] = dataclasses.field(default_factory=dict)
    components: list[ComponentRecord] = dataclasses.field(default_factory=list)


def normalize_component_name(raw_name: str, namespace: str = EXPECTED_NAMESPACE) -> str:
    name = raw_name.strip()
    if not name:
        return name
    if name.startswith("."):
        return f"{namespace}{name}"
    if "." not in name:
        return f"{namespace}.{name}"
    return name


def _coerce_bool(val: Any) -> bool | None:
    if isinstance(val, bool):
        return val
    if isinstance(val, int):
        return val != 0
    if isinstance(val, str):
        low = val.strip().lower()
        if low in ("true", "1", "0xffffffff", "-1"):
            return True
        if low in ("false", "0", "0x0", "0x00000000"):
            return False
    return None


def _coerce_int(val: Any) -> int | None:
    if isinstance(val, bool):
        return int(val)
    if isinstance(val, int):
        return val
    if isinstance(val, str):
        try:
            return int(val.strip(), 0)
        except ValueError:
            return None
    return None


def _extract_manifest_info(root: XmlNodeModel, source_kind: str) -> ManifestInfo:
    info = ManifestInfo(source_kind=source_kind)
    manifest_node = root if root.tag == "manifest" else next((c for c in root.children if c.tag == "manifest"), None)
    if manifest_node is None:
        return info

    if "package" in manifest_node.attrs:
        info.package_name = str(manifest_node.attrs["package"])
    if "versionCode" in manifest_node.attrs:
        info.version_code = _coerce_int(manifest_node.attrs["versionCode"])
    if "versionName" in manifest_node.attrs:
        info.version_name = str(manifest_node.attrs["versionName"])

    for child in manifest_node.children:
        if child.tag == "uses-sdk":
            if "minSdkVersion" in child.attrs:
                info.min_sdk = _coerce_int(child.attrs["minSdkVersion"])
            if "targetSdkVersion" in child.attrs:
                info.target_sdk = _coerce_int(child.attrs["targetSdkVersion"])
        elif child.tag in ("uses-permission", "uses-permission-sdk-23"):
            perm = child.attrs.get("name")
            if perm:
                info.permissions.add(str(perm))
        elif child.tag == "application":
            if "name" in child.attrs:
                info.application_name = normalize_component_name(str(child.attrs["name"]))
            if "debuggable" in child.attrs:
                info.debuggable = _coerce_bool(child.attrs["debuggable"])
            if "usesCleartextTraffic" in child.attrs:
                info.uses_cleartext_traffic = _coerce_bool(child.attrs["usesCleartextTraffic"])
            if "supportsRtl" in child.attrs:
                info.supports_rtl = _coerce_bool(child.attrs["supportsRtl"])
            if "localeConfig" in child.attrs:
                info.locale_config = str(child.attrs["localeConfig"])

            for app_child in child.children:
                if app_child.tag == "profileable":
                    info.profileable = True
                elif app_child.tag == "meta-data":
                    m_name = app_child.attrs.get("name")
                    m_val = app_child.attrs.get("value", app_child.attrs.get("resource", ""))
                    if m_name:
                        info.app_meta_data[str(m_name)] = str(m_val)
                elif app_child.tag in ("receiver", "activity", "activity-alias", "service", "provider"):
                    comp_name = app_child.attrs.get("name")
                    if not comp_name:
                        continue
                    rec = ComponentRecord(
                        kind=app_child.tag,
                        name=normalize_component_name(str(comp_name)),
                        exported=_coerce_bool(app_child.attrs["exported"]) if "exported" in app_child.attrs else None,
                        authorities=str(app_child.attrs["authorities"]) if "authorities" in app_child.attrs else None,
                        foreground_service_type=str(app_child.attrs["foregroundServiceType"])
                        if "foregroundServiceType" in app_child.attrs
                        else None,
                    )
                    for sub in app_child.children:
                        if sub.tag == "meta-data":
                            mn = sub.attrs.get("name")
                            mv = sub.attrs.get("value", sub.attrs.get("resource", ""))
                            if mn:
                                rec.meta_data[str(mn)] = str(mv)
                        elif sub.tag == "intent-filter":
                            for flt in sub.children:
                                if flt.tag == "action" and "name" in flt.attrs:
                                    rec.actions.add(str(flt.attrs["name"]))
                                elif flt.tag == "category" and "name" in flt.attrs:
                                    rec.categories.add(str(flt.attrs["name"]))
                                elif flt.tag == "data":
                                    if "scheme" in flt.attrs:
                                        rec.schemes.add(str(flt.attrs["scheme"]))
                                    if "host" in flt.attrs:
                                        rec.hosts.add(str(flt.attrs["host"]))
                                    if "mimeType" in flt.attrs:
                                        rec.mime_types.add(str(flt.attrs["mimeType"]))
                    info.components.append(rec)

    return info


def parse_source_xml_manifest(xml_path: Path) -> ManifestInfo:
    et_root = ET.parse(xml_path).getroot()

    def convert(elem: ET.Element) -> XmlNodeModel:
        tag = elem.tag.split("}", 1)[-1]
        attrs = {k.split("}", 1)[-1]: v for k, v in elem.attrib.items()}
        return XmlNodeModel(tag=tag, attrs=attrs, children=[convert(c) for c in elem])

    return _extract_manifest_info(convert(et_root), "source_xml")


def parse_aapt2_xmltree(xmltree_text: str) -> ManifestInfo:
    stack: list[tuple[int, XmlNodeModel]] = []
    root_nodes: list[XmlNodeModel] = []
    elem_re = re.compile(r"^(\s*)E:\s+([^\s(]+)")
    attr_re = re.compile(r"^(\s*)A:\s+(?:[^:=\s]+:)*([^\s(=]+)(?:\([^)]*\))?=(.*)$")

    for line in xmltree_text.splitlines():
        m_e = elem_re.match(line)
        if m_e:
            indent = len(m_e.group(1))
            tag = m_e.group(2).split(":")[-1]
            node = XmlNodeModel(tag=tag)
            while stack and stack[-1][0] >= indent:
                stack.pop()
            if stack:
                stack[-1][1].children.append(node)
            else:
                root_nodes.append(node)
            stack.append((indent, node))
            continue

        m_a = attr_re.match(line)
        if m_a and stack:
            attr_name = m_a.group(2)
            raw_val = m_a.group(3).strip()
            clean_val = re.sub(r"\s+\(Raw:.*\)$", "", raw_val).strip()
            parsed_val: Any = clean_val
            m_quoted = re.match(r'^"((?:[^"\\]|\\.)*)"', raw_val)
            m_typed = re.match(r"^\(type 0x([0-9a-fA-F]+)\)0x([0-9a-fA-F]+)$", clean_val)
            if m_quoted:
                parsed_val = m_quoted.group(1)
            elif m_typed:
                t_code = int(m_typed.group(1), 16)
                v_num = int(m_typed.group(2), 16)
                if t_code == 0x12:
                    parsed_val = v_num != 0
                elif t_code in (0x10, 0x11):
                    parsed_val = v_num - 0x100000000 if (t_code == 0x10 and v_num >= 0x80000000) else v_num
                else:
                    parsed_val = clean_val
            elif clean_val.lower() in ("true", "false"):
                parsed_val = clean_val.lower() == "true"
            elif re.match(r"^-?\d+$", clean_val):
                parsed_val = int(clean_val, 10)
            elif re.match(r"^0x[0-9a-fA-F]+$", clean_val):
                parsed_val = int(clean_val, 16)
            stack[-1][1].attrs[attr_name] = parsed_val

    return _extract_manifest_info(XmlNodeModel(tag="__root__", children=root_nodes), "apk_aapt2")


def _parse_axml_string_pool(data: bytes, chunk_start: int, header_size: int) -> list[str]:
    string_count, _style_count, flags, strings_start, _styles_start = struct.unpack_from(
        "<IIIII", data, chunk_start + 8
    )
    is_utf8 = bool(flags & 0x100)
    offsets_base = chunk_start + header_size
    pool_base = chunk_start + strings_start
    strings: list[str] = []
    for i in range(string_count):
        (rel_off,) = struct.unpack_from("<I", data, offsets_base + i * 4)
        pos = pool_base + rel_off
        if is_utf8:
            b0 = data[pos]
            pos += 2 if (b0 & 0x80) else 1
            b1 = data[pos]
            if b1 & 0x80:
                byte_len = ((b1 & 0x7F) << 8) | data[pos + 1]
                pos += 2
            else:
                byte_len = b1
                pos += 1
            strings.append(data[pos : pos + byte_len].decode("utf-8", errors="replace"))
        else:
            (u0,) = struct.unpack_from("<H", data, pos)
            if u0 & 0x8000:
                (u1,) = struct.unpack_from("<H", data, pos + 2)
                char_len = ((u0 & 0x7FFF) << 16) | u1
                pos += 4
            else:
                char_len = u0
                pos += 2
            strings.append(data[pos : pos + char_len * 2].decode("utf-16le", errors="replace"))
    return strings


AXML_ANDROID_ATTR_ID_NAMES: dict[int, str] = {
    0x01010003: "name",
    0x0101000F: "debuggable",
    0x01010010: "exported",
    0x01010018: "authorities",
    0x01010024: "value",
    0x01010025: "resource",
    0x01010026: "mimeType",
    0x01010027: "scheme",
    0x01010028: "host",
    0x0101020C: "minSdkVersion",
    0x0101021B: "versionCode",
    0x0101021C: "versionName",
    0x01010270: "targetSdkVersion",
    0x010103AF: "supportsRtl",
    0x010104EC: "usesCleartextTraffic",
    0x01010599: "foregroundServiceType",
    0x0101065B: "localeConfig",
}


def parse_apk_axml_manifest(data: bytes) -> ManifestInfo:
    if len(data) < 8:
        raise ValueError("Truncated AXML manifest")
    root_type, root_hdr, root_size = struct.unpack_from("<HHI", data, 0)
    if root_type != 0x0003:
        raise ValueError(f"Expected RES_XML_TYPE (0x0003), got 0x{root_type:04x}")

    strings: list[str] = []
    res_map: list[int] = []
    stack: list[XmlNodeModel] = []
    top_nodes: list[XmlNodeModel] = []

    def get_str(idx: int) -> str:
        return strings[idx] if 0 <= idx < len(strings) else ""

    def get_attr_name(idx: int) -> str:
        s = get_str(idx)
        if s:
            return s
        if 0 <= idx < len(res_map):
            return AXML_ANDROID_ATTR_ID_NAMES.get(res_map[idx], "")
        return ""

    pos = root_hdr
    limit = min(root_size, len(data))
    while pos + 8 <= limit:
        c_type, c_hdr, c_size = struct.unpack_from("<HHI", data, pos)
        if c_size < 8 or pos + c_size > limit:
            break
        if c_type == 0x0001:
            strings = _parse_axml_string_pool(data, pos, c_hdr)
        elif c_type == 0x0180:
            count = (c_size - c_hdr) // 4
            res_map = list(struct.unpack_from(f"<{count}I", data, pos + c_hdr))
        elif c_type == 0x0102:
            ext_off = pos + c_hdr
            _ns_idx, name_idx, attr_start, attr_size, attr_count, _, _, _ = struct.unpack_from(
                "<iiHHHHHH", data, ext_off
            )
            node = XmlNodeModel(tag=get_str(name_idx))
            a_off = ext_off + attr_start
            for _ in range(attr_count):
                if a_off + 20 > pos + c_size:
                    break
                _a_ns, a_name, a_raw, _v_sz, _v_res0, v_type, v_data = struct.unpack_from(
                    "<iiiHBBI", data, a_off
                )
                a_off += attr_size
                attr_key = get_attr_name(a_name)
                if not attr_key:
                    continue
                if v_type == 0x03:
                    attr_val: Any = get_str(v_data) if v_data < len(strings) else get_str(a_raw)
                elif v_type == 0x10:
                    attr_val = v_data - 0x100000000 if v_data >= 0x80000000 else v_data
                elif v_type == 0x11:
                    attr_val = v_data
                elif v_type == 0x12:
                    attr_val = v_data != 0
                elif v_type == 0x01:
                    attr_val = f"@0x{v_data:08x}"
                elif a_raw >= 0:
                    attr_val = get_str(a_raw)
                else:
                    attr_val = v_data
                node.attrs[attr_key] = attr_val
            if stack:
                stack[-1].children.append(node)
            else:
                top_nodes.append(node)
            stack.append(node)
        elif c_type == 0x0103 and stack:
            stack.pop()
        pos += c_size

    return _extract_manifest_info(XmlNodeModel(tag="__root__", children=top_nodes), "apk_axml")


def _pb_read_varint(buf: bytes, pos: int) -> tuple[int, int]:
    result = 0
    shift = 0
    while pos < len(buf):
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if (b & 0x80) == 0:
            return result, pos
        shift += 7
    raise ValueError("Truncated protobuf varint")


def _pb_iter_fields(buf: bytes) -> list[tuple[int, int, Any]]:
    fields: list[tuple[int, int, Any]] = []
    pos = 0
    end = len(buf)
    while pos < end:
        tag, pos = _pb_read_varint(buf, pos)
        field_num = tag >> 3
        wire_type = tag & 0x07
        if wire_type == 0:
            val, pos = _pb_read_varint(buf, pos)
            fields.append((field_num, wire_type, val))
        elif wire_type == 1:
            if pos + 8 > end:
                raise ValueError("Truncated protobuf fixed64")
            fields.append((field_num, wire_type, buf[pos : pos + 8]))
            pos += 8
        elif wire_type == 2:
            length, pos = _pb_read_varint(buf, pos)
            if pos + length > end:
                raise ValueError("Truncated protobuf length-delimited field")
            fields.append((field_num, wire_type, buf[pos : pos + length]))
            pos += length
        elif wire_type == 5:
            if pos + 4 > end:
                raise ValueError("Truncated protobuf fixed32")
            fields.append((field_num, wire_type, buf[pos : pos + 4]))
            pos += 4
        else:
            raise ValueError(f"Unsupported protobuf wire type {wire_type}")
    return fields


def _pb_decode_primitive(buf: bytes) -> Any:
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 6 and wtype == 0:  # int32 int_decimal_value
            return val - (1 << 64) if val >= (1 << 63) else (val - (1 << 32) if val >= (1 << 31) else val)
        if fnum == 7 and wtype == 0:  # uint32 int_hexadecimal_value
            return val
        if fnum == 8 and wtype == 0:  # bool boolean_value
            return val != 0
    return None


def _pb_decode_item(buf: bytes) -> Any:
    """Decode aapt.pb.Item (AOSP frameworks/base/tools/aapt2/Resources.proto).

    oneof value {
      Reference ref = 1;
      String str = 2;
      RawString raw_str = 3;
      StyledString styled_str = 4;
      FileReference file = 5;
      Id id = 6;
      Primitive prim = 7;
    }
    """
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 1 and wtype == 2:
            ref_id: int | None = None
            ref_name: str | None = None
            for rf, rw, rv in _pb_iter_fields(val):
                if rf == 2 and rw == 0:
                    ref_id = rv
                elif rf == 3 and rw == 2:
                    ref_name = rv.decode("utf-8", errors="replace")
            if ref_name:
                return f"@{ref_name}"
            if ref_id is not None:
                return f"@0x{ref_id:08x}"
        elif fnum in (2, 3) and wtype == 2:
            for sf, sw, sv in _pb_iter_fields(val):
                if sf == 1 and sw == 2:
                    return sv.decode("utf-8", errors="replace")
        elif fnum == 7 and wtype == 2:  # Primitive prim = 7
            return _pb_decode_primitive(val)
    return None


def _pb_decode_xml_element(buf: bytes) -> XmlNodeModel:
    tag = ""
    attrs: dict[str, Any] = {}
    children: list[XmlNodeModel] = []
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 3 and wtype == 2:
            tag = val.decode("utf-8", errors="replace")
        elif fnum == 4 and wtype == 2:
            a_name = ""
            a_str: str | None = None
            a_compiled: Any = None
            for af, aw, av in _pb_iter_fields(val):
                if af == 2 and aw == 2:
                    a_name = av.decode("utf-8", errors="replace")
                elif af == 3 and aw == 2:
                    a_str = av.decode("utf-8", errors="replace")
                elif af == 6 and aw == 2:
                    a_compiled = _pb_decode_item(av)
            if a_name:
                if a_compiled is not None:
                    attrs[a_name] = a_compiled
                elif a_str is not None:
                    attrs[a_name] = a_str
        elif fnum == 5 and wtype == 2:
            child_node = _pb_decode_xml_node(val)
            if child_node is not None:
                children.append(child_node)
    return XmlNodeModel(tag=tag, attrs=attrs, children=children)


def _pb_decode_xml_node(buf: bytes) -> XmlNodeModel | None:
    for fnum, wtype, val in _pb_iter_fields(buf):
        if fnum == 1 and wtype == 2:
            return _pb_decode_xml_element(val)
    return None


def parse_aab_proto_manifest(data: bytes) -> ManifestInfo:
    root = _pb_decode_xml_node(data)
    if root is None:
        raise ValueError("AAB base/manifest/AndroidManifest.xml did not contain an XmlElement")
    return _extract_manifest_info(root, "aab_proto")


# ---------------------------------------------------------------------------
# Unified Manifest Verification
# ---------------------------------------------------------------------------

def verify_manifest_info(
    rec: AuditRecorder,
    info: ManifestInfo,
    label: str,
    *,
    is_compiled: bool,
    allow_recitation: bool,
) -> None:
    if is_compiled:
        if info.package_name == EXPECTED_APPLICATION_ID:
            rec.pass_(f"{label}: applicationId == {EXPECTED_APPLICATION_ID}")
        else:
            rec.fail(f"{label}: applicationId mismatch (expected {EXPECTED_APPLICATION_ID!r}, got {info.package_name!r})")

        if info.min_sdk == EXPECTED_MIN_SDK:
            rec.pass_(f"{label}: minSdk == {EXPECTED_MIN_SDK}")
        else:
            rec.fail(f"{label}: minSdk mismatch (expected {EXPECTED_MIN_SDK}, got {info.min_sdk!r})")

        if info.target_sdk == EXPECTED_TARGET_SDK:
            rec.pass_(f"{label}: targetSdk == {EXPECTED_TARGET_SDK}")
        else:
            rec.fail(f"{label}: targetSdk mismatch (expected {EXPECTED_TARGET_SDK}, got {info.target_sdk!r})")

        if info.version_code is not None and info.version_code >= MIN_VERSION_CODE:
            rec.pass_(f"{label}: versionCode == {info.version_code} (>= {MIN_VERSION_CODE})")
        else:
            rec.fail(f"{label}: versionCode must be >= {MIN_VERSION_CODE} (got {info.version_code!r})")

    if info.debuggable is True:
        rec.fail(f"{label}: android:debuggable='true' is FORBIDDEN in production Release")
    else:
        rec.pass_(f"{label}: android:debuggable is not true")

    if info.profileable:
        rec.fail(
            f"{label}: <profileable> is FORBIDDEN in production main/Release manifest "
            "(isolate strictly to src/benchmark/AndroidManifest.xml)"
        )
    else:
        rec.pass_(f"{label}: production manifest is non-profileable (origin/develop parity)")

    if info.uses_cleartext_traffic is True:
        rec.fail(f"{label}: android:usesCleartextTraffic='true' is FORBIDDEN in main/Release manifest")
    else:
        rec.pass_(f"{label}: android:usesCleartextTraffic is not true")

    if info.supports_rtl is True:
        rec.pass_(f"{label}: android:supportsRtl='true'")
    else:
        rec.fail(f"{label}: missing android:supportsRtl='true' (got {info.supports_rtl!r})")

    if info.locale_config:
        rec.pass_(f"{label}: android:localeConfig declared ({info.locale_config})")
    else:
        rec.fail(f"{label}: missing android:localeConfig on <application>")

    if info.application_name == BAYAAN_APPLICATION:
        rec.pass_(f"{label}: application android:name == {BAYAAN_APPLICATION}")
    else:
        rec.fail(f"{label}: application android:name mismatch (expected {BAYAAN_APPLICATION!r}, got {info.application_name!r})")

    missing_perms = [p for p in REQUIRED_PERMISSIONS if p not in info.permissions]
    if not missing_perms:
        rec.pass_(f"{label}: all {len(REQUIRED_PERMISSIONS)} required permissions declared")
    else:
        rec.fail(f"{label}: missing required permission(s)", missing_perms)

    forbidden_perms = list(FORBIDDEN_PERMISSIONS_ALWAYS)
    if not allow_recitation:
        forbidden_perms.append(FORBIDDEN_PERMISSION_RECITATION_OFF)
    present_forbidden_perms = [p for p in forbidden_perms if p in info.permissions]
    if not present_forbidden_perms:
        rec.pass_(
            f"{label}: ZERO forbidden permissions (SYSTEM_ALERT_WINDOW, exact alarms"
            + ("" if allow_recitation else ", RECORD_AUDIO")
            + ")"
        )
    else:
        rec.fail(f"{label}: forbidden permission(s) present", present_forbidden_perms)

    by_name: dict[str, ComponentRecord] = {c.name: c for c in info.components}

    bad_components = [
        f"{c.kind}:{c.name}" for c in info.components if FORBIDDEN_MANIFEST_COMPONENT_RE.search(c.name)
    ]
    if not bad_components:
        rec.pass_(f"{label}: ZERO forbidden manifest components (RN/Expo/ProcessPhoenix/Khatmah/Reminders/legacy widgets)")
    else:
        rec.fail(f"{label}: forbidden manifest component(s) declared", bad_components)

    missing_widgets: list[str] = []
    malformed_widgets: list[str] = []
    for fqcn in REQUIRED_GLANCE_WIDGET_RECEIVERS:
        comp = by_name.get(fqcn)
        if comp is None or comp.kind != "receiver":
            missing_widgets.append(fqcn)
            continue
        if "android.appwidget.action.APPWIDGET_UPDATE" not in comp.actions:
            malformed_widgets.append(f"{fqcn} missing APPWIDGET_UPDATE action")
        if "android.appwidget.provider" not in comp.meta_data:
            malformed_widgets.append(f"{fqcn} missing android.appwidget.provider meta-data")
    if not missing_widgets and not malformed_widgets:
        rec.pass_(f"{label}: all 12 Glance widget receivers registered with APPWIDGET_UPDATE + provider meta-data")
    else:
        rec.fail(
            f"{label}: Glance widget receiver registration incomplete ({12 - len(missing_widgets)}/12 present)",
            [f"missing: {w}" for w in missing_widgets] + malformed_widgets,
        )

    missing_configs: list[str] = []
    malformed_configs: list[str] = []
    for fqcn in REQUIRED_WIDGET_CONFIG_ACTIVITIES:
        comp = by_name.get(fqcn)
        if comp is None or comp.kind != "activity":
            missing_configs.append(fqcn)
            continue
        if "android.appwidget.action.APPWIDGET_CONFIGURE" not in comp.actions:
            malformed_configs.append(f"{fqcn} missing APPWIDGET_CONFIGURE action")
    if not missing_configs and not malformed_configs:
        rec.pass_(f"{label}: all 5 APPWIDGET_CONFIGURE activities registered")
    else:
        rec.fail(
            f"{label}: widget configuration activity registration incomplete",
            [f"missing: {c}" for c in missing_configs] + malformed_configs,
        )

    missing_infra: list[str] = []
    if WIDGET_COMMAND_ACTIVITY not in by_name or by_name[WIDGET_COMMAND_ACTIVITY].kind != "activity":
        missing_infra.append(f"activity:{WIDGET_COMMAND_ACTIVITY}")
    for rx in REQUIRED_WIDGET_INFRA_RECEIVERS:
        if rx not in by_name or by_name[rx].kind != "receiver":
            missing_infra.append(f"receiver:{rx}")
    if not missing_infra:
        rec.pass_(f"{label}: WidgetCommandActivity, MidnightReceiver, and ContextClockReceiver registered")
    else:
        rec.fail(f"{label}: missing widget infrastructure component(s)", missing_infra)

    car_prov = by_name.get(CAR_ARTWORK_PROVIDER)
    valid_car_auths = (
        {f"{EXPECTED_APPLICATION_ID}.bayaancar.artwork"}
        if is_compiled
        else {"${applicationId}.bayaancar.artwork", f"{EXPECTED_APPLICATION_ID}.bayaancar.artwork"}
    )
    if (
        car_prov is not None
        and car_prov.kind == "provider"
        and car_prov.authorities in valid_car_auths
        and car_prov.exported is True
    ):
        rec.pass_(f"{label}: CarArtworkProvider registered (authorities={car_prov.authorities}, exported=true)")
    else:
        rec.fail(f"{label}: CarArtworkProvider missing or misconfigured (got {car_prov!r})")

    media_svc = by_name.get(BAYAAN_MEDIA_SERVICE)
    media_fgs_ok = (
        media_svc is not None
        and media_svc.foreground_service_type is not None
        and (
            "mediaPlayback" in str(media_svc.foreground_service_type)
            or ((_coerce_int(media_svc.foreground_service_type) or 0) & 0x2) != 0
        )
    )
    has_car_meta = (
        "com.google.android.gms.car.application" in info.app_meta_data
        or (media_svc is not None and "com.google.android.gms.car.application" in media_svc.meta_data)
    )
    if (
        media_svc is not None
        and media_svc.kind == "service"
        and media_svc.exported is True
        and media_fgs_ok
        and "androidx.media3.session.MediaLibraryService" in media_svc.actions
        and "android.media.browse.MediaBrowserService" in media_svc.actions
        and has_car_meta
    ):
        rec.pass_(f"{label}: BayaanMediaService (exported=true, mediaPlayback) + Android Auto descriptor meta-data registered")
    else:
        rec.fail(f"{label}: BayaanMediaService or Android Auto descriptor incomplete (svc={media_svc!r}, has_car_meta={has_car_meta})")

    fp = by_name.get(FILE_PROVIDER)
    valid_fp_auths = (
        {f"{EXPECTED_APPLICATION_ID}.shareprovider"}
        if is_compiled
        else {"${applicationId}.shareprovider", f"{EXPECTED_APPLICATION_ID}.shareprovider"}
    )
    if fp is not None and fp.kind == "provider" and fp.authorities in valid_fp_auths and fp.exported is not True:
        rec.pass_(f"{label}: Share Card FileProvider registered (authorities={fp.authorities}, exported=false)")
    else:
        rec.fail(f"{label}: Share Card FileProvider missing, exported, or wrong authority (got {fp!r})")

    work_svc = by_name.get(WORK_FGS_SERVICE)
    work_fgs_ok = (
        work_svc is not None
        and work_svc.kind == "service"
        and work_svc.foreground_service_type is not None
        and (
            "dataSync" in str(work_svc.foreground_service_type)
            or ((_coerce_int(work_svc.foreground_service_type) or 0) & 0x1) != 0
        )
    )
    if work_fgs_ok:
        rec.pass_(f"{label}: WorkManager SystemForegroundService (dataSync) registered")
    else:
        rec.fail(f"{label}: WorkManager SystemForegroundService (dataSync) missing or wrong type (got {work_svc!r})")

    loc_svc = by_name.get(APP_LOCALES_SERVICE)
    loc_auto_val = loc_svc.meta_data.get("autoStoreLocales") if loc_svc is not None else None
    if loc_svc is not None and loc_svc.kind == "service" and _coerce_bool(loc_auto_val) is True:
        rec.pass_(f"{label}: AppLocalesMetadataHolderService (autoStoreLocales=true) registered")
    else:
        rec.fail(f"{label}: AppLocalesMetadataHolderService (autoStoreLocales=true) missing (got {loc_svc!r})")

    main_act = by_name.get(MAIN_ACTIVITY)
    if main_act is None:
        rec.fail(f"{label}: MainActivity ({MAIN_ACTIVITY}) missing from manifest")
    else:
        bad_schemes = [s for s in main_act.schemes if "exp" in s.lower()]
        bad_hosts = [h for h in main_act.hosts if h.lower() in ("hifz", "khatmah", "onboarding")]
        if "bayaan" in main_act.schemes and not bad_schemes and not bad_hosts:
            rec.pass_(f"{label}: MainActivity registers bayaan:// scheme with ZERO exp+/hifz/khatmah schemes")
        else:
            rec.fail(
                f"{label}: MainActivity URL scheme/host violation (schemes={sorted(main_act.schemes)}, bad_schemes={bad_schemes}, bad_hosts={bad_hosts})"
            )

        has_send = "android.intent.action.SEND" in main_act.actions
        has_send_multi = "android.intent.action.SEND_MULTIPLE" in main_act.actions
        has_audio_mime = "audio/*" in main_act.mime_types
        if has_send and has_send_multi and has_audio_mime:
            rec.pass_(f"{label}: MainActivity registers Share-In ACTION_SEND + ACTION_SEND_MULTIPLE (audio/*)")
        else:
            rec.fail(
                f"{label}: MainActivity Share-In audio/* intent-filters incomplete (SEND={has_send}, SEND_MULTIPLE={has_send_multi}, audio/*={has_audio_mime})"
            )


# ---------------------------------------------------------------------------
# Sections 1–4: Source Tree, Gradle, Manifests & Kotlin/Java Audit
# ---------------------------------------------------------------------------

def audit_repo_source_tree(
    rec: AuditRecorder,
    repo_root: Path,
    *,
    allow_recitation: bool,
    gradle_deps_file: Path | None,
) -> None:
    rec.section("[1/6] Auditing repo root, source tree forbidden files & legal licenses...")

    root_bad = [
        e.name
        for e in sorted(repo_root.iterdir())
        if e.name in ROOT_FORBIDDEN_NAMES or any(e.match(g) for g in ROOT_FORBIDDEN_GLOBS)
    ]
    if not root_bad:
        rec.pass_("Zero Podfile/CocoaPods/node_modules/package.json/Metro/Babel/Expo/JS/TS files at repo root")
    else:
        rec.fail("Forbidden RN/Expo/Node/JS files at repo root", root_bad)

    pruned_dirs = {".gradle", "build", "target", ".build", "bayaan_data", ".git"}
    tree_bad: list[str] = []
    deleted_kotlin_bad: list[str] = []
    source_so_bad: list[str] = []
    source_so_align_bad: list[str] = []
    forbidden_so_re = build_forbidden_so_regex(allow_recitation)

    for top in ("android", "crates", "scripts"):
        base = repo_root / top
        if not base.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in pruned_dirs)
            for d in list(dirnames):
                if d in ("node_modules", "Pods") or d.lower().startswith("expo-"):
                    tree_bad.append(str((Path(dirpath) / d).relative_to(repo_root)))
            for fname in sorted(filenames):
                fpath = Path(dirpath) / fname
                rel = str(fpath.relative_to(repo_root))
                if fname in ROOT_FORBIDDEN_NAMES or any(fpath.match(g) for g in ROOT_FORBIDDEN_GLOBS):
                    tree_bad.append(rel)
                if top == "android" and fname in DELETED_NON_PARITY_FILENAMES:
                    deleted_kotlin_bad.append(rel)
                if top == "android" and fname.lower().endswith(".so"):
                    if forbidden_so_re.search(fname):
                        source_so_bad.append(rel)
                    else:
                        abi = fpath.parent.name if fpath.parent.name in ALLOWED_ABIS else None
                        rep = inspect_elf64_load_segments(fpath.read_bytes(), expected_abi=abi)
                        if not rep.valid:
                            source_so_align_bad.append(f"{rel}: {rep.error}")

    if not tree_bad:
        rec.pass_("Zero RN/Expo/Node/JS/TS/bundle files in android/, crates/, scripts/")
    else:
        rec.fail("Forbidden RN/Expo/Node/JS/TS files in source tree", tree_bad)

    if not source_so_bad and not source_so_align_bad:
        rec.pass_("Zero forbidden or non-16KB .so libraries committed/staged in android/")
    else:
        rec.fail("Forbidden or non-16KB native .so library(ies) found under android/", source_so_bad + source_so_align_bad)

    still_present = [rel for rel in DELETED_NON_PARITY_PATHS if (repo_root / rel).exists()] + deleted_kotlin_bad
    if not still_present:
        rec.pass_("Zero deleted non-parity files/dirs (widget_ayat.json, legacy widget XMLs, notifications/, ui/khatmah/, ui/onboarding/, legacy stores)")
    else:
        rec.fail("Non-parity / deleted legacy file(s) still present in android/", still_present)

    res_font_dir = repo_root / "android/app/src/main/res/font"
    dup_fonts = (
        sorted(str(p.relative_to(repo_root)) for p in res_font_dir.iterdir() if p.suffix.lower() in (".ttf", ".otf"))
        if res_font_dir.is_dir()
        else []
    )
    if not dup_fonts:
        rec.pass_("Zero duplicate font files in android/app/src/main/res/font/ (single-source assets/fonts/)")
    else:
        rec.fail("Duplicate font file(s) committed under res/font/", dup_fonts)

    missing_lic: list[str] = []
    bad_lic: list[str] = []
    for lic_name, (exp_size, exp_sha) in REQUIRED_LEGAL_LICENSES.items():
        p = repo_root / "licenses" / lic_name
        if not p.is_file():
            missing_lic.append(f"licenses/{lic_name}")
            continue
        raw = p.read_bytes()
        sha = hashlib.sha256(raw).hexdigest()
        if len(raw) != exp_size or sha != exp_sha:
            bad_lic.append(f"licenses/{lic_name}: expected ({exp_size}B, {exp_sha[:12]}), got ({len(raw)}B, {sha[:12]})")
    if not missing_lic and not bad_lic:
        rec.pass_(f"All {len(REQUIRED_LEGAL_LICENSES)} canonical legal license texts present in repo licenses/ with exact SHA-256 parity")
    else:
        rec.fail("Repository legal license verification failed", missing_lic + bad_lic)

    # Section 2: Gradle, Version Catalog, ProGuard, XML configs & Cargo
    rec.section("[2/6] Auditing Gradle files, libs.versions.toml, ProGuard, XML configs & Cargo manifests...")

    manifest_files: list[Path] = []
    for rel in (
        "android/settings.gradle.kts",
        "android/build.gradle.kts",
        "android/app/build.gradle.kts",
        "android/benchmark/build.gradle.kts",
        "android/gradle/libs.versions.toml",
        "android/gradle.properties",
        "android/app/proguard-rules.pro",
        "Cargo.toml",
    ):
        cand = repo_root / rel
        if cand.is_file():
            manifest_files.append(cand)
    crates_dir = repo_root / "crates"
    if crates_dir.is_dir():
        manifest_files.extend(sorted(crates_dir.glob("*/Cargo.toml")))

    dep_hits: list[str] = []
    for mf in manifest_files:
        rel = str(mf.relative_to(repo_root))
        for lineno, line in enumerate(mf.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith(("//", "#", "/*", "*")):
                continue
            if FORBIDDEN_MANIFEST_DEPS_RE.search(line):
                dep_hits.append(f"{rel}:{lineno}: {stripped[:120]}")
    if not dep_hits:
        rec.pass_(f"Zero RN/Expo/Hermes/JSI/FBJNI/Skia/Reanimated/Worklets/ProcessPhoenix deps across {len(manifest_files)} build manifests")
    else:
        rec.fail("Forbidden RN/Expo/Hermes/Skia/ProcessPhoenix dependency found in build manifests", dep_hits)

    app_gradle = repo_root / "android/app/build.gradle.kts"
    if not app_gradle.is_file():
        rec.fail("Missing android/app/build.gradle.kts")
    else:
        gtext = app_gradle.read_text(encoding="utf-8")
        gradle_errors: list[str] = []
        if not re.search(r'applicationId\s*=\s*"com\.bayaan\.app"', gtext):
            gradle_errors.append('applicationId = "com.bayaan.app" missing')
        if not re.search(r"\bminSdk\s*=\s*24\b", gtext):
            gradle_errors.append("minSdk = 24 missing")
        if not re.search(r"\bcompileSdk\s*=\s*36\b", gtext):
            gradle_errors.append("compileSdk = 36 missing")
        if not re.search(r"\btargetSdk\s*=\s*36\b", gtext):
            gradle_errors.append("targetSdk = 36 missing")
        if not re.search(r"2906", gtext):
            gradle_errors.append("versionCode >= 2906 baseline/guard missing")
        if not re.search(r"useLegacyPackaging\s*=\s*false", gtext):
            gradle_errors.append("packaging.jniLibs.useLegacyPackaging = false missing (required for 16 KB)")
        if not re.search(r"isMinifyEnabled\s*=\s*true", gtext) or not re.search(r"isShrinkResources\s*=\s*true", gtext):
            gradle_errors.append("Release R8 isMinifyEnabled = true / isShrinkResources = true missing")
        gtext_nocomments = "\n".join(ln.split("//", 1)[0] for ln in gtext.splitlines())
        abi_tokens: set[str] = set()
        for m_abi in re.finditer(
            r"abiFilters\s*(?:\+=|\.add(?:All)?)\s*(?:(?:listOf|setOf)\s*)?\(?([^)\n]+(?:\n[^)\n]+){0,5})\)?",
            gtext_nocomments,
        ):
            abi_tokens.update(re.findall(r'"([^"]+)"', m_abi.group(1)))
        if abi_tokens != ALLOWED_ABIS:
            gradle_errors.append(f"64-bit abiFilters must be strictly {sorted(ALLOWED_ABIS)} (got {sorted(abi_tokens)})")
        loc_tokens: set[str] = set()
        for m_loc in re.finditer(
            r"localeFilters\s*(?:\+=|\.add(?:All)?)\s*(?:(?:listOf|setOf)\s*)?\(?([^)\n]+(?:\n[^)\n]+){0,5})\)?",
            gtext_nocomments,
        ):
            loc_tokens.update(re.findall(r'"([^"]+)"', m_loc.group(1)))
        if loc_tokens != REQUIRED_LOCALES:
            gradle_errors.append(f"localeFilters must be strictly {sorted(REQUIRED_LOCALES)} (got {sorted(loc_tokens)})")
        if not re.search(r"constraints\s*\{[\s\S]*?okhttp", gtext):
            gradle_errors.append("OkHttp >= 4.12.1 Gradle dependency constraint block missing")
        if not re.search(r"enableAndroidRecitation[\s\S]*?false", gtext):
            gradle_errors.append("Default enableAndroidRecitation = false gate missing")
        if not gradle_errors:
            rec.pass_("android/app/build.gradle.kts production invariants verified (com.bayaan.app, SDK 24/36, versionCode>=2906, 16KB, R8, en/ar, OkHttp constraint, recitation=false)")
        else:
            rec.fail("android/app/build.gradle.kts invariant violation(s)", gradle_errors)

    catalog = repo_root / "android/gradle/libs.versions.toml"
    if not catalog.is_file():
        rec.fail("Missing android/gradle/libs.versions.toml")
    else:
        ctext = catalog.read_text(encoding="utf-8")
        m_ok = re.search(r'^\s*okhttp\s*=\s*"([^"]+)"', ctext, re.MULTILINE)
        ok_ver = parse_semver(m_ok.group(1)) if m_ok else None
        if ok_ver is not None and ok_ver >= MIN_OKHTTP_VERSION:
            rec.pass_(f"libs.versions.toml OkHttp version {m_ok.group(1)} >= 4.12.1 security floor")
        else:
            rec.fail(f"libs.versions.toml OkHttp version must be >= 4.12.1 (got {m_ok.group(1) if m_ok else None!r})")
        if re.search(r"androidx\.glance", ctext):
            rec.pass_("libs.versions.toml declares androidx.glance for all 12 Glance AppWidgets")
        else:
            rec.fail("libs.versions.toml missing androidx.glance dependency")

    if gradle_deps_file is not None:
        if not gradle_deps_file.is_file():
            rec.fail(f"--gradle-deps file does not exist: {gradle_deps_file}")
        else:
            resolved = parse_resolved_okhttp_versions(gradle_deps_file.read_text(encoding="utf-8", errors="replace"))
            if not resolved:
                rec.fail("com.squareup.okhttp3:okhttp not found in releaseRuntimeClasspath dependency graph")
            else:
                bad_ok = [v for v in resolved if (parse_semver(v) or (0, 0, 0)) < MIN_OKHTTP_VERSION]
                if bad_ok:
                    rec.fail(f"Vulnerable OkHttp (< 4.12.1) resolved in releaseRuntimeClasspath: {bad_ok} (all={resolved})")
                else:
                    rec.pass_(f"Resolved releaseRuntimeClasspath OkHttp floor >= 4.12.1: {resolved}")

    locales_xml = repo_root / "android/app/src/main/res/xml/locales_config.xml"
    if not locales_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/locales_config.xml")
    else:
        found_locales = {
            e.attrib.get("{http://schemas.android.com/apk/res/android}name", "")
            for e in ET.parse(locales_xml).getroot().findall("locale")
        }
        if found_locales == REQUIRED_LOCALES:
            rec.pass_("res/xml/locales_config.xml declares strictly {'ar', 'en'}")
        else:
            rec.fail(f"res/xml/locales_config.xml must declare strictly {sorted(REQUIRED_LOCALES)}, got {sorted(found_locales)}")

    auto_xml = repo_root / "android/app/src/main/res/xml/automotive_app_desc.xml"
    if not auto_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/automotive_app_desc.xml")
    else:
        uses_names = {e.attrib.get("name", "") for e in ET.parse(auto_xml).getroot().findall("uses")}
        if "media" in uses_names:
            rec.pass_("res/xml/automotive_app_desc.xml declares <uses name='media' />")
        else:
            rec.fail(f"res/xml/automotive_app_desc.xml missing <uses name='media' /> (got {sorted(uses_names)})")

    fp_xml = repo_root / "android/app/src/main/res/xml/file_paths.xml"
    if not fp_xml.is_file():
        rec.fail("Missing android/app/src/main/res/xml/file_paths.xml")
    else:
        cache_paths = {e.attrib.get("path", "") for e in ET.parse(fp_xml).getroot().findall("cache-path")}
        if cache_paths & {"share_cards/", "share_cards", "."}:
            rec.pass_(f"res/xml/file_paths.xml exposes share card cache path(s): {sorted(cache_paths)}")
        else:
            rec.fail(f"res/xml/file_paths.xml missing share_cards cache-path (got {sorted(cache_paths)})")

    xml_dir = repo_root / "android/app/src/main/res/xml"
    widget_xml_errors: list[str] = []
    for wxml in REQUIRED_WIDGET_INFO_XMLS:
        wp = xml_dir / wxml
        if not wp.is_file():
            widget_xml_errors.append(f"missing res/xml/{wxml}")
            continue
        try:
            upd = ET.parse(wp).getroot().attrib.get("{http://schemas.android.com/apk/res/android}updatePeriodMillis")
            if upd != "0":
                widget_xml_errors.append(f"res/xml/{wxml}: expected updatePeriodMillis='0', got {upd!r}")
        except Exception as exc:
            widget_xml_errors.append(f"res/xml/{wxml}: parse error: {exc}")
    if not widget_xml_errors:
        rec.pass_(f"All {len(REQUIRED_WIDGET_INFO_XMLS)} Glance res/xml/widget_*_info.xml metadata files present (updatePeriodMillis='0')")
    else:
        rec.fail("Glance widget provider XML metadata error(s)", widget_xml_errors)

    pg = repo_root / "android/app/proguard-rules.pro"
    if not pg.is_file():
        rec.fail("Missing android/app/proguard-rules.pro")
    else:
        pg_text = pg.read_text(encoding="utf-8")
        pg_missing = [
            req
            for req in (
                "com.sun.jna.**",
                "com.bayaan.core.**",
                "com.bayaan.nativeapp.media.**",
                "AppLocalesMetadataHolderService",
                "FileProvider",
                "AppWidgetProvider",
            )
            if req not in pg_text
        ]
        pg_stale = [
            s for s in ("ReminderReceiver", "KhatmahContinueReadingWidgetProvider", "WidgetUpdateReceiver") if s in pg_text
        ]
        if not pg_missing and not pg_stale:
            rec.pass_("android/app/proguard-rules.pro keeps JNA/UniFFI/Media3/AppLocales/FileProvider/Widgets with zero stale rules")
        else:
            rec.fail(
                "android/app/proguard-rules.pro hygiene issue(s)",
                [f"missing keep: {m}" for m in pg_missing] + [f"stale rule: {s}" for s in pg_stale],
            )

    # Section 3: Source AndroidManifest.xml
    rec.section("[3/6] Auditing source AndroidManifest.xml...")

    main_manifest = repo_root / "android/app/src/main/AndroidManifest.xml"
    if not main_manifest.is_file():
        rec.fail("Missing android/app/src/main/AndroidManifest.xml")
    else:
        try:
            verify_manifest_info(
                rec,
                parse_source_xml_manifest(main_manifest),
                "src/main/AndroidManifest.xml",
                is_compiled=False,
                allow_recitation=allow_recitation,
            )
        except Exception as exc:
            rec.fail(f"Failed to parse src/main/AndroidManifest.xml: {exc}")

    debug_manifest = repo_root / "android/app/src/debug/AndroidManifest.xml"
    if debug_manifest.is_file():
        dm_info = parse_source_xml_manifest(debug_manifest)
        bad_dbg = [p for p in FORBIDDEN_PERMISSIONS_ALWAYS if p in dm_info.permissions]
        if not bad_dbg:
            rec.pass_("src/debug/AndroidManifest.xml contains zero forbidden permissions")
        else:
            rec.fail("src/debug/AndroidManifest.xml contains forbidden permission(s)", bad_dbg)

    # Section 4: Kotlin/Java Imports & Runtime Identifiers
    rec.section("[4/6] Auditing Kotlin/Java imports & runtime identifiers...")

    kt_roots = [
        repo_root / "android/app/src/main/java",
        repo_root / "android/app/src/recitationOff/java",
    ]
    import_hits: list[str] = []
    ort_leak_hits: list[str] = []
    runtime_hits: list[str] = []
    khatmah_hits: list[str] = []

    for root_dir in kt_roots:
        if not root_dir.is_dir():
            continue
        for fpath in sorted(root_dir.rglob("*")):
            if not fpath.is_file() or fpath.suffix not in (".kt", ".java"):
                continue
            rel = str(fpath.relative_to(repo_root))
            if rel.endswith(("com/bayaan/core/ffi/bayaan_ffi.kt", "com/bayaan/core/models/bayaan_models.kt")):
                continue
            in_block_comment = False
            for lineno, raw_line in enumerate(fpath.read_text(encoding="utf-8", errors="replace").splitlines(), 1):
                line = raw_line.strip()
                if in_block_comment:
                    if "*/" in line:
                        in_block_comment = False
                    continue
                if line.startswith("/*"):
                    if "*/" not in line:
                        in_block_comment = True
                    continue
                if line.startswith("//") or line.startswith("*"):
                    continue
                code_part = strip_trailing_line_comment(line)

                if FORBIDDEN_KOTLIN_IMPORT_RE.search(code_part):
                    import_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if not allow_recitation and re.search(r"^\s*import\s+ai\.onnxruntime\b", code_part):
                    ort_leak_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_SOURCE_FQCN_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_LEGACY_PREFS_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_SOURCE_RUNTIME_RE.search(code_part):
                    runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if FORBIDDEN_KHATMAH_DECL_OR_ROUTE_RE.search(code_part):
                    khatmah_hits.append(f"{rel}:{lineno}: {code_part[:120]}")
                if "com.facebook.react" in code_part:
                    is_allowed_i18n_util = (
                        rel.endswith("migration/AndroidLegacyMigrationDiscovery.kt")
                        and "com.facebook.react.modules.i18nmanager.I18nUtil" in code_part
                    )
                    if not is_allowed_i18n_util:
                        runtime_hits.append(f"{rel}:{lineno}: {code_part[:120]}")

    if not import_hits:
        rec.pass_("Zero forbidden RN/Expo/Hermes/Skia/Reanimated/ProcessPhoenix/Chromium imports in Kotlin/Java sources")
    else:
        rec.fail("Forbidden framework/library import(s) found in Kotlin/Java sources", import_hits)

    if not ort_leak_hits:
        rec.pass_("Zero ai.onnxruntime imports in default main/recitationOff sourceSets")
    else:
        rec.fail("ai.onnxruntime import leaked into default sourceSet", ort_leak_hits)

    if not runtime_hits and not khatmah_hits:
        rec.pass_("Zero forbidden legacy/bleed runtime identifiers (PreviewBayaanRepository, QuranCatalog, BayaanAudioArbiter, ReminderReceiver, Khatmah UI, EXPO_PUBLIC_*, ProcessPhoenix, deleted stores)")
    else:
        rec.fail("Forbidden legacy/bleed runtime identifier(s) found in Kotlin/Java sources", runtime_hits + khatmah_hits)

    rec.info("Documented read-only legacy RN v2 upgrade compatibility identifiers (zero JS runtime):")
    rec.info("  - crates/bayaan-db/src/{async_storage,mmkv_v4,user_migrate}.rs (reads legacy RKStorage / MMKV Meta v4)")
    rec.info("  - android/.../migration/AndroidLegacyMigrationDiscovery.kt (read-only I18N_UTIL_PREFS_NAME & RKStorage discovery)")
    rec.info("  - android/.../ui/settings/LegacyMigration.kt (FfiRnV2FullMigrationReport.khatmahPlansImported counter)")


# ---------------------------------------------------------------------------
# Sections 5–6: Compiled Release APK & Play Store Release AAB Audits
# ---------------------------------------------------------------------------

def _audit_bundled_licenses_in_zip(rec: AuditRecorder, zf: zipfile.ZipFile, label: str, prefix: str) -> None:
    names = set(zf.namelist())
    missing: list[str] = []
    bad_hash: list[str] = []
    for lic_name, (exp_size, exp_sha) in REQUIRED_LEGAL_LICENSES.items():
        candidates = (
            f"{prefix}assets/licenses/{lic_name}",
            f"{prefix}assets/bayaan_data/licenses/{lic_name}",
        )
        hit = next((c for c in candidates if c in names), None)
        if hit is None:
            missing.append(f"{prefix}assets/licenses/{lic_name}")
            continue
        raw = zf.read(hit)
        sha = hashlib.sha256(raw).hexdigest()
        if len(raw) != exp_size or sha != exp_sha:
            bad_hash.append(f"{hit}: expected ({exp_size}B, {exp_sha[:12]}), got ({len(raw)}B, {sha[:12]})")
    if not missing and not bad_hash:
        rec.pass_(f"{label}: all {len(REQUIRED_LEGAL_LICENSES)} bundled legal licenses present with exact SHA-256 parity")
    else:
        rec.fail(
            f"{label}: bundled legal license verification failed (stage licenses/*.txt into android/app/src/main/assets/licenses/)",
            [f"missing: {m}" for m in missing] + bad_hash,
        )


def _audit_native_libs_in_zip(
    rec: AuditRecorder,
    zf: zipfile.ZipFile,
    label: str,
    lib_prefix: str,
    *,
    allow_recitation: bool,
    readelf_bin: str | None,
    require_sdk_tools: bool,
) -> dict[str, dict[str, int]]:
    forbidden_so_re = build_forbidden_so_regex(allow_recitation)
    so_entries = sorted(
        (info for info in zf.infolist() if info.filename.startswith(lib_prefix) and info.filename.endswith(".so")),
        key=lambda info: info.filename,
    )
    any_so_entries = sorted(info.filename for info in zf.infolist() if info.filename.lower().endswith(".so"))

    bad_sos = [name for name in any_so_entries if forbidden_so_re.search(os.path.basename(name))]
    if not bad_sos:
        rec.pass_(
            f"{label}: ZERO forbidden native .so libraries (RN/Hermes/JSI/FBJNI/Skia/Reanimated/Worklets/Yoga/MMKV"
            + ("" if allow_recitation else "/ONNX")
            + ")"
        )
    else:
        rec.fail(f"{label}: forbidden native .so library(ies) detected", bad_sos)

    present_names = {info.filename for info in so_entries}
    missing_core = [
        f"{lib_prefix}{abi}/libbayaan_ffi.so"
        for abi in REQUIRED_ABIS
        if f"{lib_prefix}{abi}/libbayaan_ffi.so" not in present_names
    ]
    if not missing_core:
        rec.pass_(f"{label}: required Rust native libraries present ({', '.join(REQUIRED_ABIS)}/libbayaan_ffi.so)")
    else:
        rec.fail(f"{label}: missing required Rust native library(ies)", missing_core)

    found_abis: set[str] = set()
    sizes_by_abi: dict[str, dict[str, int]] = {}
    for info in so_entries:
        rel = info.filename[len(lib_prefix) :]
        parts = rel.split("/")
        if len(parts) >= 2:
            abi = parts[0]
            found_abis.add(abi)
            sizes_by_abi.setdefault(abi, {})[parts[-1]] = info.file_size

    if found_abis == ALLOWED_ABIS:
        rec.pass_(f"{label}: strict 64-bit ABI set verified ({sorted(found_abis)})")
    else:
        rec.fail(f"{label}: unexpected/incomplete ABI set under {lib_prefix} (expected {sorted(ALLOWED_ABIS)}, got {sorted(found_abis)})")

    if len(so_entries) < 2:
        rec.fail(f"{label}: expected >= 2 native .so entries under {lib_prefix}, found {len(so_entries)}")
        return sizes_by_abi

    elf_failures: list[str] = []
    readelf_failures: list[str] = []
    if require_sdk_tools and readelf_bin is None:
        rec.fail(f"{label}: readelf/llvm-readelf not found on PATH (--require-sdk-tools)")

    with tempfile.TemporaryDirectory(prefix="bayaan_elf_") as tmp_dir:
        tmp_root = Path(tmp_dir)
        for info in so_entries:
            rel = info.filename[len(lib_prefix) :]
            abi = rel.split("/")[0] if "/" in rel else None
            raw_so = zf.read(info.filename)
            py_rep = inspect_elf64_load_segments(raw_so, expected_abi=abi)
            if not py_rep.valid:
                elf_failures.append(f"{info.filename}: {py_rep.error}")
            if readelf_bin is not None:
                out_so = tmp_root / rel.replace("/", "_")
                out_so.write_bytes(raw_so)
                ok_re, msg_re = check_readelf_16kb(readelf_bin, out_so)
                if not ok_re:
                    readelf_failures.append(f"{info.filename}: {msg_re}")

    if not elf_failures:
        rec.pass_(f"{label}: 100% 16 KB ELF64 PT_LOAD alignment verified across all {len(so_entries)} native .so file(s) (pure-Python ELF64)")
    else:
        rec.fail(f"{label}: 16 KB ELF64 PT_LOAD alignment violation(s)", elf_failures)

    if readelf_bin is not None:
        if not readelf_failures:
            rec.pass_(f"{label}: 100% 16 KB ELF PT_LOAD alignment cross-verified via {os.path.basename(readelf_bin)} -lW ({len(so_entries)} .so files)")
        else:
            rec.fail(f"{label}: readelf -lW 16 KB ELF alignment violation(s)", readelf_failures)
    elif not require_sdk_tools:
        rec.info(f"{label}: readelf not installed on host; pure-Python ELF64 verifier covered 100% of PT_LOAD segments")

    return sizes_by_abi


def _audit_dex_in_zip(
    rec: AuditRecorder,
    zf: zipfile.ZipFile,
    label: str,
    dex_pattern: re.Pattern[str],
    *,
    allow_recitation: bool,
    verify_r8_survival: bool,
    dexdump_bin: str | None,
    require_sdk_tools: bool,
) -> dict[str, int]:
    dex_entries = sorted(
        (info for info in zf.infolist() if dex_pattern.match(info.filename)),
        key=lambda info: info.filename,
    )
    dex_sizes = {info.filename: info.file_size for info in dex_entries}
    if not dex_entries:
        rec.fail(f"{label}: zero DEX files found matching {dex_pattern.pattern}")
        return dex_sizes

    forbidden_re = build_forbidden_dex_regex(allow_recitation)
    forbidden_str_re = build_forbidden_dex_string_regex(allow_recitation)
    all_class_defs: set[str] = set()
    py_hits: list[str] = []
    dex_str_hits: list[str] = []
    dexdump_hits: list[str] = []
    okhttp_user_agents: set[str] = set()

    if require_sdk_tools and dexdump_bin is None:
        rec.fail(f"{label}: dexdump not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")

    with tempfile.TemporaryDirectory(prefix="bayaan_dex_") as tmp_dir:
        tmp_root = Path(tmp_dir)
        for info in dex_entries:
            raw_dex = zf.read(info.filename)
            try:
                cdefs, tids, str_pool = parse_dex_descriptors(raw_dex)
            except Exception as exc:
                rec.fail(f"{label}: failed to parse {info.filename}: {exc}")
                continue
            all_class_defs.update(cdefs)
            for desc in sorted(cdefs | tids):
                if forbidden_re.search(desc):
                    py_hits.append(f"{info.filename}: {desc}")
            for s in str_pool:
                if OKHTTP_USER_AGENT_RE.match(s):
                    okhttp_user_agents.add(s)
                if s in ALLOWED_DEX_STRINGS:
                    continue
                if forbidden_str_re.search(s):
                    dex_str_hits.append(f"{info.filename}: string={s[:120]!r}")

            if dexdump_bin is not None:
                dex_file = tmp_root / info.filename.replace("/", "_")
                dex_file.write_bytes(raw_dex)
                rc, out, err = run_tool([dexdump_bin, "-f", str(dex_file)])
                if rc != 0 or not out.strip():
                    dexdump_hits.append(f"{info.filename}: dexdump failed (rc={rc}): {err.strip()[:200]}")
                else:
                    jvm_desc_re = re.compile(r"L[A-Za-z0-9_/$]+;")
                    for line in out.splitlines():
                        stripped = line.strip()
                        # Cross-check all JVM class/type descriptors (Class descriptor, Superclass,
                        # Interfaces, field/method/local types) plus source_file_idx filenames,
                        # without false-positiving on local-variable or field identifier names
                        # (e.g. `reg=5 tajweedRules Ljava/util/List;` or `name : 'homeSections'`).
                        if stripped.startswith("source_file_idx"):
                            if forbidden_re.search(stripped):
                                dexdump_hits.append(f"{info.filename}: {stripped}")
                            continue
                        for desc_m in jvm_desc_re.finditer(stripped):
                            if forbidden_re.search(desc_m.group(0)):
                                dexdump_hits.append(f"{info.filename}: {stripped}")
                                break

    _check_packaged_okhttp_version(rec, label, okhttp_user_agents)

    if not py_hits:
        rec.pass_(f"{label}: DEX class/type scan CLEAN across {len(dex_entries)} DEX file(s)")
    else:
        rec.fail(f"{label}: forbidden DEX class/type reference(s) detected", py_hits)

    if not dex_str_hits:
        rec.pass_(f"{label}: DEX string pool forensic scan CLEAN across {len(dex_entries)} DEX file(s)")
    else:
        rec.fail(f"{label}: forbidden string literal(s) detected in DEX string pool", dex_str_hits)

    if dexdump_bin is not None:
        if not dexdump_hits:
            rec.pass_(f"{label}: dexdump -f cross-check CLEAN across {len(dex_entries)} DEX file(s)")
        else:
            rec.fail(f"{label}: dexdump -f detected forbidden class(es)", dexdump_hits)
    elif not require_sdk_tools:
        rec.info(f"{label}: dexdump not installed on host; pure-Python DEX parser scanned 100% of class_defs, type_ids & string_ids")

    if verify_r8_survival:
        required_surviving = (
            list(REQUIRED_GLANCE_WIDGET_RECEIVERS)
            + list(REQUIRED_WIDGET_CONFIG_ACTIVITIES)
            + list(REQUIRED_WIDGET_INFRA_RECEIVERS)
            + list(REQUIRED_GLANCE_ACTION_CALLBACKS)
            + list(REQUIRED_WORKMANAGER_WORKERS)
            + [
                WIDGET_COMMAND_ACTIVITY,
                CAR_ARTWORK_PROVIDER,
                BAYAAN_MEDIA_SERVICE,
                BAYAAN_APPLICATION,
                MAIN_ACTIVITY,
                BAYAAN_ENGINE_CLASS,
            ]
        )
        missing_in_dex = [
            fqcn for fqcn in required_surviving if ("L" + fqcn.replace(".", "/") + ";") not in all_class_defs
        ]
        if not missing_in_dex:
            rec.pass_(
                f"{label}: R8 survival verified for all {len(required_surviving)} critical classes "
                "(12 Glance receivers, 5 configs, CarArtworkProvider, BayaanMediaService, BayaanEngine)"
            )
        else:
            rec.fail(f"{label}: critical manifest/engine class(es) missing from compiled DEX", missing_in_dex)

    return dex_sizes


def _check_packaged_okhttp_version(rec: AuditRecorder, label: str, user_agents: set[str]) -> None:
    """OkHttp ships no version file, but its default user agent `okhttp/<version>` is in the DEX."""
    if not user_agents:
        rec.fail(
            f"{label}: no `okhttp/<version>` constant in the DEX string pool, "
            "so the packaged OkHttp version cannot be verified"
        )
        return
    too_old = sorted(
        agent
        for agent in user_agents
        if (parse_semver(agent.removeprefix("okhttp/")) or (0, 0, 0)) < MIN_OKHTTP_VERSION
    )
    if too_old:
        rec.fail(f"{label}: packaged OkHttp violates the >= 4.12.1 floor", too_old)
    else:
        rec.pass_(f"{label}: packaged OkHttp is {', '.join(sorted(user_agents))} (>= 4.12.1)")


def audit_release_apk(
    rec: AuditRecorder,
    apk_path: Path,
    *,
    allow_recitation: bool,
    require_sdk_tools: bool,
    skip_bundled_assets: bool,
) -> None:
    label = f"APK({apk_path.name})"
    rec.section(f"[5/6] Auditing compiled Release APK: {apk_path}")

    if not apk_path.is_file() or apk_path.stat().st_size == 0:
        rec.fail(f"{label}: Release APK missing or empty: {apk_path}")
        return

    zipalign_bin = find_sdk_tool("zipalign")
    aapt2_bin = find_sdk_tool("aapt2")
    dexdump_bin = find_sdk_tool("dexdump")
    readelf_bin = find_readelf_tool()

    if zipalign_bin is not None:
        rc, out, err = run_tool([zipalign_bin, "-c", "-P", "16", "4", str(apk_path)])
        if rc == 0:
            rec.pass_(f"{label}: zipalign -c -P 16 4 PASS")
        else:
            rec.fail(f"{label}: zipalign -c -P 16 4 FAILED (rc={rc})", [l for l in (out + "\n" + err).splitlines() if l.strip()][:20])
    elif require_sdk_tools:
        rec.fail(f"{label}: zipalign not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")
    else:
        rec.info(f"{label}: zipalign not installed on host; running pure-Python 16 KB local-header offset check")

    ok_offsets, offset_errors = inspect_apk_zip_16kb_offsets(apk_path)
    if ok_offsets and not offset_errors:
        rec.pass_(f"{label}: all {len(ok_offsets)} APK lib/*/*.so entries stored uncompressed at exact 16 KB (0x4000) offsets")
    else:
        rec.fail(f"{label}: APK uncompressed 16 KB .so zip alignment check failed", offset_errors or ["Zero lib/*/*.so entries found in APK"])

    try:
        zf = zipfile.ZipFile(apk_path, "r")
    except zipfile.BadZipFile as exc:
        rec.fail(f"{label}: corrupt ZIP/APK archive: {exc}")
        return

    with zf:
        bad_entries = [name for name in sorted(zf.namelist()) if FORBIDDEN_ARCHIVE_ENTRY_RE.search(name)]
        if not bad_entries:
            rec.pass_(f"{label}: ZERO index.android.bundle / .jsbundle / .hbc / .hermes / expo-* / node_modules / widget_ayat.json / .js entries")
        else:
            rec.fail(f"{label}: forbidden RN/Expo/JS/legacy archive entry(ies) found", bad_entries)

        so_sizes = _audit_native_libs_in_zip(
            rec, zf, label, "lib/", allow_recitation=allow_recitation, readelf_bin=readelf_bin, require_sdk_tools=require_sdk_tools
        )

        if aapt2_bin is not None:
            rc_b, badging, err_b = run_tool([aapt2_bin, "dump", "badging", str(apk_path)])
            if rc_b != 0 or not badging.strip():
                rec.fail(f"{label}: aapt2 dump badging failed (rc={rc_b}): {err_b.strip()}")
            else:
                b_errors: list[str] = []
                if not re.search(r"package: name='com\.bayaan\.app'", badging):
                    b_errors.append("applicationId is NOT com.bayaan.app")
                if not re.search(r"(?:sdkVersion|minSdkVersion):'24'", badging):
                    b_errors.append("minSdk is NOT 24")
                if not re.search(r"targetSdkVersion:'36'", badging):
                    b_errors.append("targetSdk is NOT 36")
                m_vc = re.search(r"versionCode='(\d+)'", badging)
                vc = int(m_vc.group(1)) if m_vc else 0
                if vc < MIN_VERSION_CODE:
                    b_errors.append(f"versionCode={vc} must be >= {MIN_VERSION_CODE}")
                if "application-debuggable" in badging:
                    b_errors.append("application-debuggable present in Release APK!")
                if not b_errors:
                    rec.pass_(f"{label}: aapt2 badging verified (com.bayaan.app, minSdk=24, targetSdk=36, versionCode={vc}, non-debuggable)")
                else:
                    rec.fail(f"{label}: aapt2 badging identity failure", b_errors)

            rc_p, perms, err_p = run_tool([aapt2_bin, "dump", "permissions", str(apk_path)])
            if rc_p != 0 or not perms.strip():
                rec.fail(f"{label}: aapt2 dump permissions failed (rc={rc_p}): {err_p.strip()}")
            else:
                forb_perm_re = (
                    r"SYSTEM_ALERT_WINDOW|SCHEDULE_EXACT_ALARM|USE_EXACT_ALARM"
                    if allow_recitation
                    else r"SYSTEM_ALERT_WINDOW|SCHEDULE_EXACT_ALARM|USE_EXACT_ALARM|RECORD_AUDIO"
                )
                perm_hits = [ln.strip() for ln in perms.splitlines() if re.search(forb_perm_re, ln)]
                if "android.permission.INTERNET" not in perms:
                    rec.fail(f"{label}: aapt2 permissions missing android.permission.INTERNET")
                elif perm_hits:
                    rec.fail(f"{label}: aapt2 permissions contains forbidden permission(s)", perm_hits)
                else:
                    rec.pass_(f"{label}: aapt2 permissions verified (zero forbidden permissions)")

            rc_x, xmltree, err_x = run_tool([aapt2_bin, "dump", "xmltree", str(apk_path), "--file", "AndroidManifest.xml"])
            if rc_x != 0 or not xmltree.strip():
                rec.fail(f"{label}: aapt2 dump xmltree failed (rc={rc_x}): {err_x.strip()}")
            else:
                verify_manifest_info(
                    rec, parse_aapt2_xmltree(xmltree), f"{label}[aapt2-xmltree]", is_compiled=True, allow_recitation=allow_recitation
                )
        else:
            if require_sdk_tools:
                rec.fail(f"{label}: aapt2 not found on PATH / ANDROID_SDK_ROOT (--require-sdk-tools)")
            else:
                rec.info(f"{label}: aapt2 not installed on host; verifying compiled AndroidManifest.xml via pure-Python AXML parser")
            if "AndroidManifest.xml" not in zf.namelist():
                rec.fail(f"{label}: AndroidManifest.xml missing from APK")
            else:
                try:
                    verify_manifest_info(
                        rec, parse_apk_axml_manifest(zf.read("AndroidManifest.xml")), f"{label}[axml]", is_compiled=True, allow_recitation=allow_recitation
                    )
                except Exception as exc:
                    rec.fail(f"{label}: pure-Python AXML manifest parsing failed: {exc}")

        if not skip_bundled_assets:
            _audit_bundled_licenses_in_zip(rec, zf, label, prefix="")
        else:
            rec.info(f"{label}: skipped bundled legal licenses check (--skip-bundled-assets)")

        dex_sizes = _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=True, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )

        apk_bytes = apk_path.stat().st_size
        rec.telemetry.setdefault("apks", {})[str(apk_path)] = {
            "total_bytes": apk_bytes,
            "native_libs_by_abi": so_sizes,
            "dex_bytes": dex_sizes,
        }
        rec.info(
            f"{label}: size={apk_bytes / (1024 * 1024):.2f} MiB, dex_files={len(dex_sizes)} ({sum(dex_sizes.values()) / (1024 * 1024):.2f} MiB)"
        )


def audit_release_aab(
    rec: AuditRecorder,
    aab_path: Path,
    *,
    allow_recitation: bool,
    require_sdk_tools: bool,
    skip_bundled_assets: bool,
) -> None:
    label = f"AAB({aab_path.name})"
    rec.section(f"[6/6] Auditing compiled Play Store Release AAB: {aab_path}")

    if not aab_path.is_file() or aab_path.stat().st_size == 0:
        rec.fail(f"{label}: Release AAB missing or empty: {aab_path}")
        return

    dexdump_bin = find_sdk_tool("dexdump")
    readelf_bin = find_readelf_tool()

    try:
        zf = zipfile.ZipFile(aab_path, "r")
    except zipfile.BadZipFile as exc:
        rec.fail(f"{label}: corrupt ZIP/AAB archive: {exc}")
        return

    with zf:
        bad_entries = [name for name in sorted(zf.namelist()) if FORBIDDEN_ARCHIVE_ENTRY_RE.search(name)]
        if not bad_entries:
            rec.pass_(f"{label}: ZERO index.android.bundle / .jsbundle / .hbc / .hermes / expo-* / node_modules / widget_ayat.json / .js entries")
        else:
            rec.fail(f"{label}: forbidden RN/Expo/JS/legacy archive entry(ies) found", bad_entries)

        so_sizes = _audit_native_libs_in_zip(
            rec, zf, label, "base/lib/", allow_recitation=allow_recitation, readelf_bin=readelf_bin, require_sdk_tools=require_sdk_tools
        )

        manifest_entry = "base/manifest/AndroidManifest.xml"
        if manifest_entry not in zf.namelist():
            rec.fail(f"{label}: missing {manifest_entry} inside AAB")
        else:
            try:
                verify_manifest_info(
                    rec, parse_aab_proto_manifest(zf.read(manifest_entry)), f"{label}[proto-manifest]", is_compiled=True, allow_recitation=allow_recitation
                )
            except Exception as exc:
                rec.fail(f"{label}: failed to decode protobuf {manifest_entry}: {exc}")

        if not skip_bundled_assets:
            _audit_bundled_licenses_in_zip(rec, zf, label, prefix="base/")
        else:
            rec.info(f"{label}: skipped bundled legal licenses check (--skip-bundled-assets)")

        dex_sizes = _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^base/dex/classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=True, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )

        aab_bytes = aab_path.stat().st_size
        rec.telemetry.setdefault("aabs", {})[str(aab_path)] = {
            "total_bytes": aab_bytes,
            "native_libs_by_abi": so_sizes,
            "dex_bytes": dex_sizes,
        }
        rec.info(
            f"{label}: size={aab_bytes / (1024 * 1024):.2f} MiB, dex_files={len(dex_sizes)} ({sum(dex_sizes.values()) / (1024 * 1024):.2f} MiB)"
        )


def audit_debug_apk_dex(rec: AuditRecorder, debug_apk: Path, *, allow_recitation: bool, require_sdk_tools: bool) -> None:
    label = f"DebugAPK({debug_apk.name})"
    if not debug_apk.is_file() or debug_apk.stat().st_size == 0:
        rec.fail(f"{label}: Debug APK missing or empty: {debug_apk}")
        return
    dexdump_bin = find_sdk_tool("dexdump")
    with zipfile.ZipFile(debug_apk, "r") as zf:
        _audit_dex_in_zip(
            rec, zf, label, re.compile(r"^classes\d*\.dex$"), allow_recitation=allow_recitation, verify_r8_survival=False, dexdump_bin=dexdump_bin, require_sdk_tools=require_sdk_tools
        )


def audit_r8_mapping(rec: AuditRecorder, mapping_path: Path, *, allow_recitation: bool) -> None:
    label = f"R8Mapping({mapping_path.name})"
    if not mapping_path.is_file() or mapping_path.stat().st_size == 0:
        rec.fail(f"{label}: Release R8 mapping.txt missing or empty: {mapping_path}")
        return
    forbidden_re = build_forbidden_mapping_regex(allow_recitation)
    hits: list[str] = []
    class_count = 0
    with mapping_path.open("r", encoding="utf-8", errors="replace") as fh:
        for lineno, line in enumerate(fh, 1):
            if not line or line[0].isspace() or line.startswith("#"):
                continue
            if " -> " in line and line.rstrip().endswith(":"):
                class_count += 1
                orig = line.split(" -> ", 1)[0].strip()
                if forbidden_re.search(orig):
                    hits.append(f"line {lineno}: {orig}")
    if class_count == 0:
        rec.fail(f"{label}: R8 mapping.txt contains zero class mappings")
    elif not hits:
        rec.pass_(f"{label}: R8 pre-obfuscation symbol audit CLEAN ({class_count} classes scanned)")
    else:
        rec.fail(f"{label}: forbidden pre-obfuscation class(es) found in R8 mapping.txt", hits)


def main(argv: list[str]) -> int:
    p = argparse.ArgumentParser(add_help=False)
    p.add_argument("--repo", type=Path, required=True)
    p.add_argument("--apk", type=Path, action="append", default=[])
    p.add_argument("--aab", type=Path, action="append", default=[])
    p.add_argument("--debug-apk", type=Path, default=None)
    p.add_argument("--mapping", type=Path, default=None)
    p.add_argument("--gradle-deps", type=Path, default=None)
    p.add_argument("--allow-recitation", action="store_true")
    p.add_argument("--require-sdk-tools", action="store_true")
    p.add_argument("--allow-pure-python-fallback", action="store_true")
    p.add_argument("--skip-bundled-assets", action="store_true")
    p.add_argument("--json-out", type=Path, default=None)
    args = p.parse_args(argv)

    require_sdk_tools = args.require_sdk_tools or (
        not args.allow_pure_python_fallback
        and (
            sys.platform.startswith("linux")
            or bool(os.environ.get("ANDROID_SDK_ROOT"))
            or bool(os.environ.get("ANDROID_HOME"))
        )
    )

    rec = AuditRecorder()
    print("============================================================================")
    print(" Bayaan Native Android — Zero-RN / Zero-Expo / 16 KB ELF Certification Audit")
    print(f" Repo: {args.repo}")
    print(
        f" Mode: recitation={'OPT-IN' if args.allow_recitation else 'OFF (default Release)'}, "
        f"sdk_tools={'REQUIRED' if require_sdk_tools else 'AUTO+PURE-PYTHON'}"
    )
    print("============================================================================")

    if not args.repo.is_dir():
        rec.fail(f"--repo directory does not exist: {args.repo}")
    else:
        audit_repo_source_tree(
            rec,
            args.repo.resolve(),
            allow_recitation=args.allow_recitation,
            gradle_deps_file=args.gradle_deps,
        )

    if not args.apk:
        print("\n[5/6] No --apk provided (source-only audit). Pass --apk <app-release.apk> to audit Release APK.")
    else:
        for apk_path in args.apk:
            audit_release_apk(
                rec,
                apk_path,
                allow_recitation=args.allow_recitation,
                require_sdk_tools=require_sdk_tools,
                skip_bundled_assets=args.skip_bundled_assets,
            )

    if not args.aab:
        print("\n[6/6] No --aab provided (source-only audit). Pass --aab <app-release.aab> to audit Play Store Release AAB.")
    else:
        for aab_path in args.aab:
            audit_release_aab(
                rec,
                aab_path,
                allow_recitation=args.allow_recitation,
                require_sdk_tools=require_sdk_tools,
                skip_bundled_assets=args.skip_bundled_assets,
            )

    if args.debug_apk is not None:
        rec.section(f"[Extra] Auditing unminified Debug APK DEX: {args.debug_apk}")
        audit_debug_apk_dex(rec, args.debug_apk, allow_recitation=args.allow_recitation, require_sdk_tools=require_sdk_tools)

    if args.mapping is not None:
        rec.section(f"[Extra] Auditing Release R8 mapping.txt: {args.mapping}")
        audit_r8_mapping(rec, args.mapping, allow_recitation=args.allow_recitation)

    if args.json_out is not None:
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(rec.to_dict(), indent=2) + "\n", encoding="utf-8")

    print("")
    print("============================================================================")
    print(f" Audit Result: {rec.pass_count} passed, {rec.violation_count} violation(s)")
    print("============================================================================")
    return 0 if rec.violation_count == 0 else 1


sys.exit(main(sys.argv[1:]))
PY
