#!/usr/bin/env bash
# scripts/browserstack/run-maestro.sh
# Run the .maestro flow suite on a named device set via BrowserStack App Automate (Maestro).
# The same flows run locally with `maestro test .maestro/flows/...`.
#
# Usage:
#   scripts/browserstack/run-maestro.sh --set=smoke --app=bs://<hash>
#   scripts/browserstack/run-maestro.sh --set=regression            # uploads the latest ~/qariah-releases APK first
#
# Env: BROWSERSTACK_USERNAME, BROWSERSTACK_ACCESS_KEY
# Endpoints per https://www.browserstack.com/docs/app-automate/maestro  (verify on first use).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

SET="smoke"; APP_URL=""; SWEEP_TAG=""
for a in "$@"; do case "$a" in
  --set=*)  SET="${a#*=}" ;;
  --app=*)  APP_URL="${a#*=}" ;;
  --tag=*)  SWEEP_TAG="${a#*=}" ;;
  *) echo "unknown arg: $a" >&2; exit 2 ;;
esac; done
: "${BROWSERSTACK_USERNAME:?set BROWSERSTACK_USERNAME}"
: "${BROWSERSTACK_ACCESS_KEY:?set BROWSERSTACK_ACCESS_KEY}"
AUTH=(-u "$BROWSERSTACK_USERNAME:$BROWSERSTACK_ACCESS_KEY")
BASE="https://api-cloud.browserstack.com/app-automate/maestro/v2"
[ -n "$SWEEP_TAG" ] || SWEEP_TAG="$( [ "$SET" = smoke ] && echo smoke || echo regression )"

# 0. App: upload the latest release if not provided.
if [ -z "$APP_URL" ]; then
  APK="$(ls -1t ~/qariah-releases/*.apk 2>/dev/null | head -1)"
  [ -n "$APK" ] || { echo "❌ no --app and no APK in ~/qariah-releases" >&2; exit 2; }
  APP_URL="$(scripts/browserstack/upload-app.sh "$APK")"
fi

# 1. Zip the flow suite (Maestro App Automate takes a zip of the .maestro flows).
ZIP="/tmp/qariah-maestro-${SET}.zip"; rm -f "$ZIP"
( cd .maestro && zip -qr "$ZIP" config.yaml subflows flows )
echo "▶ test-suite zip: $ZIP" >&2

# 2. Upload the test suite → testSuite url.
SUITE_URL="$(curl -fsSL "${AUTH[@]}" -X POST "${BASE}/test-suite" -F "file=@${ZIP}" \
  | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.parse(s).test_suite_url||""))')"
[ -n "$SUITE_URL" ] || { echo "❌ test-suite upload failed" >&2; exit 1; }

# 3. Devices for this set (device-sets.json → flat ["os:device", ...]).
DEVICES="$(node -e '
  const s=require("./scripts/browserstack/device-sets.json")[process.argv[1]];
  console.log(JSON.stringify([...(s.android||[]),...(s.ios||[])]));' "$SET")"

# 4. Execute the build.
BUILD="$(curl -fsSL "${AUTH[@]}" -X POST "${BASE}/build" -H 'Content-Type: application/json' -d "{
  \"app\": \"${APP_URL}\",
  \"testSuite\": \"${SUITE_URL}\",
  \"devices\": ${DEVICES},
  \"includeTags\": [\"${SWEEP_TAG}\"],
  \"project\": \"qariah-regression\"
}")"
BUILD_ID="$(printf '%s' "$BUILD" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.parse(s).build_id||JSON.parse(s).buildId||""))')"
[ -n "$BUILD_ID" ] || { echo "❌ build start failed: $BUILD" >&2; exit 1; }
echo "▶ build $BUILD_ID — https://app-automate.browserstack.com/builds/$BUILD_ID" >&2

# 5. Poll until done.
while :; do
  ST="$(curl -fsSL "${AUTH[@]}" "${BASE}/builds/${BUILD_ID}" \
    | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>console.log(JSON.parse(s).status||""))')"
  echo "  status: $ST" >&2
  case "$ST" in passed) echo "✅ $SET PASS"; exit 0 ;; failed|error) echo "❌ $SET FAIL — see dashboard"; exit 1 ;; esac
  sleep 20
done
