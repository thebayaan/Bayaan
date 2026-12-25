#!/usr/bin/env bash
# Builds the app with the lab's switches. A file whose switches do not compile goes back to what it was.
set -uo pipefail
cd "$(dirname "$0")/../../ios"
for try in 1 2 3 4; do
  xcodebuild -project Bayaan.xcodeproj -scheme Bayaan -configuration Debug -sdk iphonesimulator \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath DerivedData ARCHS=arm64 ONLY_ACTIVE_ARCH=YES \
    CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO build >build.log 2>&1
  if grep -q 'BUILD SUCCEEDED' build.log; then
    echo "built at try $try"
    exit 0
  fi
  grep -E 'error:' build.log | sort -u | head -30
  files="$(grep -oE 'Sources/BayaanUI/[^:]+\.swift:[0-9]+:[0-9]+: error' build.log | sed 's|:.*||' | sort -u)"
  [[ -n "$files" ]] || exit 1
  echo "back to what it was: $files"
  while read -r file; do git checkout -- "$file" || exit 1; done <<<"$files"
done
exit 1
