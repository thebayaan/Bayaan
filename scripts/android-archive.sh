#!/bin/bash

# Android Release Archive Script
# Usage: ./scripts/android-archive.sh [--bundle] [--clean]
#
# Builds a signed Android Release APK (and optionally an AAB for the Play
# Store). Mirrors scripts/ios-archive.sh's self-sufficiency pattern so that
# a release build "just works" from a clean checkout without the caller
# having to remember to source .env.local or export SENTRY_ALLOW_FAILURE.
#
# Why this wrapper exists — `cd android && ./gradlew assembleRelease` fails
# twice on a bare invocation:
#   1. The Sentry source-map upload task (createBundleReleaseJsAndAssets_
#      SentryUpload_*) errors on any transient network failure unless
#      SENTRY_ALLOW_FAILURE=true is exported.
#   2. :app:packageRelease aborts with "SigningConfig 'release' is missing
#      required property 'storePassword'" — the keystore passwords
#      (QARIAH_UPLOAD_STORE_PASSWORD / _KEY_PASSWORD / _KEY_ALIAS) live in
#      .env.local (gitignored) and android/app/build.gradle's
#      signingConfigs.release reads them via System.getenv(...).
#      QARIAH_UPLOAD_STORE_FILE itself is a project property in
#      ~/.gradle/gradle.properties.
#
# The script also copies the widget fonts (scripts/sync-widget-fonts.js) before
# Gradle, and fails when the APK or the AAB lacks them (scripts/check-widget-fonts.mjs).
# It deletes the failed build. Git ignores the font copies, so a fresh checkout
# has none (Sprint 51). SKIP_WIDGET_FONT_CHECK=1 turns the check off (a WARNING).
#
# Before the build, it applies patches/ to node_modules (scripts/apply-patches.sh)
# and stops when a patch does not apply (TECH_DEBT #401).
#
# Branch-driven QF environment (mirrors scripts/ios-archive.sh):
#   - On `qariah-main` → QF production (EXPO_PUBLIC_QF_* sourced from
#     .env.local's QF_PROD_*). This is the build that represents the
#     shipping app.
#   - On any other branch / detached HEAD → QF prelive (the .env.local
#     default). Testers' data lives in QF's staging instance.
#   - `--prod` / `--prelive` override the auto-detection explicitly.
# NOTE: Android's applicationId is always `com.qariah.app` regardless of
# branch — there is no `.beta` bundle-id variant on Android (unlike iOS).
# Branch only switches the QF backend the JS bundle is baked against.
#
# Flags:
#   --bundle    also build the Play Store AAB (./gradlew bundleRelease)
#   --clean     run ./gradlew clean before the release build
#   --prod      force QF production env
#   --prelive   force QF prelive env
#   --lab       telemetry off: empty EXPO_PUBLIC_SENTRY_DSN and
#               EXPO_PUBLIC_POSTHOG_API_KEY, no Sentry source-map upload.
#               For a physical lab phone whose model real users also own
#               (the Samsung A10s, SM-A107F), so lab runs never count as
#               users (TECH_DEBT #222). The archive gets a "-lab" suffix.
#               A store candidate keeps its telemetry: lab-exclusion.mjs
#               drops SM-A107F by name for those runs (#854).
#               Not with --bundle or --upload: a store build keeps telemetry.
#
# Output:
#   APK → android/app/build/outputs/apk/release/app-release.apk
#   AAB → android/app/build/outputs/bundle/release/app-release.aab  (--bundle)

set -e
set -o pipefail

# CWD-independent anchor — resolve the repo root from this script's location
# so the script works whether invoked from the repo root, a subdir, or via
# an absolute path. Mirrors ios-archive.sh's SCRIPT_DIR pattern.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Refuse to run from a shell whose cwd is inside a DIFFERENT git checkout
# (2026-09-27). An Android AAB build for one worktree, started from the main
# checkout, derived the main checkout's commit count and wrote versionCode
# 2428 / versionName 3.2.2 where 2027 / 3.2.1 was correct. generate-version.js
# now runs git with `-C <its own repo>`, so the number no longer depends on
# cwd; this guard stops the operator confusion that caused the mix-up. A cwd
# outside any git checkout is allowed, because no other tree can be meant.
SCRIPT_REPO_TOP="$(git -C "$SCRIPT_DIR" rev-parse --show-toplevel 2>/dev/null || true)"
CWD_REPO_TOP="$(git rev-parse --show-toplevel 2>/dev/null || true)"
if [ -n "$CWD_REPO_TOP" ] && [ "$CWD_REPO_TOP" != "$SCRIPT_REPO_TOP" ]; then
    echo "FATAL: the shell is in a different checkout from this script." >&2
    echo "  cwd checkout:    $CWD_REPO_TOP" >&2
    echo "  script checkout: $SCRIPT_REPO_TOP" >&2
    echo "  Run it from the checkout you want to build:" >&2
    echo "    cd \"$SCRIPT_REPO_TOP\" && bash scripts/$(basename "${BASH_SOURCE[0]}") ..." >&2
    exit 1
fi

# Don't fail the build when Sentry source-map upload hits a transient
# network error (DNS, SSL_read, etc). Symbolication is best-effort; a
# flaky upload should not block a release build. Same guard as ios-archive.sh.
export SENTRY_ALLOW_FAILURE=true

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Parse arguments
BUNDLE=false
CLEAN=false
PROD_OVERRIDE=false
PRELIVE_OVERRIDE=false
LAB=false
UPLOAD_TRACK=""
for arg in "$@"; do
    case $arg in
        --bundle)
            BUNDLE=true
            ;;
        --clean)
            CLEAN=true
            ;;
        --prod)
            PROD_OVERRIDE=true
            ;;
        --prelive)
            PRELIVE_OVERRIDE=true
            ;;
        --lab)
            LAB=true
            ;;
        --upload=*)
            # Auto-invoke scripts/android-upload-play.sh after a successful
            # build. Implies --bundle (Play Console only accepts AABs).
            UPLOAD_TRACK="${arg#*=}"
            BUNDLE=true
            ;;
        *)
            echo -e "${RED}❌ Unknown argument: $arg${NC}"
            echo "Usage: ./scripts/android-archive.sh [--bundle] [--clean] [--prod|--prelive] [--lab] [--upload=<internal|alpha|beta>]"
            exit 1
            ;;
    esac
done

if [ -n "$UPLOAD_TRACK" ]; then
    case "$UPLOAD_TRACK" in
        internal|alpha|beta) ;;
        production)
            # The uploader refuses production without an explicit --status, and
            # this script cannot pass one. Refuse here, before a long build.
            echo -e "${RED}❌ --upload=production is not supported: a production upload needs an explicit rollout status.${NC}"
            echo -e "${RED}   Build against the production backend, then upload:${NC}"
            echo -e "${RED}   ./scripts/android-archive.sh --bundle --prod${NC}"
            echo -e "${RED}   ./scripts/android-upload-play.sh --track=production --status=draft${NC}"
            echo -e "${RED}   (or --status=inProgress --user-fraction=0.01 for a staged rollout).${NC}"
            echo -e "${RED}   Without --prod, a branch other than qariah-main builds against QF prelive.${NC}"
            exit 1
            ;;
        *)
            echo -e "${RED}❌ --upload track must be one of: internal | alpha | beta (got: $UPLOAD_TRACK)${NC}"
            exit 1
            ;;
    esac
fi

if [ "$PROD_OVERRIDE" = true ] && [ "$PRELIVE_OVERRIDE" = true ]; then
    echo -e "${RED}❌ --prod and --prelive are mutually exclusive.${NC}"
    exit 1
fi

if [ "$LAB" = true ] && [ "$BUNDLE" = true ]; then
    echo -e "${RED}❌ --lab builds a sideload APK only. A store build (--bundle / --upload) keeps telemetry.${NC}"
    exit 1
fi

# Branch-driven QF environment selection. qariah-main is the protected
# production branch — building from there bakes the JS bundle against QF
# production. Anywhere else → prelive. Explicit flags override.
CURRENT_BRANCH="$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || echo unknown)"
QF_PROD=false
if [ "$PROD_OVERRIDE" = true ]; then
    QF_PROD=true
    QF_REASON="explicit --prod override"
elif [ "$PRELIVE_OVERRIDE" = true ]; then
    QF_REASON="explicit --prelive override"
elif [ "$CURRENT_BRANCH" = "qariah-main" ]; then
    QF_PROD=true
    QF_REASON="auto-detect: on qariah-main → QF production"
else
    QF_REASON="auto-detect: branch '$CURRENT_BRANCH' is not qariah-main → QF prelive"
fi

echo -e "${YELLOW}🤖 Android Release Archive Script${NC}"
echo "===================================="
echo -e "  Branch:    ${GREEN}$CURRENT_BRANCH${NC}"

# Apply patches/ to node_modules before the build (TECH_DEBT #401). A
# node_modules from an older install can lack a new or changed patch, and the
# build then ships the old native code with no error. Stop when one fails.
echo -e "\n${YELLOW}🩹 Checking patches/ against node_modules...${NC}"
if ! bash "$SCRIPT_DIR/apply-patches.sh" "$REPO_ROOT"; then
    echo -e "${RED}❌ patch-package failed (see above). No build ran.${NC}"
    exit 1
fi

# Pin Java 21 — Gradle + AGP in this project require Java 21 (NOT 25).
# Mirrors package.json's "android" script. java_home -v 21 fails loudly
# if Java 21 is not installed, which is the correct behavior.
if JAVA_HOME_21="$(/usr/libexec/java_home -v 21 2>/dev/null)"; then
    export JAVA_HOME="$JAVA_HOME_21"
    export PATH="$JAVA_HOME/bin:$PATH"
    echo -e "  Java:      ${GREEN}$JAVA_HOME${NC}"
else
    echo -e "${RED}❌ Java 21 not found. Install it (e.g. 'brew install --cask temurin@21').${NC}"
    exit 1
fi

# Source .env.local so signingConfigs.release can read the keystore
# passwords via System.getenv(...). The `set -a` block exports every
# variable defined in the file for the duration of this process.
ENV_LOCAL="$REPO_ROOT/.env.local"
if [ -f "$ENV_LOCAL" ]; then
    set -a
    # shellcheck disable=SC1090
    source "$ENV_LOCAL"
    set +a
    echo -e "  Env:       ${GREEN}sourced .env.local${NC}"
else
    echo -e "${RED}❌ Missing $ENV_LOCAL — required for release keystore passwords.${NC}"
    echo -e "${RED}   Copy it from a sibling worktree or restore from your secrets store.${NC}"
    exit 1
fi

# Pre-flight: the release keystore must be reachable. QARIAH_UPLOAD_STORE_FILE
# is a project property in ~/.gradle/gradle.properties; if it's unset or the
# file is missing, build.gradle silently falls back to debug signing — which
# produces an APK that can't be uploaded to the Play Store. Fail loud instead.
GRADLE_PROPS="$HOME/.gradle/gradle.properties"
STORE_FILE="$(grep -E '^QARIAH_UPLOAD_STORE_FILE=' "$GRADLE_PROPS" 2>/dev/null | head -1 | cut -d= -f2-)"
if [ -z "$STORE_FILE" ]; then
    echo -e "${RED}❌ QARIAH_UPLOAD_STORE_FILE not set in $GRADLE_PROPS.${NC}"
    echo -e "${RED}   Release build would fall back to debug signing.${NC}"
    exit 1
fi
if [ ! -f "$STORE_FILE" ]; then
    echo -e "${RED}❌ Release keystore not found at: $STORE_FILE${NC}"
    exit 1
fi
echo -e "  Keystore:  ${GREEN}$STORE_FILE${NC}"

if [ -z "$QARIAH_UPLOAD_STORE_PASSWORD" ] || [ -z "$QARIAH_UPLOAD_KEY_PASSWORD" ]; then
    echo -e "${RED}❌ QARIAH_UPLOAD_STORE_PASSWORD / _KEY_PASSWORD not found in .env.local.${NC}"
    exit 1
fi

# QF environment switching. .env.local seeds the prelive client as the
# default; a prod build swaps in QF_PROD_* before the Gradle build so the
# release JS bundle (createBundleReleaseJsAndAssets) is baked against QF
# production. Metro reads EXPO_PUBLIC_* from this process's env at bundle
# time, so exporting before ./gradlew is enough — no .env.local rewrite.
if [ "$QF_PROD" = true ]; then
    if [ -n "$QF_PROD_CLIENT_ID" ] && [ -n "$QF_PROD_SECRET" ]; then
        export EXPO_PUBLIC_QF_ENV=production
        export EXPO_PUBLIC_QF_CLIENT_ID="$QF_PROD_CLIENT_ID"
        export EXPO_PUBLIC_QF_CLIENT_SECRET="$QF_PROD_SECRET"
        echo -e "  QF env:    ${GREEN}production${NC} (client ${EXPO_PUBLIC_QF_CLIENT_ID})"
        echo -e "             ${YELLOW}$QF_REASON${NC}"
    else
        echo -e "${RED}❌ Prod build requires QF_PROD_CLIENT_ID + QF_PROD_SECRET in .env.local.${NC}"
        exit 1
    fi
else
    echo -e "  QF env:    ${YELLOW}prelive${NC} (client ${EXPO_PUBLIC_QF_CLIENT_ID:-<unset>}) — staging data, not production"
    echo -e "             ${YELLOW}$QF_REASON${NC}"
fi

# Lab build: clear the telemetry keys AFTER .env.local is sourced, because
# `set -a; source` above overwrites any value the caller's shell set. Metro
# reads the empty values at bundle time, so Sentry and PostHog stay off.
if [ "$LAB" = true ]; then
    export EXPO_PUBLIC_SENTRY_DSN=
    export EXPO_PUBLIC_POSTHOG_API_KEY=
    export SENTRY_DISABLE_AUTO_UPLOAD=true
    # BuildConfig.QARIAH_LAB: the launch extra qariah_lab_nonblocking_splash
    # picks the splash arm (control/treatment) for an A/B in one build.
    # Without the extra, the build behaves as production.
    export ORG_GRADLE_PROJECT_qariahLab=true
    echo -e "  Telemetry: ${YELLOW}OFF (--lab)${NC} — no Sentry, no PostHog, no source-map upload; splash A/B extra on"
fi

# Assert version sync (app.config.js source-of-truth vs Info.plist +
# android/app/build.gradle) BEFORE the expensive build. --fix auto-patches
# the working tree on drift. Same step ios-archive.sh runs.
echo -e "\n${YELLOW}🔍 Verifying version sync (auto-fix on drift)...${NC}"
node "$SCRIPT_DIR/verify-version-sync.js" --fix || {
    echo -e "${RED}❌ Version sync patch failed — manual fix needed (see output above).${NC}"
    exit 1
}

# Bundled fallback catalog freshness. The app shows assets/data/catalog.json on
# a first launch with an empty cache; the ops console writes only the live R2
# catalog, so the bundle goes stale unless it is refreshed before a release.
# Warning only: an offline build still runs.
echo -e "\n${YELLOW}🔍 Checking the bundled catalog against the live catalog...${NC}"
if ! node "$SCRIPT_DIR/sync-bundled-catalog.mjs" --check; then
    echo -e "${YELLOW}⚠️  assets/data/catalog.json is not the live catalog, or the check could not run (see above).${NC}"
    echo -e "${YELLOW}   Before a release build: node scripts/sync-bundled-catalog.mjs --apply, then commit it.${NC}"
fi

# Ensure android/local.properties points at the Android SDK. Gradle needs
# this before any build; the file is gitignored, so fresh worktrees don't
# carry it. The bootstrap script is a no-op if the file already exists.
echo -e "\n${YELLOW}🔧 Ensuring android/local.properties...${NC}"
node "$SCRIPT_DIR/bootstrap-android-local-properties.js"
if [ ! -f "$REPO_ROOT/android/local.properties" ]; then
    echo -e "${RED}❌ android/local.properties still missing — set ANDROID_HOME and retry.${NC}"
    exit 1
fi

# Copy the widget fonts into the widget module (Sprint 51). Git ignores these
# copies, and only `npm run prebuild` made them before. A build without them
# has no Quran font in the Home Screen widgets (the builds 3490 and 3506).
echo -e "\n${YELLOW}🔤 Copying the widget fonts...${NC}"
node "$SCRIPT_DIR/sync-widget-fonts.js"

cd "$REPO_ROOT/android"

if [ "$CLEAN" = true ]; then
    echo -e "\n${YELLOW}🧹 Cleaning...${NC}"
    ./gradlew clean
fi

# Force the JS bundle to re-bake. Gradle up-to-date-checks the
# createBundleReleaseJsAndAssets task on JS *source files* only — it does
# NOT track EXPO_PUBLIC_* env vars. Without this, a QF-prod build can
# silently ship a stale prelive-baked bundle (or vice versa) left over
# from an earlier build, since the QF env switch above changes only env
# vars and not any file Gradle watches. Deleting the bundle output forces
# a fresh Metro bake against the QF env resolved above. Confirmed
# 2026-05-22 — a --prod build shipped a prelive-baked AAB without this.
echo -e "\n${YELLOW}♻️  Forcing JS bundle rebuild (QF env is not a Gradle input)...${NC}"
rm -rf app/build/generated/assets/react/release
rm -rf app/build/generated/sourcemaps/react/release

# Sprint 30 (B4) — trim the sideload APK to phone-only ABIs. The universal
# APK shipped all 4 ABIs (~128 MB of native libs); x86/x86_64 are emulator-only
# (~72 MB of pure dead weight on a sideload artifact). Real devices are
# arm64-v8a / armeabi-v7a. The Play AAB (bundleRelease below) is left untouched
# so Google still splits per-ABI for the store. Override with SIDELOAD_ARCHS.
SIDELOAD_ARCHS="${SIDELOAD_ARCHS:-armeabi-v7a,arm64-v8a}"
echo -e "\n${YELLOW}📦 Building Release APK (assembleRelease, ABIs=${SIDELOAD_ARCHS})...${NC}"
./gradlew assembleRelease -PreactNativeArchitectures="${SIDELOAD_ARCHS}"

APK_PATH="$REPO_ROOT/android/app/build/outputs/apk/release/app-release.apk"
if [ ! -f "$APK_PATH" ]; then
    echo -e "${RED}❌ Build succeeded but APK not found at $APK_PATH${NC}"
    exit 1
fi
echo -e "${GREEN}✅ Signed APK: $APK_PATH${NC}"

# Stop when the APK has no widget fonts. This runs before the durable archive
# copy and before the AAB build (Sprint 51). --root: this tree holds the widget
# module, so the APK must hold the widget assets too. The failed APK is deleted:
# android-upload-play.sh and a person who sideloads look at the default path.
if ! node "$SCRIPT_DIR/check-widget-fonts.mjs" --root "$REPO_ROOT" "$APK_PATH"; then
    rm -f "$APK_PATH"
    echo -e "${RED}❌ The APK has no widget fonts. Deleted $APK_PATH. Not archiving.${NC}"
    exit 1
fi

if [ "$BUNDLE" = true ]; then
    echo -e "\n${YELLOW}📦 Building Release AAB (bundleRelease)...${NC}"
    ./gradlew bundleRelease
    AAB_PATH="$REPO_ROOT/android/app/build/outputs/bundle/release/app-release.aab"
    if [ ! -f "$AAB_PATH" ]; then
        echo -e "${RED}❌ Bundle succeeded but AAB not found at $AAB_PATH${NC}"
        exit 1
    fi
    echo -e "${GREEN}✅ Signed AAB: $AAB_PATH${NC}"
    # Stop before the upload when the AAB has no widget fonts (Sprint 51). The
    # failed AAB is deleted, because a later run of only android-upload-play.sh
    # would take it from this default path.
    if ! node "$SCRIPT_DIR/check-widget-fonts.mjs" --root "$REPO_ROOT" "$AAB_PATH"; then
        rm -f "$AAB_PATH"
        echo -e "${RED}❌ The AAB has no widget fonts. Deleted $AAB_PATH. Not uploading.${NC}"
        exit 1
    fi
fi

# Sprint 34 (S34.4, TECH_DEBT #141) — durable archive of every release APK.
# The 2026-06-11 pre-B3 A/B was only possible because old APKs happened to
# survive in volatile /private/tmp; the 1305 diagnostic APK did NOT (it was
# purged), blocking the #139 tester repro. Copy each release APK to a stable,
# versioned location so a build is always recoverable for later A/B / tester /
# diagnostic use. Named versionName-versionCode-sha so a rebuild of the same
# commit overwrites rather than accumulates, and distinct commits at the same
# versionCode stay separable.
#
# The version pair is read from the BUILT APK, not from build.gradle. The
# comment here used to claim build.gradle was "what gradle actually baked";
# it isn't. build.gradle carries a committed literal that lags the number
# generate-version.js derives (`git rev-list --count HEAD` + VERSION_CODE_
# OFFSET), and a `BUILD_NUMBER=` override diverges from both. That produced
# `qariah-3.2.0-1705-5b7aead5.apk` containing versionCode 1716 — a filename
# matching neither the natural number (1717) nor the baked one. A misnamed
# archive is an upload hazard: these files are exactly what you reach for
# months later to sideload or promote, when nothing else remembers.
# aapt2 reads the binary manifest, so it cannot disagree with the artifact.
# Falls back to build.gradle only if aapt2 is unavailable.
# Non-fatal: a failed copy must never fail the build. Override dir with
# QARIAH_RELEASES_DIR.
RELEASES_DIR="${QARIAH_RELEASES_DIR:-$HOME/qariah-releases}"
ARCHIVE_AAPT2=$(ls "$HOME"/Library/Android/sdk/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
ARCHIVE_VN=""
ARCHIVE_VC=""
if [ -n "$ARCHIVE_AAPT2" ] && [ -x "$ARCHIVE_AAPT2" ]; then
    # NOT `aapt2 dump badging | head -1`. This script runs under `set -e -o
    # pipefail`, so head closing the pipe after one line kills aapt2 with
    # SIGPIPE, the pipeline reports 141, and the whole script dies AFTER the
    # APK and AAB are already built — a silent loss of the archive step with a
    # successful-looking build above it. Same trap as TECH_DEBT #27 (xcpretty).
    # Capture whole (badging is a few dozen lines) and match the single
    # `package:` line, so no early pipe close exists to trip over.
    ARCHIVE_BADGING=$("$ARCHIVE_AAPT2" dump badging "$APK_PATH" 2>/dev/null || true)
    ARCHIVE_VN=$(printf '%s\n' "$ARCHIVE_BADGING" | sed -nE "s/^package:.*versionName='([^']+)'.*/\1/p")
    ARCHIVE_VC=$(printf '%s\n' "$ARCHIVE_BADGING" | sed -nE "s/^package:.*versionCode='([0-9]+)'.*/\1/p")
fi
if [ -z "$ARCHIVE_VC" ]; then
    echo -e "${YELLOW}⚠ aapt2 unavailable — naming archive from build.gradle, which may lag the baked versionCode.${NC}"
    ARCHIVE_VN=$(grep -E '^[[:space:]]*versionName ' "$REPO_ROOT/android/app/build.gradle" | head -1 | sed -E 's/.*versionName "([^"]+)".*/\1/')
    ARCHIVE_VC=$(grep -E '^[[:space:]]*versionCode ' "$REPO_ROOT/android/app/build.gradle" | head -1 | sed -E 's/.*versionCode ([0-9]+).*/\1/')
fi
ARCHIVE_SHA=$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo nogit)
if mkdir -p "$RELEASES_DIR" 2>/dev/null; then
    ARCHIVE_SUFFIX=""
    [ "$LAB" = true ] && ARCHIVE_SUFFIX="-lab"
    ARCHIVED_APK="$RELEASES_DIR/qariah-${ARCHIVE_VN:-unknown}-${ARCHIVE_VC:-0}-${ARCHIVE_SHA}${ARCHIVE_SUFFIX}.apk"
    if cp "$APK_PATH" "$ARCHIVED_APK" 2>/dev/null; then
        echo -e "${GREEN}🗄  Durable archive: $ARCHIVED_APK${NC}"
    else
        echo -e "${YELLOW}⚠ Could not archive APK to $RELEASES_DIR (non-fatal).${NC}"
    fi
else
    echo -e "${YELLOW}⚠ Could not create $RELEASES_DIR (non-fatal).${NC}"
fi

echo -e "\n${GREEN}🎉 Build done!${NC}"
echo -e "  APK: $APK_PATH"
if [ "$BUNDLE" = true ]; then
    echo -e "  AAB: $AAB_PATH"
fi

# Auto-upload to Play Console if --upload=<track> was passed. Mirrors
# scripts/ios-archive.sh's --upload pattern; delegated to a dedicated
# script so the upload logic is testable + reusable in cron contexts.
if [ -n "$UPLOAD_TRACK" ]; then
    echo -e "\n${YELLOW}🚀 Auto-uploading to Play Console (track: $UPLOAD_TRACK)…${NC}"
    "$SCRIPT_DIR/android-upload-play.sh" --track="$UPLOAD_TRACK" "$AAB_PATH"
fi
