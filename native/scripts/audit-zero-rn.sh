#!/usr/bin/env bash
# Deterministic Zero-RN / Zero-Expo / Zero-JS-Runtime Certification Audit
# for Bayaan Native iOS (`bayaan-native`).
#
# Performs reproducible checks across:
#   1. Repo root (`-maxdepth 1`) + source tree (`ios/`, `crates/`, `scripts/`) for forbidden RN/Expo/CocoaPods/JS files
#   2. Package & build manifests (`ios/Package.swift`, `ios/project.yml`, `ios/Bayaan.xcodeproj/project.pbxproj`, `Cargo.toml`, `crates/*/Cargo.toml`)
#   3. Source `Info.plist` & `.entitlements` files (`CFBundleURLSchemes == ["bayaan"]`, App Groups, privacy, zero Expo/RN keys)
#   4. Swift/ObjC/C++ imports & runtime identifiers (zero `React`, `RCT*`, `Fabric`, `Metro`, `Expo*`, `Hermes`,
#      `JavaScriptCore`, `WebKit`, `Skia`, `Reanimated`, `Yoga`, `EXPO_PUBLIC_*`, `PHPhotoLibrary`)
#   5. Compiled `.app` bundle(s) passed via `--app <path/to/Bayaan.app>`:
#      - Compiled Info.plist verification for `Bayaan.app`, `BayaanWidgets.appex`, `BayaanShareExtension.appex`
#        (incl. zero `EXUpdatesRuntimeVersion`, `NSBonjourServices` `_expo`, `NSUserActivityTypes` `expo`, `NSLocalNetworkUsageDescription` `expo`)
#      - `otool -L` dynamic linkage AND `nm` + `strings` static symbol/string audit across EVERY Mach-O binary
#        (zero RN/Expo/Hermes/Metro/Fabric/Yoga/Reanimated/Skia/JSC/WebKit/Photos/`EXPO_PUBLIC_`/`PreviewBayaanEngine`/debug-arg symbols)
#      - Bundle resource audit (`find`) proving zero `.jsbundle`, `.hbc`, `.hermes`, `expo-*`, `node_modules`,
#        or JS app runtime files (allowlisting ONLY Safari `ShareExtensionPreprocessor.js`), plus required legal licenses (`NPL-1.2.txt`, `quran-asr-small-MIT.txt`)
#
# Usage:
#   ./scripts/audit-zero-rn.sh [--app <path/to/Bayaan.app>]...
#
# Exits 0 ONLY when 100% of checks pass with ZERO violations; exits 1 on ANY violation.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLES=()

usage() {
  cat <<'EOF'
Usage: ./scripts/audit-zero-rn.sh [--app <path/to/Bayaan.app>]...

Options:
  --app <path>   Path to a compiled Bayaan.app bundle to audit (may be passed multiple times,
                 e.g. both Release Simulator and Release Generic Device bundles).
  -h, --help     Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      if [[ $# -lt 2 ]]; then
        echo "ERROR: --app requires a path argument" >&2
        exit 2
      fi
      APP_BUNDLES+=("$2")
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

VIOLATIONS=0
PASS_COUNT=0

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  echo "  [PASS] $1"
}

fail() {
  VIOLATIONS=$((VIOLATIONS + 1))
  echo "  [FAIL] $1" >&2
}

info() {
  echo "  [INFO] $1"
}

echo "========================================================================"
echo " Bayaan Native — Zero-RN / Zero-Expo / Zero-JS-Runtime Certification"
echo " Repo: ${REPO_ROOT}"
echo "========================================================================"

# ------------------------------------------------------------------------------
# 1. Repo Root & Source Tree Forbidden Files & JS Runtime Audit
# ------------------------------------------------------------------------------
echo ""
echo "[1/5] Auditing repo root and source tree (ios/, crates/, scripts/) for forbidden RN/Expo/JS artifacts..."

ROOT_FORBIDDEN_FILES="$(
  find "${REPO_ROOT}" -maxdepth 1 \
    \( \
      -name "Podfile" -o -name "Podfile.lock" -o -name "Pods" -o \
      -name "node_modules" -o -name "package.json" -o -name "package-lock.json" -o \
      -name "yarn.lock" -o -name "pnpm-lock.yaml" -o \
      -name "metro.config.*" -o -name "babel.config.*" -o \
      -name "app.json" -o -name "app.config.*" -o \
      -name "*.podspec" -o -name "*.jsbundle" -o -name "*.hbc" -o -name "*.hermes" -o \
      -name "*.ts" -o -name "*.tsx" -o -name "*.jsx" -o -name "*.js" \
    \) -print | sort
)"

if [[ -z "${ROOT_FORBIDDEN_FILES}" ]]; then
  pass "Zero Podfile/CocoaPods/node_modules/package.json/Metro/Babel/Expo/JS/TS files at repo root"
else
  fail "Forbidden RN/Expo/Node/CocoaPods/JS files detected at repo root:"
  echo "${ROOT_FORBIDDEN_FILES}" >&2
fi

FORBIDDEN_FILES="$(
  find "${REPO_ROOT}/ios" "${REPO_ROOT}/crates" "${REPO_ROOT}/scripts" \
    \( -path "*/.build/*" -o -path "*/target/*" -o -path "*/bayaan_data/*" -o -path "*/Bayaan.xcodeproj/xcuserdata/*" -o -path "*/Bayaan.xcodeproj/project.xcworkspace/*" \) -prune -o \
    \( \
      -name "Podfile" -o -name "Podfile.lock" -o -name "Pods" -o \
      -name "node_modules" -o -name "package.json" -o -name "package-lock.json" -o \
      -name "yarn.lock" -o -name "pnpm-lock.yaml" -o \
      -name "metro.config.*" -o -name "babel.config.*" -o \
      -name "app.json" -o -name "app.config.*" -o \
      -name "*.podspec" -o -name "*.jsbundle" -o -name "*.hbc" -o -name "*.hermes" -o \
      -name "*.ts" -o -name "*.tsx" -o -name "*.jsx" \
    \) -print
)"

if [[ -z "${FORBIDDEN_FILES}" ]]; then
  pass "Zero Podfile/CocoaPods/node_modules/Metro/Expo/JS-bundle/TS files in ios/, crates/, scripts/"
else
  fail "Forbidden RN/Expo/CocoaPods/JS files detected:"
  echo "${FORBIDDEN_FILES}" >&2
fi

JS_FILES="$(
  find "${REPO_ROOT}/ios" "${REPO_ROOT}/crates" "${REPO_ROOT}/scripts" \
    \( -path "*/.build/*" -o -path "*/DerivedData/*" -o -path "*/target/*" -o -path "*/bayaan_data/*" -o -path "*/Bayaan.xcodeproj/xcuserdata/*" -o -path "*/Bayaan.xcodeproj/project.xcworkspace/*" \) -prune -o \
    -name "*.js" -print | sort
)"

EXPECTED_ONLY_JS="${REPO_ROOT}/ios/ShareExtension/ShareExtensionPreprocessor.js"
if [[ "${JS_FILES}" == "${EXPECTED_ONLY_JS}" ]]; then
  pass "Only allowed .js file is Safari ShareExtensionPreprocessor.js (NSExtensionJavaScriptPreprocessingFile; zero app JS runtime)"
elif [[ -z "${JS_FILES}" ]]; then
  fail "Expected Safari preprocessing helper ios/ShareExtension/ShareExtensionPreprocessor.js is missing"
else
  fail "Unexpected .js files detected outside ShareExtensionPreprocessor.js:"
  echo "${JS_FILES}" >&2
fi

# ------------------------------------------------------------------------------
# 2. Manifest & Dependency Audit (Package.swift, project.yml, project.pbxproj, Cargo.toml)
# ------------------------------------------------------------------------------
echo ""
echo "[2/5] Auditing Package.swift, project.yml, project.pbxproj, and Cargo.toml manifests..."

MANIFEST_FILES=(
  "${REPO_ROOT}/ios/Package.swift"
  "${REPO_ROOT}/ios/project.yml"
  "${REPO_ROOT}/Cargo.toml"
)
if [[ -f "${REPO_ROOT}/ios/Bayaan.xcodeproj/project.pbxproj" ]]; then
  MANIFEST_FILES+=("${REPO_ROOT}/ios/Bayaan.xcodeproj/project.pbxproj")
fi
while IFS= read -r cargo_file; do
  MANIFEST_FILES+=("${cargo_file}")
done < <(find "${REPO_ROOT}/crates" -maxdepth 2 -name "Cargo.toml" | sort)

MANIFEST_HITS="$(
  grep -Eni "(react.?native|\bRCT[A-Z]|RCTFabric|\bFabric\b|hermes|metro|reanimated|RNSkia|\bSkia\b|JavaScriptCore|WebKit|CocoaPods|Podfile|node_modules|exp\+bayaan|\bExpo\b|expo-|Yoga)" \
    "${MANIFEST_FILES[@]}" || true
)"

if [[ -z "${MANIFEST_HITS}" ]]; then
  pass "Zero RN/Expo/Hermes/Metro/Fabric/Skia/Reanimated/Yoga/JavaScriptCore/WebKit/CocoaPods deps in manifests (${#MANIFEST_FILES[@]} files incl. project.pbxproj)"
else
  fail "Forbidden dependency or manifest reference found:"
  echo "${MANIFEST_HITS}" >&2
fi

# ------------------------------------------------------------------------------
# 3. Source Info.plist & Entitlements Audit
# ------------------------------------------------------------------------------
echo ""
echo "[3/5] Auditing source Info.plist and .entitlements files..."

# plutil ships with macOS only; python3 parses the same files on Linux and CI.
lint_plist() {
  if command -v plutil >/dev/null 2>&1; then
    plutil -lint "$1"
  else
    python3 -c 'import plistlib, sys; plistlib.load(open(sys.argv[1], "rb"))' "$1"
  fi
}

for plist_file in \
  "${REPO_ROOT}/ios/BayaanApp/Info.plist" \
  "${REPO_ROOT}/ios/BayaanWidgets/Info.plist" \
  "${REPO_ROOT}/ios/ShareExtension/Info.plist" \
  "${REPO_ROOT}/ios/BayaanApp/Bayaan.entitlements" \
  "${REPO_ROOT}/ios/BayaanWidgets/BayaanWidgets.entitlements" \
  "${REPO_ROOT}/ios/ShareExtension/ShareExtension.entitlements" \
  "${REPO_ROOT}/ios/BayaanApp/PrivacyInfo.xcprivacy" \
  "${REPO_ROOT}/ios/BayaanWidgets/PrivacyInfo.xcprivacy" \
  "${REPO_ROOT}/ios/ShareExtension/PrivacyInfo.xcprivacy"; do
  if [[ ! -f "${plist_file}" ]]; then
    fail "Missing required plist/entitlements/privacy file: ${plist_file}"
  elif lint_plist "${plist_file}" >/dev/null 2>&1; then
    pass "Valid plist: ${plist_file#${REPO_ROOT}/}"
  else
    fail "Invalid plist: ${plist_file#${REPO_ROOT}/}"
  fi
done

if python3 - "${REPO_ROOT}" <<'PY'
import plistlib, sys
from pathlib import Path

root = Path(sys.argv[1])
errors = []

def load_plist(rel):
    with (root / rel).open("rb") as f:
        return plistlib.load(f)

app_plist = load_plist("ios/BayaanApp/Info.plist")
url_schemes = []
for entry in app_plist.get("CFBundleURLTypes", []):
    url_schemes.extend(entry.get("CFBundleURLSchemes", []))
if url_schemes not in (["bayaan"], ["$(BAYAAN_URL_SCHEME)"]):
    errors.append(f"BayaanApp/Info.plist CFBundleURLSchemes expected ['bayaan'] or ['$(BAYAAN_URL_SCHEME)'], got {url_schemes!r}")

valid_app_groups = {"group.com.bayaan.app", "group.$(BAYAAN_APP_BUNDLE_ID)"}
if app_plist.get("AppGroupIdentifier") not in valid_app_groups:
    errors.append(f"BayaanApp/Info.plist AppGroupIdentifier mismatch: {app_plist.get('AppGroupIdentifier')!r}")
if app_plist.get("BayaanAppGroup") not in valid_app_groups:
    errors.append(f"BayaanApp/Info.plist BayaanAppGroup mismatch: {app_plist.get('BayaanAppGroup')!r}")
if app_plist.get("BayaanURLScheme") not in ("bayaan", "$(BAYAAN_URL_SCHEME)"):
    errors.append(f"BayaanApp/Info.plist BayaanURLScheme mismatch: {app_plist.get('BayaanURLScheme')!r}")

project_yml = (root / "ios/project.yml").read_text(encoding="utf-8")
if "BAYAAN_APP_BUNDLE_ID: com.bayaan.app" not in project_yml:
    errors.append("ios/project.yml must default BAYAAN_APP_BUNDLE_ID to com.bayaan.app")
if "BAYAAN_URL_SCHEME: bayaan" not in project_yml:
    errors.append("ios/project.yml must default BAYAAN_URL_SCHEME to bayaan")

locs = set(app_plist.get("CFBundleLocalizations", []))
if not {"en", "ar"}.issubset(locs):
    errors.append(f"BayaanApp/Info.plist CFBundleLocalizations missing en/ar: {sorted(locs)}")

scene_cfg = app_plist.get("UIApplicationSceneManifest", {}).get("UISceneConfigurations", {})
if "UIWindowSceneSessionRoleApplication" in scene_cfg:
    errors.append("BayaanApp/Info.plist must NOT override UIWindowSceneSessionRoleApplication")
if "CPTemplateApplicationSceneSessionRoleApplication" not in scene_cfg:
    errors.append("BayaanApp/Info.plist missing CarPlay scene role CPTemplateApplicationSceneSessionRoleApplication")

forbidden_app_keys = [
    "EXDevLauncher", "EXUpdatesURL", "EXUpdatesEnabled", "EXUpdatesRuntimeVersion",
    "RCTNewArchEnabled", "RCTMetroPort", "NSPhotoLibraryUsageDescription",
]
for k in forbidden_app_keys:
    if k in app_plist:
        errors.append(f"BayaanApp/Info.plist contains forbidden key: {k}")

# iOS ends the app when Save Image is tapped in the share sheet without this text.
if not app_plist.get("NSPhotoLibraryAddUsageDescription"):
    errors.append("BayaanApp/Info.plist missing NSPhotoLibraryAddUsageDescription")

bonjour = app_plist.get("NSBonjourServices", [])
if any("expo" in str(s).lower() for s in bonjour):
    errors.append(f"BayaanApp/Info.plist contains Expo Bonjour service: {bonjour!r}")

user_activities = app_plist.get("NSUserActivityTypes", [])
if any("expo" in str(a).lower() for a in user_activities):
    errors.append(f"BayaanApp/Info.plist contains Expo NSUserActivityTypes entry: {user_activities!r}")

local_net_desc = app_plist.get("NSLocalNetworkUsageDescription")
if local_net_desc is not None and "expo" in str(local_net_desc).lower():
    errors.append(f"BayaanApp/Info.plist contains Expo NSLocalNetworkUsageDescription: {local_net_desc!r}")

widget_plist = load_plist("ios/BayaanWidgets/Info.plist")
if widget_plist.get("BayaanAppGroup") not in valid_app_groups:
    errors.append(f"BayaanWidgets/Info.plist BayaanAppGroup mismatch: {widget_plist.get('BayaanAppGroup')!r}")
if widget_plist.get("NSExtension", {}).get("NSExtensionPointIdentifier") != "com.apple.widgetkit-extension":
    errors.append("BayaanWidgets/Info.plist wrong NSExtensionPointIdentifier")

share_plist = load_plist("ios/ShareExtension/Info.plist")
if share_plist.get("AppGroupIdentifier") not in valid_app_groups:
    errors.append(f"ShareExtension/Info.plist AppGroupIdentifier mismatch: {share_plist.get('AppGroupIdentifier')!r}")
share_ext = share_plist.get("NSExtension", {})
if share_ext.get("NSExtensionPointIdentifier") != "com.apple.share-services":
    errors.append("ShareExtension/Info.plist wrong NSExtensionPointIdentifier")
share_attrs = share_ext.get("NSExtensionAttributes", {})
if share_attrs.get("NSExtensionActivationRule", {}).get("NSExtensionActivationSupportsFileWithMaxCount") != 10:
    errors.append("ShareExtension/Info.plist expected NSExtensionActivationSupportsFileWithMaxCount == 10")
if share_attrs.get("NSExtensionJavaScriptPreprocessingFile") != "ShareExtensionPreprocessor":
    errors.append("ShareExtension/Info.plist expected NSExtensionJavaScriptPreprocessingFile == ShareExtensionPreprocessor")

for ent_rel in [
    "ios/BayaanApp/Bayaan.entitlements",
    "ios/BayaanWidgets/BayaanWidgets.entitlements",
    "ios/ShareExtension/ShareExtension.entitlements",
]:
    ent = load_plist(ent_rel)
    groups = ent.get("com.apple.security.application-groups", [])
    if "group.com.bayaan.app" not in groups:
        errors.append(f"{ent_rel} missing group.com.bayaan.app")
    if "com.apple.developer.declared-age-range" in ent:
        errors.append(f"{ent_rel} contains forbidden com.apple.developer.declared-age-range")

if errors:
    for e in errors:
        print(f"ERROR: {e}", file=sys.stderr)
    sys.exit(1)
PY
then
  pass "Source Info.plist & entitlements invariants verified (ONLY 'bayaan' URL scheme, zero 'exp+bayaan', exact App Group & privacy)"
else
  fail "Source Info.plist / entitlements validation failed"
fi

# ------------------------------------------------------------------------------
# 4. Source Swift / ObjC / C++ Imports & Runtime Identifiers Audit
# ------------------------------------------------------------------------------
echo ""
echo "[4/5] Auditing Swift/ObjC/C++ imports and runtime identifiers..."

IMPORT_HITS="$(
  grep -rnE "^[[:space:]]*(import|@import|#import|#include)[[:space:]]+[<\"']?(React|RCT|Fabric|Metro|Expo|EX[A-Z]|hermes|Hermes|JavaScriptCore|WebKit|Photos|Skia|RNSkia|Reanimated|Yoga)" \
    "${REPO_ROOT}/ios/BayaanApp" \
    "${REPO_ROOT}/ios/BayaanWidgets" \
    "${REPO_ROOT}/ios/ShareExtension" \
    "${REPO_ROOT}/ios/Sources" \
    --exclude-dir="bayaan_data" || true
)"

if [[ -z "${IMPORT_HITS}" ]]; then
  pass "Zero forbidden framework/library imports across ios/{BayaanApp,BayaanWidgets,ShareExtension,Sources}"
else
  fail "Forbidden framework/library imports found:"
  echo "${IMPORT_HITS}" >&2
fi

EXPO_ENV_HITS="$(
  grep -rnE "EXPO_PUBLIC_|PHPhotoLibrary|UIImageWriteToSavedPhotosAlbum" \
    "${REPO_ROOT}/ios/BayaanApp" \
    "${REPO_ROOT}/ios/BayaanWidgets" \
    "${REPO_ROOT}/ios/ShareExtension" \
    "${REPO_ROOT}/ios/Sources" \
    --exclude-dir="bayaan_data" | grep -vE "^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*)" || true
)"

if [[ -z "${EXPO_ENV_HITS}" ]]; then
  pass "Zero EXPO_PUBLIC_* runtime env lookups or PHPhotoLibrary code references in iOS targets"
else
  fail "Forbidden EXPO_PUBLIC_* or PHPhotoLibrary code reference found:"
  echo "${EXPO_ENV_HITS}" >&2
fi

info "Documented read-only legacy RN upgrade compatibility identifiers (zero JS runtime):"
info "  - crates/bayaan-db/src/{async_storage,mmkv_v4,user_migrate}.rs (reads legacy RCTAsyncLocalStorage_V1 / RKStorage / MMKV v4)"
info "  - ios/Sources/BayaanUI/Data/RnUpgradeCoordinator.swift (passes legacy storage paths to Rust)"
info "  - ios/BayaanApp/BayaanAppDelegate.swift::LegacyReactNativeSceneMigration (purges stale RN build-940 Phone UISceneSession)"
info "  - ios/ShareExtension/ShareExtensionPreprocessor.js (Apple Safari NSExtensionJavaScriptPreprocessingFile)"

# ------------------------------------------------------------------------------
# 5. Compiled .app Bundle & Mach-O Binary Audit (when --app provided)
# ------------------------------------------------------------------------------
echo ""
if [[ ${#APP_BUNDLES[@]} -eq 0 ]]; then
  echo "[5/5] No --app bundle provided (source-only audit completed). Pass --app <path/to/Bayaan.app> to audit compiled binaries."
else
  echo "[5/5] Auditing ${#APP_BUNDLES[@]} compiled .app bundle(s)..."
  for APP_PATH in "${APP_BUNDLES[@]}"; do
    echo ""
    echo "  --- Bundle: ${APP_PATH} ---"
    if [[ ! -d "${APP_PATH}" ]]; then
      fail "App bundle directory does not exist: ${APP_PATH}"
      continue
    fi

    WIDGET_APPEX="${APP_PATH}/PlugIns/BayaanWidgets.appex"
    SHARE_APPEX="${APP_PATH}/PlugIns/BayaanShareExtension.appex"

    if [[ ! -d "${WIDGET_APPEX}" ]]; then
      fail "Missing embedded widget extension: ${WIDGET_APPEX}"
    else
      pass "Embedded BayaanWidgets.appex present"
    fi

    if [[ ! -d "${SHARE_APPEX}" ]]; then
      fail "Missing embedded share extension: ${SHARE_APPEX}"
    else
      pass "Embedded BayaanShareExtension.appex present"
    fi

    # 5a. Compiled Info.plist checks for all 3 bundles
    if python3 - "${APP_PATH}" <<'PY'
import plistlib, sys
from pathlib import Path

app = Path(sys.argv[1])
errors = []

def load(p):
    with p.open("rb") as f:
        return plistlib.load(f)

app_plist = load(app / "Info.plist")
if app_plist.get("CFBundleIdentifier") != "com.bayaan.app":
    errors.append(f"Bayaan.app CFBundleIdentifier expected com.bayaan.app, got {app_plist.get('CFBundleIdentifier')!r}")

try:
    build_num = int(str(app_plist.get("CFBundleVersion", "0")))
    if build_num <= 940:
        errors.append(f"Bayaan.app CFBundleVersion must be > 940 (got {build_num})")
except ValueError:
    errors.append(f"Bayaan.app non-numeric CFBundleVersion: {app_plist.get('CFBundleVersion')!r}")

schemes = []
for entry in app_plist.get("CFBundleURLTypes", []):
    schemes.extend(entry.get("CFBundleURLSchemes", []))
if schemes != ["bayaan"]:
    errors.append(f"Compiled Bayaan.app CFBundleURLSchemes expected ['bayaan'], got {schemes!r}")

if app_plist.get("AppGroupIdentifier") != "group.com.bayaan.app":
    errors.append(f"Compiled Bayaan.app AppGroupIdentifier mismatch: {app_plist.get('AppGroupIdentifier')!r}")
if app_plist.get("BayaanAppGroup") != "group.com.bayaan.app":
    errors.append(f"Compiled Bayaan.app BayaanAppGroup mismatch: {app_plist.get('BayaanAppGroup')!r}")

for forbidden in [
    "EXDevLauncher", "EXUpdatesURL", "EXUpdatesEnabled", "EXUpdatesRuntimeVersion",
    "RCTNewArchEnabled", "RCTMetroPort",
    "NSPhotoLibraryUsageDescription",
]:
    if forbidden in app_plist:
        errors.append(f"Compiled Bayaan.app Info.plist contains forbidden key: {forbidden}")
if not app_plist.get("NSPhotoLibraryAddUsageDescription"):
    errors.append("Compiled Bayaan.app Info.plist missing NSPhotoLibraryAddUsageDescription")

bonjour = app_plist.get("NSBonjourServices", [])
if any("expo" in str(s).lower() for s in bonjour):
    errors.append(f"Compiled Bayaan.app Info.plist contains Expo Bonjour service: {bonjour!r}")

user_activities = app_plist.get("NSUserActivityTypes", [])
if any("expo" in str(a).lower() for a in user_activities):
    errors.append(f"Compiled Bayaan.app Info.plist contains Expo NSUserActivityTypes entry: {user_activities!r}")

local_net_desc = app_plist.get("NSLocalNetworkUsageDescription")
if local_net_desc is not None and "expo" in str(local_net_desc).lower():
    errors.append(f"Compiled Bayaan.app Info.plist contains Expo NSLocalNetworkUsageDescription: {local_net_desc!r}")

widget_plist = load(app / "PlugIns/BayaanWidgets.appex/Info.plist")
if widget_plist.get("CFBundleIdentifier") != "com.bayaan.app.widget":
    errors.append(f"BayaanWidgets.appex CFBundleIdentifier mismatch: {widget_plist.get('CFBundleIdentifier')!r}")
if widget_plist.get("CFBundlePackageType") != "XPC!":
    errors.append(f"BayaanWidgets.appex CFBundlePackageType expected 'XPC!', got {widget_plist.get('CFBundlePackageType')!r}")
if widget_plist.get("BayaanAppGroup") != "group.com.bayaan.app":
    errors.append(f"BayaanWidgets.appex BayaanAppGroup mismatch: {widget_plist.get('BayaanAppGroup')!r}")

share_plist = load(app / "PlugIns/BayaanShareExtension.appex/Info.plist")
if share_plist.get("CFBundleIdentifier") != "com.bayaan.app.share-extension":
    errors.append(f"BayaanShareExtension.appex CFBundleIdentifier mismatch: {share_plist.get('CFBundleIdentifier')!r}")
if share_plist.get("CFBundlePackageType") != "XPC!":
    errors.append(f"BayaanShareExtension.appex CFBundlePackageType expected 'XPC!', got {share_plist.get('CFBundlePackageType')!r}")
if share_plist.get("AppGroupIdentifier") != "group.com.bayaan.app":
    errors.append(f"BayaanShareExtension.appex AppGroupIdentifier mismatch: {share_plist.get('AppGroupIdentifier')!r}")

if not (app / "PrivacyInfo.xcprivacy").is_file():
    errors.append("Bayaan.app missing PrivacyInfo.xcprivacy")
if not (app / "PlugIns/BayaanShareExtension.appex/PrivacyInfo.xcprivacy").is_file():
    errors.append("BayaanShareExtension.appex missing PrivacyInfo.xcprivacy")
if not (app / "PlugIns/BayaanWidgets.appex/PrivacyInfo.xcprivacy").is_file():
    errors.append("BayaanWidgets.appex missing PrivacyInfo.xcprivacy")

if errors:
    for e in errors:
        print(f"ERROR: {e}", file=sys.stderr)
    sys.exit(1)
PY
    then
      pass "Compiled Info.plist & PrivacyInfo.xcprivacy verified for all 3 bundles (com.bayaan.app, com.bayaan.app.widget [XPC!], com.bayaan.app.share-extension [XPC!])"
    else
      fail "Compiled Info.plist / PrivacyInfo validation failed for ${APP_PATH}"
    fi

    # 5b. otool -L Mach-O linkage audit across EVERY Mach-O binary in the bundle
    MACHO_BINARIES=()
    while IFS= read -r candidate; do
      if file -b "${candidate}" | grep -q "Mach-O"; then
        MACHO_BINARIES+=("${candidate}")
      fi
    done < <(find "${APP_PATH}" -type f -perm +111 -o -name "*.dylib" | sort -u)

    if [[ ${#MACHO_BINARIES[@]} -lt 3 ]]; then
      fail "Expected at least 3 Mach-O executables in ${APP_PATH}, found ${#MACHO_BINARIES[@]}"
    else
      pass "Discovered ${#MACHO_BINARIES[@]} Mach-O binary(ies) inside bundle"
    fi

    FORBIDDEN_OTOOL_REGEX='(React|RCT|Fabric|Metro|hermes|Expo|JavaScriptCore|Skia|RNSkia|Reanimated|Yoga|WebKit|Photos\.framework)'
    FORBIDDEN_STATIC_SYMBOL_REGEX='(RCTBridge|RCTRootView|RCTFabric|RCTCxxBridge|EXDevLauncher|EXUpdates|ExpoModules|facebook::react|facebook::hermes|YGNodeNew|YogaKit|SkCanvas|SkParagraph|RNReanimated|JSGlobalContextCreate|WKWebView|EXPO_PUBLIC_|PreviewBayaanEngine|-BayaanStartTab|-BayaanOpenURL|-BayaanTheme|PHPhotoLibrary)'

    for bin in "${MACHO_BINARIES[@]}"; do
      REL_BIN="${bin#${APP_PATH}/}"
      OTOOL_OUT="$(otool -L "${bin}")"
      BAD_LINKS="$(echo "${OTOOL_OUT}" | tail -n +2 | grep -Ei "${FORBIDDEN_OTOOL_REGEX}" || true)"
      if [[ -z "${BAD_LINKS}" ]]; then
        pass "otool -L CLEAN (0 RN/Expo/Hermes/Metro/Fabric/JS/Skia/WebKit/Photos linkage): ${REL_BIN}"
      else
        fail "Forbidden Mach-O linkage in ${REL_BIN}:"
        echo "${BAD_LINKS}" >&2
      fi

      BAD_NM="$(nm "${bin}" 2>/dev/null | grep -E -e "${FORBIDDEN_STATIC_SYMBOL_REGEX}" | head -n 20 || true)"
      if [[ -z "${BAD_NM}" ]]; then
        pass "nm static symbol scan CLEAN (0 RN/Expo/Hermes/Fabric/Yoga/Reanimated/Skia/JSC/WebKit/Preview/Debug-arg symbols): ${REL_BIN}"
      else
        fail "Forbidden static Mach-O symbols found via nm in ${REL_BIN}:"
        echo "${BAD_NM}" >&2
      fi

      BAD_STRINGS="$(strings - "${bin}" 2>/dev/null | grep -E -e "${FORBIDDEN_STATIC_SYMBOL_REGEX}" | head -n 20 || true)"
      if [[ -z "${BAD_STRINGS}" ]]; then
        pass "strings forensic scan CLEAN (0 RN/Expo/Hermes/Fabric/Yoga/Reanimated/Skia/JSC/WebKit/EXPO_PUBLIC_/Preview/Debug-arg/PHPhotoLibrary strings): ${REL_BIN}"
      else
        fail "Forbidden strings found in Mach-O binary ${REL_BIN}:"
        echo "${BAD_STRINGS}" >&2
      fi
    done

    # 5c. Bundle resource audit (zero .jsbundle, .hbc, .hermes, expo-*, node_modules, or app JS files)
    BAD_RESOURCES="$(
      find "${APP_PATH}" \( \
        -name "main.jsbundle" -o -name "*.jsbundle" -o -name "*.jsbundle.map" -o \
        -name "*.hbc" -o -name "*.hermes" -o \
        -name "expo-*" -o -name "Expo*" -o \
        -name "node_modules" -o -name "React*.bundle" -o -name "RCT*.bundle" -o \
        -name "hermes.framework" \
      \) -print | sort
    )"

    if [[ -z "${BAD_RESOURCES}" ]]; then
      pass "Zero main.jsbundle / .hbc / .hermes / expo-* / node_modules / RN resource bundles in ${APP_PATH}"
    else
      fail "Forbidden JS/RN/Expo bundle resources found in ${APP_PATH}:"
      echo "${BAD_RESOURCES}" >&2
    fi

    BUNDLE_JS_FILES="$(find "${APP_PATH}" -name "*.js" -print | sort)"
    EXPECTED_BUNDLE_JS="${APP_PATH}/PlugIns/BayaanShareExtension.appex/ShareExtensionPreprocessor.js"
    if [[ "${BUNDLE_JS_FILES}" == "${EXPECTED_BUNDLE_JS}" ]]; then
      pass "Only .js file in bundle is Safari PlugIns/BayaanShareExtension.appex/ShareExtensionPreprocessor.js"
    elif [[ -z "${BUNDLE_JS_FILES}" ]]; then
      fail "Expected ShareExtensionPreprocessor.js missing from BayaanShareExtension.appex"
    else
      fail "Unexpected .js files inside ${APP_PATH}:"
      echo "${BUNDLE_JS_FILES}" >&2
    fi

    # Every notice stage-ios-assets.sh requires must reach the bundle unchanged (`F-TL-06`)
    for req_license in \
      "GPL-3.0.txt" \
      "NPL-1.2.txt" \
      "NoorBayan-Quranic-MIT.txt" \
      "quran-asr-small-MIT.txt" \
      "quranic-arabic-corpus-notice.txt"; do
      bundled_license="${APP_PATH}/bayaan_data/licenses/${req_license}"
      if [[ ! -s "${bundled_license}" ]]; then
        fail "Missing required legal license in bundle: ${bundled_license}"
      elif cmp -s "${REPO_ROOT}/licenses/${req_license}" "${bundled_license}"; then
        pass "Bundled legal license matches the repository copy: bayaan_data/licenses/${req_license}"
      else
        fail "Bundled legal license differs from licenses/${req_license}: ${bundled_license}"
      fi
    done

    # 5d. Size telemetry
    TOTAL_APP_SIZE="$(du -sh "${APP_PATH}" | awk '{print $1}')"
    MAIN_BIN_SIZE="$(stat -f '%z' "${APP_PATH}/Bayaan" 2>/dev/null || echo 0)"
    WIDGET_BIN_SIZE="$(stat -f '%z' "${WIDGET_APPEX}/BayaanWidgets" 2>/dev/null || echo 0)"
    SHARE_BIN_SIZE="$(stat -f '%z' "${SHARE_APPEX}/BayaanShareExtension" 2>/dev/null || echo 0)"
    DATA_SIZE="$(du -sh "${APP_PATH}/bayaan_data" 2>/dev/null | awk '{print $1}' || echo 'N/A')"
    info "Bundle size summary: total=${TOTAL_APP_SIZE}, Bayaan=${MAIN_BIN_SIZE}B, BayaanWidgets=${WIDGET_BIN_SIZE}B, BayaanShareExtension=${SHARE_BIN_SIZE}B, bayaan_data=${DATA_SIZE}"
  done
fi

echo ""
echo "========================================================================"
echo " Audit Result: ${PASS_COUNT} passed, ${VIOLATIONS} violation(s)"
echo "========================================================================"

if [[ "${VIOLATIONS}" -ne 0 ]]; then
  exit 1
fi
exit 0
