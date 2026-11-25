#!/usr/bin/env bash
# Branding conformance (hard-rule #4): no hardcoded Bayaan brand strings.
#
# CI runs this script as a step of .github/workflows/qariah-checks.yml. Run it
# locally the same way, from anywhere in the checkout:
#
#   bash scripts/check-branding.sh
#
# Exit 0 = clean, 1 = a brand string was found. Three checks:
#   1. JS/TS: "Bayaan" or "thebayaan" in .ts/.tsx/.js/.jsx outside the
#      allowlists below (moved here from the workflow in Sprint 46).
#   1b. JS/TS: a brand file name with a user-visible extension, in any case
#      and with or without a separator (`bayaan-share.png`, `BAYAAN-share.png`,
#      `bayaanShare.png`), with the same allowlists (GitHub #731, TECH_DEBT #394).
#   2. Native: the word "Bayaan" in user-visible text in .swift/.kt/.xml/
#      .plist/.xcstrings/.strings under modules/ and targets/, and in the
#      string literals of the JS/TS paths that PASS_B_ALLOWED exempts
#      (scripts/check-native-branding.mjs).
set -euo pipefail

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
cd "$ROOT"

# Allowed in:
#   - branding config (canonical home)
#   - allowlisted file paths (markdown docs, package metadata, i18n keys, etc.)
#   - test files under scripts/__tests__/ — Sprint 23 (S23.1):
#     verify-version-sync.test.js uses upstream-canonical fixture
#     paths (ios/Bayaan/Info.plist, BayaanTests/, …) because the
#     function under test discovers ios/*/Info.plist by upstream
#     naming; keeping the upstream fixtures keeps the test mergeable.
#   - source-code COMMENT lines (// or /* … */ or *) — Sprint 6 (S6.2):
#     comments referencing "Bayaan" as a code identifier (`BayaanError`,
#     "upstream Bayaan convention", etc.) are legitimate; the comment
#     filter prevents false positives that tripped Sprint 4 + 5.
#   - the lines of a block comment that starts a line with /* or with the
#     JSX form {/* (scripts/lib/branding-comment-filter.awk). A JSX comment
#     has no * at the start of each line, so the line filter cannot see it.
#   - services/timestamps/TimestampFetchService.ts — Sprint 26 RFC-015:
#     after the RFC-015 adoption, the URL is read from
#     `branding.timestampCdnBase` (Qariah sets its own R2 base),
#     with the upstream CDN URL kept as an inline `??` fallback
#     to preserve byte-equivalent behavior when the field is
#     absent (Bayaan default). The single literal `thebayaan`
#     occurrence is that fallback string — deliberate per the
#     RFC-015 contract. File stays allowlisted so the fallback
#     can stay inline (the alternative — hoisting the fallback
#     into a comment-only constant — defeats the seam's intent
#     of mirroring upstream byte-for-byte until the upstream
#     code-PR merges, at which point this file becomes pure
#     upstream code with no Qariah delta).
#   - scripts/upload-adhkar-audio.ts — Sprint 40 (SDK-56 absorption):
#     inherited upstream ops script (uploads adhkar audio to Bayaan's
#     CDN). Qariah ships adhkar:false and never runs it; the
#     `cdn.thebayaan.com` literal is Bayaan's adhkar CDN, not a Qariah
#     brand string. Allowlisted like the other inherited scripts so the
#     upstream file stays mergeable (don't-delete-upstream-code rule).
#   - services/__tests__/updateCheck.test.ts (Sprint 55): the RFC-025 upstream test, carried
#     byte for byte; one test name says "Bayaan default". Remove this entry when upstream
#     renames it or the file leaves the tree.
ALLOWED='config/branding\.(ts|js|d\.ts)|DIVERGENCE_LEDGER\.md|TECH_DEBT\.md|planning/|docs/|README|CHANGELOG|LICENSE|CONTRIBUTING|CODE_OF_CONDUCT|GOVERNANCE|TRADEMARKS|THIRD_PARTY|SECURITY|package\.json|package-lock\.json|pnpm-lock\.yaml|\.github/PULL_REQUEST_TEMPLATE|\.github/ISSUE_TEMPLATE|\.github/workflows/branding-conformance\.yml|packages/bayaan-|data/availableTafaseer\.ts|data/reciterCollections\.ts|data/reciterData\.ts|data/changelog\.json|config/featureFlags\.ts|services/dataService\.ts|services/timestamps/TimestampFetchService\.ts|scripts/__tests__/|scripts/toggle-killswitch\.ts|scripts/generate-fallback-reciters\.ts|scripts/resize-splash-images\.js|scripts/generate-icons\.js|scripts/verify-catalog-urls\.ts|scripts/upload-adhkar-audio\.ts|components/share/shareCardConstants\.ts|app/\(tabs\)/\(d\.settings\)/credits\.tsx|services/__tests__/updateCheck\.test\.ts'

# Pass B (Sprint 46, story B4): the upstream CarPlay, Android Auto and widget
# code (Bayaan #334-#343) carries the upstream name in identifiers: module
# names (BayaanCar, BayaanWidgets), the widget kind BayaanNow, the Info.plist
# key BayaanAppGroup, file names. Each entry is anchored to its path, and the
# entries outside the module trees also name the allowed line. The native
# check below still reads the string literals of these JS/TS paths, so
# user-visible "Bayaan" text in them still fails.
PASS_B_ALLOWED=(
  # The upstream module trees, as packages/bayaan- above.
  '^\./modules/bayaan-'
  '^\./services/car/'
  '^\./services/widgets/'
  '^\./plugins/with(BayaanCar|AppShortcuts|BayaanWidgets|BayaanKeyboard)\.js:'
  '^\./plugins/__tests__/withBayaanWidgets\.test\.js:'
  '^\./targets/widgets/expo-target\.config\.js:'
  # The widget id BayaanNow (an identifier; the label comes from the plugin).
  "^\./config/nativeWidgets\.(js|d\.ts):[0-9]+:.*'BayaanNow'"
  '^\./config/__tests__/nativeWidgets\.test\.ts:'
  # The car and widget surah-artwork CDN default, until
  # branding.surahArtworkCdnBase is set (plan B3, "Artwork").
  "^\./utils/surahArtworkBase\.ts:[0-9]+:.*'https://cdn\.thebayaan\.com/assets/car/surah/'"
  '^\./utils/__tests__/surahArtworkBase\.test\.ts:'
  # app.config.js: the App Group Info.plist key and the plugin paths.
  "^\./app\.config\.js:[0-9]+:[[:space:]]*(BayaanAppGroup:|'\./plugins/with(BayaanCar|BayaanWidgets|BayaanKeyboard)\.js',)"
  # The mock of the BayaanCar native module (Sprint 46 boot test).
  '^\./services/__tests__/appBoot\.qariah\.characterization\.test\.ts:[0-9]+:[[:space:]]*BayaanCar: \{$'
  # Upstream's collection function getBayaanOriginalsReciters (an identifier;
  # the row title comes from i18n). Only its two upstream lines in
  # RecitersView pass (divergence batch C1, LSN-S5).
  '^\./components/RecitersView\.tsx:[0-9]+:[[:space:]]*getBayaanOriginalsReciters,$'
  '^\./components/RecitersView\.tsx:[0-9]+:[[:space:]]*\(\) => seededShuffle\(getBayaanOriginalsReciters\(10\), sessionSeed \+ 3\),$'
  # Pass C (Sprint 47): upstream's adhkar lock-screen suite mocks branding
  # with appName 'Bayaan' (a fixture value, never shown to a user). Kept
  # byte-identical to upstream.
  "^\./services/audio/__tests__/LockScreenService\.adhkar\.test\.ts:[0-9]+:.*'Bayaan'"
  # Pass D (Sprint 52): upstream's iPad keyboard module (BayaanKeyboard, an
  # identifier, as BayaanCar above) and the upstream suites that mock it or
  # that set Bayaan's own branding as a fixture. Kept byte-identical to upstream.
  '^\./services/keyboard/'
  '^\./plugins/__tests__/with(BayaanCar|BayaanKeyboard)\.test\.js:'
  '^\./components/keyboard/__tests__/ReaderKeyCommands\.test\.tsx:'
  '^\./components/tablet/__tests__/TabletSidebar\.test\.tsx:'
  '^\./components/settings/__tests__/settingsItems\.test\.ts:'
  '^\./utils/__tests__/(reviewUtils|audioFileUrl)\.test\.ts:'
  # The mock of the BayaanKeyboard native module in a Qariah sidebar test.
  '^\./components/tablet/__tests__/tabletSidebarLogo\.test\.tsx:[0-9]+:[[:space:]]*BayaanKeyboard: \{$'
  # Upstream's recitation suite (upstream 473a41cf0): a test name, not UI text.
  # Kept byte-identical to upstream.
  "^\\./services/recitation/__tests__/sessionRunner\\.test\\.ts:[0-9]+:.*it\\(\"pauses Bayaan's own audio"
  # The pattern of the test that fails when a UI string names the upstream app.
  '^\./i18n/__tests__/qariahNoUpstreamAppName\.test\.ts:[0-9]+:.*/\\bBayaan\\b/'
)
PASS_B="$(IFS='|'; echo "${PASS_B_ALLOWED[*]}")"

# Comment-line filter — drop lines whose first non-whitespace token is
# //, /*, *, or */. Anchored on `path:line:` prefix from `grep -n`.
COMMENT_LINE='^[^:]+:[0-9]+:[[:space:]]*(//|/\*|\*/|\*([[:space:]]|$))'

MATCHES=$(grep -rEn 'Bayaan|thebayaan' \
  --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=ios --exclude-dir=android \
  . 2>/dev/null | grep -vE "$ALLOWED" | grep -vE "$PASS_B" | grep -vE "$COMMENT_LINE" || true)
if [ -n "$MATCHES" ]; then
  MATCHES=$(printf '%s\n' "$MATCHES" | awk -f scripts/lib/branding-comment-filter.awk)
fi

STATUS=0
if [ -n "$MATCHES" ]; then
  echo "::error::Hardcoded Bayaan brand strings detected outside config/branding.ts."
  echo "Each match below must either be moved to config/branding.ts or have its file path added to the allowlist in scripts/check-branding.sh."
  echo "Comments are exempt — if your line is a // or /* … */ comment, prefix it accordingly."
  echo ""
  echo "$MATCHES"
  STATUS=1
else
  echo "✓ No hardcoded Bayaan brand strings found in source files."
fi

# GitHub #731: a lowercase brand file name (`bayaan-share.png`) is not the
# word "Bayaan", so the check above passed it, and the iOS share sheet showed
# "bayaan-share" as its title. This check fails a brand file name literal
# whose extension a user can see (an image, a document, a sound, an archive).
# The match is case-blind and the separator is optional (TECH_DEBT #394), so
# `bayaan-share.png`, `BAYAAN-share.png` and `bayaanShare.png` are all hits.
# A resource name (`bayaan_widgets.xml`) and an identifier are not hits. The
# same allowlists and comment filters apply.
FILE_NAME_MATCHES=$(grep -rEin 'bayaan[-_]?[a-z0-9_-]*\.(png|jpe?g|gif|webp|pdf|txt|csv|zip|mp3|m4a|wav)' \
  --include='*.ts' --include='*.tsx' --include='*.js' --include='*.jsx' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=ios --exclude-dir=android \
  . 2>/dev/null | grep -vE "$ALLOWED" | grep -vE "$PASS_B" | grep -vE "$COMMENT_LINE" || true)
if [ -n "$FILE_NAME_MATCHES" ]; then
  FILE_NAME_MATCHES=$(printf '%s\n' "$FILE_NAME_MATCHES" | awk -f scripts/lib/branding-comment-filter.awk)
fi
if [ -n "$FILE_NAME_MATCHES" ]; then
  echo "::error::A user-visible file name carries the upstream brand (GitHub #731)."
  echo "Read the file name from config/branding.js (for example branding.shareImageFileName), or add the path to the allowlist in scripts/check-branding.sh."
  echo ""
  echo "$FILE_NAME_MATCHES"
  STATUS=1
else
  echo "✓ No user-visible file name carries the upstream brand."
fi

# TECH_DEBT #286: the car and widget code is allowlisted above for the word
# "Bayaan", so a new `thebayaan` URL in it (a request to Bayaan's servers from
# a Qariah device) passed CI. This check reads every file type in those trees
# (JS/TS, Kotlin, Swift, XML, plist, JSON) and fails each `thebayaan` URL
# except the lines below. Tests and comment lines are exempt.
#   - the surah artwork default of the three upstream files. Qariah overrides
#     it with branding.surahArtworkCdnBase, which the JS snapshot sends to the
#     native code (utils/surahArtworkBase.ts, CarArtworkKeys.kt,
#     CarArtworkCache.swift).
#   - the `s.homepage` metadata line of an upstream podspec (no request).
URL_PATHS=(./modules ./targets ./services/car ./services/widgets ./services/keyboard ./plugins ./utils/surahArtworkBase.ts)
URL_ALLOWED=(
  "^\./utils/surahArtworkBase\.ts:[0-9]+:[[:space:]]*'https://cdn\.thebayaan\.com/assets/car/surah/';$"
  '^\./modules/bayaan-car/android/src/main/java/expo/modules/bayaancar/CarArtworkKeys\.kt:[0-9]+:[[:space:]]*const val DEFAULT_SURAH_BASE = "https://cdn\.thebayaan\.com/assets/car/surah/"$'
  '^\./modules/bayaan-car/ios/CarArtworkCache\.swift:[0-9]+:[[:space:]]*private static let defaultSurahBase = "https://cdn\.thebayaan\.com/assets/car/surah/"$'
  "^\./modules/[a-z-]+/ios/[A-Za-z]+\.podspec:[0-9]+:[[:space:]]*s\.homepage[[:space:]]*= 'https://thebayaan\.com'$"
)
URL_ALLOW="$(IFS='|'; echo "${URL_ALLOWED[*]}")"
URL_MATCHES=$(grep -rEn 'thebayaan\.(com|org|app)' \
  --exclude-dir=node_modules --exclude-dir=.git --exclude-dir=build \
  --exclude-dir=.gradle --exclude-dir=__tests__ \
  "${URL_PATHS[@]}" 2>/dev/null | grep -vE "$URL_ALLOW" | grep -vE "$COMMENT_LINE" || true)
if [ -n "$URL_MATCHES" ]; then
  echo "::error::A thebayaan URL in the car or widget code (TECH_DEBT #286)."
  echo "Read the URL from config/branding.js, or add the exact line to URL_ALLOWED in scripts/check-branding.sh."
  echo ""
  echo "$URL_MATCHES"
  STATUS=1
else
  echo "✓ No new thebayaan URL in the car and widget code."
fi

if ! node scripts/check-native-branding.mjs "$ROOT"; then
  echo "::error::User-visible Bayaan text in native or module code (scripts/check-native-branding.mjs)."
  STATUS=1
fi

exit "$STATUS"
