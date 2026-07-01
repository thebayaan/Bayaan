#!/usr/bin/env bash
#
# eas-cloud.sh — run eas-cli from a Mac-less cloud environment.
#
# WHY THIS EXISTS: eas-cli's bundled config loader (this version) cannot read a
# TypeScript app.config.ts. The same workaround is proven in CI
# (.github/workflows/eas-update-preview.yml): compile app.config.ts → app.config.js
# with tsc, move the .ts aside so eas-cli falls back to the .js, run the command,
# then restore. This wrapper does that around any eas subcommand.
#
# USAGE:
#   # JS-only change → publish an OTA bundle to your branch (instant, no native build):
#   scripts/eas-cloud.sh update --branch "$(git branch --show-current)" --message "wip" --platform all
#
#   # Generate your own installable Android build (release-class = preview; dev-client = development):
#   scripts/eas-cloud.sh build --profile preview     --platform android
#   scripts/eas-cloud.sh build --profile development  --platform android
#
# REQUIRES (set as environment secrets in your Claude Cloud env):
#   EXPO_TOKEN                  scoped robot token (build + update on this project)
#   EXPO_PUBLIC_EAS_PROJECT_ID  9da1070a-0852-40df-ac56-6f97a1dce359  (also gates OTA on in app.config.ts)
#
# DO NOT use this to run: `submit`, `--profile production`, or `--platform ios`.
# Those are owner-only (store credentials + Apple signing). See CONTRIBUTING-CLAUDE-CLOUD.md.

set -euo pipefail

if [ "$#" -eq 0 ]; then
  echo "usage: scripts/eas-cloud.sh <eas-subcommand> [args...]" >&2
  echo "  e.g. scripts/eas-cloud.sh update --branch \"\$(git branch --show-current)\" --message wip --platform all" >&2
  exit 2
fi

# Guard rails — refuse the owner-only operations even if asked.
case "${1:-}" in
  submit)
    echo "eas-cloud: 'eas submit' is owner-only (store credentials). Open a PR and ask the owner." >&2
    exit 3
    ;;
esac
for arg in "$@"; do
  case "$arg" in
    production|--profile=production)
      echo "eas-cloud: the 'production' profile is owner-only. Use --profile preview or development." >&2
      exit 3
      ;;
  esac
done

restore() { [ -f app.config.ts.bak ] && mv -f app.config.ts.bak app.config.ts; rm -f app.config.js; }
trap restore EXIT

echo "eas-cloud: compiling app.config.ts → app.config.js for eas-cli…"
npx tsc app.config.ts \
  --module CommonJS \
  --moduleResolution Node \
  --target ES2020 \
  --esModuleInterop \
  --skipLibCheck \
  --resolveJsonModule \
  || true   # tsc may emit type errors; the .js emit is still produced.
test -f app.config.js || { echo "eas-cloud: app.config.js was not produced — aborting." >&2; exit 1; }
mv app.config.ts app.config.ts.bak

echo "eas-cloud: running → eas $*"
eas "$@"
