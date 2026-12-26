#!/usr/bin/env bash
# @ai-generated
# Temporary. Runs the upload walk of the store build several ways, to find what keeps Apple's file picker
# open. Needs the Debug build-for-testing of native/ci/ios-app. Every way changes one thing:
#   current     the app and tests as they are
#   plain-env   the tests start the app without OS_ACTIVITY_DT_MODE=NO
#   no-unseen   the app without the two lines that tell pages nobody sees to rest
#   old-app     the app and core of the last run that passed, with today's tests
set -uo pipefail
TMP="$1"
cd "$(dirname "$0")/.."
NATIVE="$(pwd)"
OLD_COMMIT=e4ac9ccfae5ac534282c04aea07e5493f588d95a
RELEASE=ios/DerivedData/Build/Products/Release-iphonesimulator/Bayaan.app
mkdir -p "$TMP/apps" "$TMP/screens"
SUMMARY="$TMP/screens/summary.txt"

release() { # <ios folder> <where to keep the app>
  (cd "$1" && xcodebuild -project Bayaan.xcodeproj -scheme Bayaan -configuration Release -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build >release-build.log 2>&1) || true
  if ! grep -q 'BUILD SUCCEEDED' "$1/release-build.log"; then
    grep -E 'error:' "$1/release-build.log" | sort -u | head -30
    return 1
  fi
  rm -rf "$2"
  ditto "$1/DerivedData/Build/Products/Release-iphonesimulator/Bayaan.app" "$2"
}

way() { # <name> <app> [plain environment: 1] [flows]
  local name="$1" app="$2" plain="${3:-}" flows="${4:-AppWalkListeningMoreUITests/testP_Uploads}" result answers
  [[ -d "$app" ]] || { echo "$name: not built" | tee -a "$SUMMARY"; return; }
  rm -rf "$RELEASE"
  mkdir -p "$(dirname "$RELEASE")"
  ditto "$app" "$RELEASE"
  if STORE_BUILD=1 TEST_RUNNER_BAYAAN_WALK_PLAIN_ENV="$plain" ./scripts/walk-ios.sh ios "$TMP/screens/$name" iPhone "$flows" \
    >"$TMP/screens/$name.txt" 2>&1; then result=passed; else result=failed; fi
  opened="$(grep -c 'BayaanPicker: made' "$TMP/screens/$name/picker.log" 2>/dev/null || true)"
  answers="$(grep -c 'BayaanPicker: picked' "$TMP/screens/$name/picker.log" 2>/dev/null || true)"
  echo "$name: $result, the picker was opened ${opened:-0} times and answered ${answers:-0} times" | tee -a "$SUMMARY"
  grep -E '^(passed|failed) ' "$TMP/screens/$name.txt" | cut -c1-200
  grep -h 'BayaanPicker' "$TMP/screens/$name/picker.log" 2>/dev/null | cut -c1-160 | tail -6
}

release ios "$TMP/apps/current.app"
way current "$TMP/apps/current.app"
way plain-env "$TMP/apps/current.app" 1

python3 -I - ios/Sources/BayaanUI/Screens/BayaanRootView.swift ios/Sources/BayaanUI/Screens/BayaanRootView+PlayerMorphSurface.swift <<'PY'
import sys
for path in sys.argv[1:]:
    lines = open(path, encoding="utf-8").read().split("\n")
    kept = [line for line in lines if ".environment(\\.bayaanPageIsUnseen," not in line]
    assert len(kept) == len(lines) - 1, path
    open(path, "w", encoding="utf-8").write("\n".join(kept))
PY
release ios "$TMP/apps/no-unseen.app" && way no-unseen "$TMP/apps/no-unseen.app"
git checkout -- ios/Sources

# The runner's disk is small, and the old app is built from nothing.
rm -rf "$NATIVE/target" ios/DerivedData/Build/Intermediates.noindex
df -h / | tail -1
git fetch --depth=1 origin "$OLD_COMMIT" && git worktree add "$TMP/old" "$OLD_COMMIT" &&
  cp ios/Sources/BayaanUI/Screens/BayaanUploadMetadataOptions.swift "$TMP/old/native/ios/Sources/BayaanUI/Screens/" &&
  (
    set -e
    cd "$TMP/old/native"
    ./scripts/sync-assets.sh >/dev/null
    ./scripts/stage-ios-assets.sh --profile phone >/dev/null
    python3 -I - ios/BayaanApp/Resources/bayaan_data/data/reciters-fallback.json <<'PY'
import json, sys
path = sys.argv[1]
reciters = json.load(open(path, encoding="utf-8"))
for name, rewayah in (("Mishary Alafasi", "Hafs"), ("Mahmoud Khalil Al-Hussary", "Warsh")):
    reciter = next(r for r in reciters if r["name"] == name)
    next(r for r in reciter["rewayat"] if r["name"].startswith(rewayah))["has_timestamps"] = True
json.dump(reciters, open(path, "w", encoding="utf-8"), ensure_ascii=False)
PY
    CARGO_BUILD_JOBS=3 ./scripts/build-xcframework.sh --simulator-only
    ./scripts/stage-ios-ort.sh || BAYAAN_ORT_XCFRAMEWORK="$NATIVE/$(cd "$NATIVE" && find ios -name onnxruntime.xcframework -type d | head -1)" \
      BAYAAN_ORT_SKIP_VERIFY=1 ./scripts/stage-ios-ort.sh
    (cd ios && xcodegen generate >/dev/null)
  ) && release "$TMP/old/native/ios" "$TMP/apps/old-app.app"
way old-app "$TMP/apps/old-app.app"
way current-again "$TMP/apps/current.app"

# When it passes alone, it needs what came before it in the job: the four walks of the store build.
if grep -q '^current: passed' "$SUMMARY"; then
  way earlier-walks "$TMP/apps/current.app" "" \
    AppWalkUITests/testA_FirstStartAndPlay,AppWalkUITests/testB_Bookmark,AppWalkUITests/testD_Search,AppWalkUITests/testH_Persistence
  way after-them "$TMP/apps/current.app"
fi

echo "----- summary"
cat "$SUMMARY"
