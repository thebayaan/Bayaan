#!/bin/bash

# iOS Archive and Upload Script
# Usage: ./scripts/ios-archive.sh [--upload]
#
# Sprint 5 (Qariah v2): rewritten to auto-detect the iOS workspace + scheme
# rather than hardcoding `Bayaan`. The original Bayaan-named values broke
# every fork after `expo prebuild --clean` regenerated the native project
# under the fork's appName. Auto-detection scans `ios/*.xcworkspace`,
# matches the corresponding scheme inside `xcshareddata/xcschemes/`, and
# names the archive + IPA accordingly. Drop-in for forks that have a
# different appName (Qariah, etc.) — no edits needed.
# Upstream-able: yes; PR to Bayaan once it's been used in two sprints.

set -e

# Force UTF-8 locale for CocoaPods. Ruby 3.3 + CocoaPods 1.16.x raise
# Encoding::CompatibilityError when LANG isn't a UTF-8 locale. Mirrors
# the same guard in package.json's "ios" script.
export LANG=en_US.UTF-8
export LC_ALL=en_US.UTF-8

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
ARCHIVE_PATH="build/${APP_NAME}.xcarchive"
EXPORT_PATH="build/export"
EXPORT_OPTIONS="ios/ExportOptions.plist"
IPA_PATH="${EXPORT_PATH}/${APP_NAME}.ipa"

# Parse arguments
UPLOAD=false
for arg in "$@"; do
    case $arg in
        --upload)
            UPLOAD=true
            shift
            ;;
    esac
done

echo -e "${YELLOW}🔧 iOS Archive Script${NC}"
echo "========================"
echo -e "  Workspace: ${GREEN}$WORKSPACE${NC}"
echo -e "  Scheme:    ${GREEN}$SCHEME${NC}"
echo -e "  IPA:       ${GREEN}$IPA_PATH${NC}"

# Get version from package.json
VERSION=$(node -p "require('./package.json').version")
echo -e "  Version:   ${GREEN}$VERSION${NC}"

# Pre-flight: ExportOptions.plist must exist (created by hand during sprint
# bootstrap; see planning/ for the team-id-aware template).
if [ ! -f "$EXPORT_OPTIONS" ]; then
    echo -e "${RED}❌ Missing $EXPORT_OPTIONS. Create it with method=app-store and your APPLE_TEAM_ID.${NC}"
    exit 1
fi

# Sprint 7 (TECH_DEBT #25): assert version sync between app.config.ts source-of-
# truth + ios/Qariah/Info.plist + android/app/build.gradle BEFORE doing the
# expensive archive. Sprint 7 paid the version-drift tax twice; this prevents
# it from recurring.
echo -e "\n${YELLOW}🔍 Verifying version sync...${NC}"
node "$(dirname "$0")/verify-version-sync.js" || {
    echo -e "${RED}❌ Version mismatch — fix before archiving (see output above).${NC}"
    exit 1
}

# Clean build folder
echo -e "\n${YELLOW}📁 Cleaning build folder...${NC}"
rm -rf build/
mkdir -p build/

# Run pod install
echo -e "\n${YELLOW}📦 Running pod install...${NC}"
cd ios && pod install && cd ..

# Archive
# `-allowProvisioningUpdates` lets xcodebuild refresh provisioning profiles for
# automatic signing on cold checkouts (Sprint 7 fix — Sprint 5 archive ran in a
# pre-warmed Xcode session that already had profiles cached).
echo -e "\n${YELLOW}📦 Archiving...${NC}"
xcodebuild -workspace "$WORKSPACE" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -archivePath "$ARCHIVE_PATH" \
    -destination "generic/platform=iOS" \
    -allowProvisioningUpdates \
    archive \
    | xcpretty || xcodebuild -workspace "$WORKSPACE" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -archivePath "$ARCHIVE_PATH" \
    -destination "generic/platform=iOS" \
    -allowProvisioningUpdates \
    archive

if [ ! -d "$ARCHIVE_PATH" ]; then
    echo -e "${RED}❌ Archive failed${NC}"
    exit 1
fi

echo -e "${GREEN}✅ Archive created at $ARCHIVE_PATH${NC}"

# Export
echo -e "\n${YELLOW}📤 Exporting IPA...${NC}"
xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -allowProvisioningUpdates \
    | xcpretty || xcodebuild -exportArchive \
    -archivePath "$ARCHIVE_PATH" \
    -exportPath "$EXPORT_PATH" \
    -exportOptionsPlist "$EXPORT_OPTIONS" \
    -allowProvisioningUpdates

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
