#!/bin/bash

# iOS Archive and Upload Script
# Usage: ./scripts/ios-archive.sh [--upload] [--beta]
#
# Auto-detects the iOS workspace + scheme by scanning `ios/*.xcworkspace`,
# rather than hardcoding the app name. Drop-in for forks that customize the
# appName via `expo prebuild --clean` — the script names the archive +
# IPA according to whatever workspace exists, no edits needed.
#
# Companion: ios/ExportOptions.example.plist — copy to ios/ExportOptions.plist
# (gitignored — it contains your team ID) and fill in your APPLE_TEAM_ID.
#
# Qariah extensions over upstream (Sprint 7 post-close):
#   - sources `.env.local` and passes App Store Connect API key auth flags to
#     xcodebuild so the CLI can regenerate provisioning profiles after cert
#     rotation without an active Xcode account session (TECH_DEBT #32).
#   - writes archive to `~/Library/Developer/Xcode/Archives/<date>/` so the
#     Xcode Organizer GUI sees it immediately (TECH_DEBT #33).
#   - asserts version sync (Info.plist + build.gradle vs app.config.ts) before
#     archiving (TECH_DEBT #25).
#
# Beta variant (--beta): archives under bundle ID `com.qariah.app.beta` (and
# `com.qariah.app.beta.share-extension` for the share target) so testers can
# install the TestFlight build alongside the App Store production app. The
# pbxproj is patched in-place before xcodebuild, then restored via a trap on
# EXIT — the working tree is left clean regardless of success or failure.
# See CONTRIBUTING-QARIAH.md → "Beta TestFlight build" for the one-time
# App Store Connect + provisioning portal setup.

set -e

# Force UTF-8 locale for CocoaPods. Ruby 3.3 + CocoaPods 1.16.x raise
# Encoding::CompatibilityError when LANG isn't a UTF-8 locale. Mirrors
# the same guard in package.json's "ios" script.
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

# Don't fail the archive when Sentry source-map upload hits a transient
# network error (DNS, SSL_read, etc). Symbolication is best-effort; a
# flaky upload should not block a release build.
export SENTRY_ALLOW_FAILURE=true

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# ── Auto-detect workspace + scheme ────────────────────────────────────────────
shopt -s nullglob
WORKSPACES=(ios/*.xcworkspace)
shopt -u nullglob
if [ ${#WORKSPACES[@]} -eq 0 ]; then
    echo -e "${RED}❌ No iOS workspace found. Run 'npx expo prebuild --platform ios' first.${NC}"
    exit 1
fi
if [ ${#WORKSPACES[@]} -gt 1 ]; then
    echo -e "${RED}❌ Multiple iOS workspaces found in ios/. Expected exactly one.${NC}"
    printf '   %s\n' "${WORKSPACES[@]}"
    exit 1
fi
WORKSPACE="${WORKSPACES[0]}"
APP_NAME="$(basename "$WORKSPACE" .xcworkspace)"
SCHEME="$APP_NAME"
CONFIGURATION="Release"

# Sprint 7 post-close (TECH_DEBT #33): write archive into Xcode's standard
# archives directory so the Organizer GUI sees it on the first try. Falls
# back to project-local `build/` if HOME isn't writable for some reason.
# Filename includes version + build for human-friendly Organizer rows.
EXPORT_PATH="build/export"
EXPORT_OPTIONS="ios/ExportOptions.plist"
IPA_PATH="${EXPORT_PATH}/${APP_NAME}.ipa"
# ARCHIVE_PATH set after VERSION/BUILD_NUMBER are read.
# EXPORT_OPTIONS overridden below when --beta is set.

# Parse arguments
UPLOAD=false
BETA=false
for arg in "$@"; do
    case $arg in
        --upload)
            UPLOAD=true
            shift
            ;;
        --beta)
            BETA=true
            shift
            ;;
    esac
done

# Beta-variant identity. Kept in lock-step with config/branding.js's
# bundleId.ios value (com.qariah.app) — appending `.beta` to it.
PROD_BUNDLE_ID="com.qariah.app"
PROD_SHARE_BUNDLE_ID="com.qariah.app.share-extension"
BETA_BUNDLE_ID="${PROD_BUNDLE_ID}.beta"
BETA_SHARE_BUNDLE_ID="${PROD_BUNDLE_ID}.beta.share-extension"

PBXPROJ="ios/Qariah.xcodeproj/project.pbxproj"
VARIANT_SUFFIX=""
if [ "$BETA" = true ]; then
    VARIANT_SUFFIX="beta-"
fi

# Sprint 7 post-close (TECH_DEBT #32): source `.env.local` so we can pass
# App Store Connect API key auth flags to xcodebuild. With these, the CLI
# can regenerate provisioning profiles via `-allowProvisioningUpdates`
# without needing an active Xcode account session — the Sprint 7 close
# session got stuck on "No Accounts" because the CLI couldn't see Xcode's
# account, and the workaround was a manual Organizer GUI upload.
if [ -f .env.local ]; then
    set -a
    # shellcheck disable=SC1091
    source .env.local
    set +a
fi

echo -e "${YELLOW}🔧 iOS Archive Script${NC}"
echo "========================"
echo -e "  Workspace: ${GREEN}$WORKSPACE${NC}"
echo -e "  Scheme:    ${GREEN}$SCHEME${NC}"
if [ "$BETA" = true ]; then
    EXPORT_OPTIONS="ios/ExportOptions.beta.plist"
    echo -e "  Variant:   ${YELLOW}BETA${NC} (bundle id: ${GREEN}$BETA_BUNDLE_ID${NC})"
    echo -e "  Export:    ${GREEN}$EXPORT_OPTIONS${NC}"
fi

# Get version + build number from package.json + generate-version.js
VERSION=$(node -p "require('./package.json').version")
BUILD_NUMBER=$(node -e "const j=JSON.parse(require('child_process').execFileSync('node',['$(dirname "$0")/generate-version.js'],{encoding:'utf8'}).match(/\{[\s\S]*?\}/)[0]);process.stdout.write(j.buildNumber)")
echo -e "  Version:   ${GREEN}$VERSION${NC}"
echo -e "  Build:     ${GREEN}$BUILD_NUMBER${NC}"

# TECH_DEBT #33: Xcode-standard archive location.
ARCHIVE_DATE="$(date +%Y-%m-%d)"
XCODE_ARCHIVES_ROOT="$HOME/Library/Developer/Xcode/Archives/$ARCHIVE_DATE"
if mkdir -p "$XCODE_ARCHIVES_ROOT" 2>/dev/null; then
    ARCHIVE_PATH="$XCODE_ARCHIVES_ROOT/${APP_NAME}-${VARIANT_SUFFIX}${VERSION}-${BUILD_NUMBER}.xcarchive"
    echo -e "  Archive:   ${GREEN}$ARCHIVE_PATH${NC} ${YELLOW}(visible in Xcode → Organizer)${NC}"
else
    ARCHIVE_PATH="build/${APP_NAME}-${VARIANT_SUFFIX%-}.xcarchive"
    echo -e "  Archive:   ${YELLOW}$ARCHIVE_PATH (Organizer fallback failed)${NC}"
fi
echo -e "  IPA:       ${GREEN}$IPA_PATH${NC}"

# TECH_DEBT #32: detect API key auth availability for xcodebuild.
ASC_API_KEY_PATH="$HOME/.appstoreconnect/private_keys/AuthKey_${APP_STORE_CONNECT_API_KEY_ID}.p8"
ASC_AUTH_ARGS=()
if [ -n "$APP_STORE_CONNECT_API_KEY_ID" ] && [ -n "$APP_STORE_CONNECT_ISSUER_ID" ] && [ -f "$ASC_API_KEY_PATH" ]; then
    ASC_AUTH_ARGS+=(
        -authenticationKeyID "$APP_STORE_CONNECT_API_KEY_ID"
        -authenticationKeyIssuerID "$APP_STORE_CONNECT_ISSUER_ID"
        -authenticationKeyPath "$ASC_API_KEY_PATH"
    )
    echo -e "  ASC auth:  ${GREEN}API key $APP_STORE_CONNECT_API_KEY_ID${NC} (CLI can auto-regen profiles)"
else
    echo -e "  ASC auth:  ${YELLOW}none — xcodebuild will rely on Xcode account session${NC}"
    echo -e "             ${YELLOW}If profiles need regenerating: open Xcode.app first.${NC}"
fi

# Pre-flight: ExportOptions.plist must exist (created by hand during sprint
# bootstrap; see planning/ for the team-id-aware template).
if [ ! -f "$EXPORT_OPTIONS" ]; then
    echo -e "${RED}❌ Missing $EXPORT_OPTIONS. Create it with method=app-store and your APPLE_TEAM_ID.${NC}"
    exit 1
fi

# QF environment switching by variant. .env.local seeds the prelive client as
# the default (so `npm run ios` and --beta archives talk to prelive); a
# non-beta archive swaps in QF_PROD_* to talk to production. Metro reads
# EXPO_PUBLIC_* at bundle time from this process's env, so exporting before
# xcodebuild is enough — no .env.local rewrite needed.
if [ "$BETA" != true ]; then
    if [ -n "$QF_PROD_CLIENT_ID" ] && [ -n "$QF_PROD_SECRET" ]; then
        export EXPO_PUBLIC_QF_ENV=production
        export EXPO_PUBLIC_QF_CLIENT_ID="$QF_PROD_CLIENT_ID"
        export EXPO_PUBLIC_QF_CLIENT_SECRET="$QF_PROD_SECRET"
        echo -e "  QF env:    ${GREEN}production${NC} (client ${EXPO_PUBLIC_QF_CLIENT_ID})"
    else
        echo -e "${RED}❌ Prod archive requires QF_PROD_CLIENT_ID + QF_PROD_SECRET in .env.local.${NC}"
        exit 1
    fi
else
    echo -e "  QF env:    ${YELLOW}prelive${NC} (client ${EXPO_PUBLIC_QF_CLIENT_ID:-<unset>}) — testers' data lives in QF's staging instance, not production"
fi

# Sprint 7 (TECH_DEBT #25): assert version sync between app.config.ts
# source-of-truth + iOS Info.plist + android/app/build.gradle BEFORE doing
# the expensive archive. Sprint 7 paid the version-drift tax twice.
#
# Sprint 9 (TECH_DEBT #39): a --fix path on verify-version-sync.js patches
# the working tree on drift; resolves the moving-target failure pattern
# from S8.6 (commit-then-archive bumps the build count).
#
# Sprint 21 absorbed upstream PR #251 review revisions: --fix is now
# opt-in via VERIFY_FIX=1 (no silent native-file mutation on every run),
# and --platform=ios scopes the check to iOS so Android-only build-number
# drift doesn't block iOS archives (release cadences differ).
# Standing rule still applies: archive BEFORE committing the resulting sync.
if [ "${VERIFY_FIX:-}" = "1" ] || [ "${VERIFY_FIX:-}" = "true" ]; then
    echo -e "\n${YELLOW}🔍 Verifying version sync (VERIFY_FIX=1 → auto-fix on drift)...${NC}"
    node "$(dirname "$0")/verify-version-sync.js" --platform=ios --fix || {
        echo -e "${RED}❌ Version sync patch failed — manual fix needed (see output above).${NC}"
        exit 1
    }
else
    echo -e "\n${YELLOW}🔍 Verifying version sync (check-only, iOS)...${NC}"
    node "$(dirname "$0")/verify-version-sync.js" --platform=ios || {
        echo -e "${RED}❌ Version drift detected. Review output above, then either:${NC}"
        echo -e "${RED}   - re-run with VERIFY_FIX=1 ${0} to auto-patch and archive in one shot, OR${NC}"
        echo -e "${RED}   - fix manually and re-run ${0}.${NC}"
        exit 1
    }
fi

# Sprint 14 (TECH_DEBT #28): if APPLE_TEAM_ID is set in env (sourced from
# .env.local above), pass DEVELOPMENT_TEAM as an xcodebuild build setting so
# the archive uses the env value regardless of what's currently committed
# in ios/*.xcodeproj/project.pbxproj. The pbxproj-baked TEAM_ID drifts after
# `expo prebuild` is re-run from a different machine + .env state. Earlier
# sprints (S5/S7) chased this with sed scripts; xcodebuild's CLI override is
# the proper seam.
TEAM_OVERRIDE_ARGS=()
if [ -n "$APPLE_TEAM_ID" ]; then
    TEAM_OVERRIDE_ARGS+=("DEVELOPMENT_TEAM=$APPLE_TEAM_ID")
    echo -e "${YELLOW}🔑 Forcing DEVELOPMENT_TEAM=$APPLE_TEAM_ID for archive + export${NC}"
fi

# Beta-variant: patch pbxproj to swap bundle IDs (app + share extension)
# before archive, with a trap to restore on exit. Working tree stays clean
# regardless of build outcome. The actual identity-switching live point;
# xcodebuild reads pbxproj-baked PRODUCT_BUNDLE_IDENTIFIER per target, and
# workspace-level build-setting overrides apply to all targets uniformly
# (which would collapse share-extension's ID into the parent's). In-place
# patch + restore is the only clean way to handle the two-target swap.
if [ "$BETA" = true ]; then
    if [ ! -f "$PBXPROJ" ]; then
        echo -e "${RED}❌ $PBXPROJ not found; cannot apply beta patch.${NC}"
        exit 1
    fi
    if ! grep -q "PRODUCT_BUNDLE_IDENTIFIER = $PROD_BUNDLE_ID;" "$PBXPROJ"; then
        echo -e "${RED}❌ pbxproj does not contain expected '$PROD_BUNDLE_ID' bundle id; aborting beta patch.${NC}"
        echo -e "${RED}   If you renamed the prod bundle id, update PROD_BUNDLE_ID at the top of this script.${NC}"
        exit 1
    fi
    # Sprint 20: visually distinguish the beta variant so testers can tell
    # the two side-by-side apps apart on the home screen.
    #   1. pbxproj bundle IDs (app + share extension)
    #   2. App icon (light/dark/tinted) → beta-banded variants
    #   3. CFBundleDisplayName → "Qariah Beta"
    ICON_DIR="ios/Qariah/Images.xcassets/AppIcon.appiconset"
    INFO_PLIST="ios/Qariah/Info.plist"
    ICON_LIGHT="$ICON_DIR/App-Icon-1024x1024@1x.png"
    ICON_DARK="$ICON_DIR/App-Icon-dark-1024x1024@1x.png"
    ICON_TINTED="$ICON_DIR/App-Icon-tinted-1024x1024@1x.png"

    # Take all backups upfront so the trap covers every artifact even if a
    # later patch step fails mid-stream.
    cp "$PBXPROJ" "$PBXPROJ.prod.bak"
    cp "$ICON_LIGHT" "$ICON_LIGHT.prod.bak"
    cp "$ICON_DARK" "$ICON_DARK.prod.bak"
    cp "$ICON_TINTED" "$ICON_TINTED.prod.bak"
    cp "$INFO_PLIST" "$INFO_PLIST.prod.bak"

    # shellcheck disable=SC2064
    trap "
        [ -f '$INFO_PLIST.prod.bak' ] && mv '$INFO_PLIST.prod.bak' '$INFO_PLIST'
        [ -f '$ICON_TINTED.prod.bak' ] && mv '$ICON_TINTED.prod.bak' '$ICON_TINTED'
        [ -f '$ICON_DARK.prod.bak' ] && mv '$ICON_DARK.prod.bak' '$ICON_DARK'
        [ -f '$ICON_LIGHT.prod.bak' ] && mv '$ICON_LIGHT.prod.bak' '$ICON_LIGHT'
        [ -f '$PBXPROJ.prod.bak' ] && mv '$PBXPROJ.prod.bak' '$PBXPROJ'
        echo -e '${YELLOW}🔁 Restored prod identity (pbxproj + Info.plist + icons).${NC}'
    " EXIT

    sed -i.tmp \
        -e "s|PRODUCT_BUNDLE_IDENTIFIER = ${PROD_BUNDLE_ID};|PRODUCT_BUNDLE_IDENTIFIER = ${BETA_BUNDLE_ID};|g" \
        -e "s|PRODUCT_BUNDLE_IDENTIFIER = \"${PROD_SHARE_BUNDLE_ID}\";|PRODUCT_BUNDLE_IDENTIFIER = \"${BETA_SHARE_BUNDLE_ID}\";|g" \
        "$PBXPROJ"
    rm -f "$PBXPROJ.tmp"
    echo -e "${YELLOW}🧬 Patched $PBXPROJ:${NC} ${PROD_BUNDLE_ID} → ${BETA_BUNDLE_ID} (+ share extension)"

    cp assets/branding/ios-light-beta.png "$ICON_LIGHT"
    cp assets/branding/ios-dark-beta.png "$ICON_DARK"
    cp assets/branding/ios-tinted-beta.png "$ICON_TINTED"
    echo -e "${YELLOW}🎨 Swapped AppIcon to beta-banded variant${NC}"

    /usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Qariah Beta' "$INFO_PLIST"
    echo -e "${YELLOW}🏷️  Patched CFBundleDisplayName -> Qariah Beta${NC}"
fi

# Clean build folder (export IPA only — archive lives in Xcode-standard location)
echo -e "\n${YELLOW}📁 Cleaning build/ (export only — archive is in Xcode Archives/)...${NC}"
rm -rf build/export
mkdir -p build/

# Run pod install
echo -e "\n${YELLOW}📦 Running pod install...${NC}"
cd ios && pod install && cd ..

# Archive
# `-allowProvisioningUpdates` lets xcodebuild refresh provisioning profiles for
# automatic signing on cold checkouts (Sprint 7 fix — Sprint 5 archive ran in a
# pre-warmed Xcode session that already had profiles cached).
# Sprint 7 post-close (TECH_DEBT #32): App Store Connect API key auth flags
# (`-authenticationKey*`) let the CLI auto-regenerate profiles when the
# previous Distribution cert has rotated, without requiring an Xcode account
# session.
echo -e "\n${YELLOW}📦 Archiving...${NC}"
ARCHIVE_CMD=(xcodebuild
    -workspace "$WORKSPACE"
    -scheme "$SCHEME"
    -configuration "$CONFIGURATION"
    -archivePath "$ARCHIVE_PATH"
    -destination "generic/platform=iOS"
    -allowProvisioningUpdates
    "${ASC_AUTH_ARGS[@]}"
    "${TEAM_OVERRIDE_ARGS[@]}"
    archive
)
# Sprint 14 (TECH_DEBT #27): only pipe through xcpretty if it's installed.
# Without this check, the SIGPIPE from a missing xcpretty triggers the
# `||` fallback and we ran the archive twice (~3 min wasted per cycle).
if command -v xcpretty >/dev/null 2>&1; then
    "${ARCHIVE_CMD[@]}" | xcpretty
else
    "${ARCHIVE_CMD[@]}"
fi

if [ ! -d "$ARCHIVE_PATH" ]; then
    echo -e "${RED}❌ Archive failed${NC}"
    exit 1
fi

echo -e "${GREEN}✅ Archive created at $ARCHIVE_PATH${NC}"

# Export
echo -e "\n${YELLOW}📤 Exporting IPA...${NC}"
EXPORT_CMD=(xcodebuild -exportArchive
    -archivePath "$ARCHIVE_PATH"
    -exportPath "$EXPORT_PATH"
    -exportOptionsPlist "$EXPORT_OPTIONS"
    -allowProvisioningUpdates
    "${ASC_AUTH_ARGS[@]}"
    "${TEAM_OVERRIDE_ARGS[@]}"
)
if command -v xcpretty >/dev/null 2>&1; then
    "${EXPORT_CMD[@]}" | xcpretty
else
    "${EXPORT_CMD[@]}"
fi

if [ ! -f "$IPA_PATH" ]; then
    echo -e "${RED}❌ Export failed (expected $IPA_PATH)${NC}"
    exit 1
fi

echo -e "${GREEN}✅ IPA exported to $IPA_PATH${NC}"

# Upload to App Store Connect (optional)
if [ "$UPLOAD" = true ]; then
    echo -e "\n${YELLOW}🚀 Uploading to App Store Connect...${NC}"
    if [ -n "$APP_STORE_CONNECT_API_KEY_ID" ] && [ -n "$APP_STORE_CONNECT_ISSUER_ID" ]; then
        xcrun altool --upload-app \
            --type ios \
            --file "$IPA_PATH" \
            --apiKey "$APP_STORE_CONNECT_API_KEY_ID" \
            --apiIssuer "$APP_STORE_CONNECT_ISSUER_ID"
    else
        echo -e "${YELLOW}⚠️  APP_STORE_CONNECT_API_KEY_ID / _ISSUER_ID not set in env.${NC}"
        echo -e "${YELLOW}   Manual upload options:${NC}"
        echo -e "${YELLOW}     • Transporter.app — drag $IPA_PATH onto its window${NC}"
        echo -e "${YELLOW}     • xcrun altool --upload-app --type ios --file $IPA_PATH \\${NC}"
        echo -e "${YELLOW}       --apiKey \$ID --apiIssuer \$ISSUER  (Apple ID API key)${NC}"
    fi
fi

echo -e "\n${GREEN}🎉 Done!${NC}"
echo -e "  Archive: $ARCHIVE_PATH"
echo -e "  IPA:     $IPA_PATH"
