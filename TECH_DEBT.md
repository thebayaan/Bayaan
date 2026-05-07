# Qariah v2 — Tech Debt Register

**Single source of truth for tech debt across the qariah-v2 fork.** Updated in every post-sprint retro (close-out workflow step #8). Companion to `DIVERGENCE_LEDGER.md`: the ledger tracks fork-divergence; this file tracks debt — bugs, latent risk, refactors due, governance gaps, and process friction. Cross-referenced by row.

Status legend:
- **OPEN** — known issue, not yet scheduled
- **PLANNED** — scheduled for a specific upcoming sprint
- **IN PROGRESS** — actively worked
- **REPORTED** — filed upstream / with vendor; resolution depends on them
- **RESOLVED** — fixed or formally accepted (with disposition)

---

## High-priority

| # | Item | Source | Cost-of-delay | Status | Notes |
|---|---|---|---|---|---|
| 1 | Branding-conformance lint trips on `Bayaan` in comments | S4 + S5 retros | Trips on every sprint that adds comments touching upstream concepts (~1 fix-up per sprint) | **RESOLVED Sprint 6 (S6.2)** | `.github/workflows/branding-conformance.yml` now drops `//`, `/*`, `*`, `*/` lines. CLAUDE.md standing rule struck through. |
| 2 | `TECH_DEBT.md` doesn't exist | This file's pre-history | Caused confusion on every close-out (CLAUDE.md step #8 referenced a missing doc) | **RESOLVED Sprint 6 (S6.3)** | This file. |
| 3 | `tsx` vs `ts-node` mismatch between `package.json` (uses `ts-node`) and HANDOFF/docstrings (say `npx tsx`) | S3 retro | Cosmetic; runtime works via `npx` auto-install. Mild contributor friction. | **RESOLVED Sprint 6 (S6.4)** | Standardized on `tsx`. |
| 4 | AWS SDK timeouts unset on R2 client construction | S3 retro | Latent risk; only bites on big migrations. Sprint 5's 14 GB backfill ran clean at defaults. | **RESOLVED Sprint 6 (S6.5)** | Inline `requestTimeout: 60000, connectionTimeout: 30000` at all 3 sites. |
| 5 | iOS Keychain entries persist across app uninstall | S5 ledger row | Bites on auth scope changes (one-time per change). Easy to forget. | OPEN | Workaround documented as standing rule (bump `qariah.auth.v2.*` SecureStore key prefix on scope widening). Codify as release-checklist item in a future sprint. |
| 25 | 3-way version drift between `app.config.ts`, `Info.plist`, `android/app/build.gradle` | Sprint 7 hit `2.2.0` Apple rejection on first upload | Apple rejects builds with stale CFBundleShortVersionString; need an extra archive cycle to discover. ~15 min of build time per recurrence. | **RESOLVED Sprint 7 post-close (commit `f28bbcc`)** | `scripts/verify-version-sync.js` parses `generate-version.js` output + `Info.plist` + `build.gradle` and asserts all 3 agree. Wired as the FIRST step in `scripts/ios-archive.sh` (before `pod install`). Suggests sed fix-ups on mismatch. |
| 26 | Android device boot-gate verification deferred 3 consecutive sprints (S5, S6, S7) | Sprint 7 retro | Real-device launch path could regress without being caught at sprint close. Each deferral compounds risk. | **RESOLVED Sprint 7 post-close** | User booted `qariah_pixel_7` emulator, ran `npm run android` past splash, navigated to reciter profile, visually confirmed R2 photos render. (This also surfaced TECH_DEBT row #31 below — the ReciterImage `imageUrl` prop bug.) |
| 31 | `components/ReciterImage.tsx` declared `imageUrl?: string` prop but never destructured / used it; every reciter card silently fell through to bundled-headshot lookup or generic `ProfileIcon`, never showing the catalog `image_url` (R2 photo URL) | Sprint 7 post-close debug session | Sprint 6's R2 photo migration was invisible end-to-end: TestFlight 812 shipped with all 63 reciters showing legacy bundled headshots or generic icons. Latent for the entire S6→S7 window. | **RESOLVED Sprint 7 post-close (commit `830150f`)** | Component now destructures `imageUrl`; computes `imageSource = imageUrl ? {uri: imageUrl} : (localImageSource ?? null)`; uses `recyclingKey={imageUrl \|\| formattedName}` for cache invalidation. Bug confirmed in upstream Bayaan too (call sites pass `image_url`, component drops it) — upstream PR **[thebayaan/Bayaan#244](https://github.com/thebayaan/Bayaan/pull/244)**. |
| 32 | iOS Apple Distribution cert can rotate between machines silently; provisioning profiles bind to a specific cert and break when that cert is no longer in keychain | Sprint 7 post-close (build 815 upload) | Cold-checkout iOS archive cycles fail at export with "No signing certificate found" or "profile doesn't include certificate". Without API-key auth, resolution requires Xcode GUI session for keychain auth + profile regeneration — CLI `-allowProvisioningUpdates` alone insufficient when account session isn't active. ~15 min recovery per occurrence. | **RESOLVED Sprint 7 post-close** | `scripts/ios-archive.sh` now sources `.env.local` and passes `-authenticationKeyID` / `-authenticationKeyIssuerID` / `-authenticationKeyPath` to xcodebuild on both archive + export when `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID` are set and `~/.appstoreconnect/private_keys/AuthKey_<KEY>.p8` exists. With API-key auth, `-allowProvisioningUpdates` can regenerate provisioning profiles automatically — no Xcode account session required. Falls back gracefully to "open Xcode.app first" path if env vars / .p8 are missing. |
| 33 | `scripts/ios-archive.sh` writes archive to `build/Qariah.xcarchive` (project-local) instead of `~/Library/Developer/Xcode/Archives/<date>/`, so Xcode Organizer doesn't see it | Sprint 7 post-close | When CLI export fails, falling back to Xcode Organizer GUI requires a manual copy of the .xcarchive into Xcode's standard location. ~30 sec per recovery occurrence; cosmetic but annoying. | **RESOLVED Sprint 7 post-close** | Archive now writes to `~/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/${APP_NAME}-${VERSION}-${BUILD}.xcarchive`. Visible in Organizer immediately. Filename includes version + build number so multiple archives in one day are distinguishable. Falls back to project-local `build/` only if HOME isn't writable. |
| 35 | `react/no-unused-prop-types` ESLint rule surfaces ~236 inherited findings — declared-but-unused TS interface props across icon components (`filled`), FlatList renderItem children (`item`, `index`), section components (`section`), nav components (`routeKey`), etc. Each is a potential silent-bug like TECH_DEBT #31 (the ReciterImage `imageUrl` drop). | Sprint 8 (S8.5) audit | Latent silent-bug class. Each finding is either (a) an actual bug where the prop should be used, or (b) a benign over-typing where the prop should be removed from the interface. ~5-10 hours of triage. | **OPEN — Sprint 9+ triage** | Rule landed at `'warn'` in Sprint 8 (`.eslintrc.cjs` commit pending) so CI remains non-blocking; flip to `'error'` once each finding is triaged. Useful audit tactic: dedupe by interface name first (e.g., all icon components share `filled` — fix once at the base interface), then handle outliers. |
| 34 | Apple Connect "Upload Symbols Failed" warnings for `React.framework`, `ReactNativeDependencies.framework`, `hermesvm.framework` | Sprint 7 post-close (build 815 upload) | Crash reports inside RN runtime / Hermes VM internals show raw memory addresses instead of symbols. Estimated ~5% of crash volume (most crashes happen in JS or the app's own native code — those still symbolicate). Sentry source-map upload covers the JS layer separately. | **OPEN — deferred with rationale (no clean fix)** | Investigation findings: (a) `ios/Pods/React-Core-prebuilt/React.xcframework` ships only the framework binary — no sibling `.dSYM` directory. Same for `ReactNativeDependencies.xcframework` and `hermesvm.xcframework`. (b) `node_modules/react-native/sdks/hermes-engine/hermes-utils.rb` downloads either a `:debug` or `:release` tarball from upstream RN; neither is "release-with-separate-dSYMs" — they're full builds with different symbol levels baked in. (c) RN 0.83's prebuilt-frameworks distribution does not publish standalone dSYM artifacts. Escape hatches: set `RCT_USE_PREBUILT_RNCORE=0` to build RN from source (slow — adds ~5-10 min per archive), or build Hermes from source via the Hermes podspec source override. Both costly. **Decision: accept the warnings and the ~5% native-crash-symbolication blind spot until we observe an unreadable RN-internal crash in production.** Sentry covers the JS layer; app-native dSYMs upload correctly. Re-evaluate if RN ships dSYM artifacts in a future release or if we hit an unreadable native crash. |
| 27 | iOS xcpretty pipe + xcodebuild interaction wastes ~3 min per archive | Sprint 7 close | First-attempt xcodebuild gets SIGPIPE'd because xcpretty isn't installed → fallback runs raw xcodebuild → both run, second one is the real build. | OPEN — install xcpretty system-wide OR rewrite `scripts/ios-archive.sh` `||` chain to `command -v xcpretty`-check first | ~3 min per archive cycle saved when fixed. Trivial scope. |
| 28 | iOS team ID drift in `pbxproj` after env updates | Sprint 7 — Sprint 5 placeholder `S4W5Q2L53W` was hardcoded in 5 sites despite real team in `.env.local` | Builds fail on cold checkouts after env-var rotation. Same root cause as #25 (committed native files vs source-of-truth in env/config). | OPEN — automate via `withIOSTeam.js` config plugin (already exists; needs to run on every archive, not just prebuild) | Or: pre-archive sed-script that replaces hardcoded team ID with current `.env.local` value. |
| 29 | F deferred indefinitely until v1 keystore handoff resolved | Sprint 7 retro | Can't push to Play Store internal track without resolving v1 patch capability. AAB sits on disk waiting. | OPEN — needs network handoff with v1 developer | Engineering side complete: AAB built + signed; Play Console reset request guide ready at `planning/play-console-upload-key-reset.md`. |
| 30 | Phone screenshots not generated for store listings | Sprint 7 H | Apple + Google require min 2 phone screenshots per device size. Without them, can't push past "draft" in either store console. | OPEN — separate session with running iOS sim + Android emu | ~30-60 min: boot sim, navigate app, capture 2-3 screens per device size, stitch together. |

## Multi-tenant refactors due upstream

These are divergence-ledger rows we owe Bayaan as PRs (or that became drop-in-replaceable once Bayaan landed equivalent functionality).

| # | Ledger row | Status | Sprint 6 action |
|---|---|---|---|
| 6 | `.gitignore` multi-tenant — distinguish project-versioned `.claude/skills/` from machine-local Claude state | Local-only (S0) | OPEN — package as a small upstream PR in a future sprint. |
| 7 | `app.config.ts` reading from `config/branding` | **MERGED upstream as RFC-007 (PR #235)** | Pre-S6 sync (`6875df2`) absorbed Bayaan's new flat `Branding` interface; Qariah's `app.config.ts` now consumes the upstream shape directly. **No further cleanup needed** — the planned `qariah/post-rfc-007-cleanup` branch is empty because the pre-S6 merge already aligned every field name with what PR #237 will land. When #237 merges, the weekly upstream-sync will fast-forward our 3 affected files (`utils/shareUtils.ts`, `services/emailService.ts`, `app/(tabs)/(d.settings)/index.tsx`) — they're already identical line-for-line. |
| 8 | `assets/branding/` directory pattern | Local-only (S0) | OPEN — defer to a future sprint; not blocking. |
| 9 | `config/featureFlags.ts` multi-tenant feature gate layer | **MERGED upstream as RFC-007** | Same as #7 — Bayaan now ships `featureFlags as const` + `keyof typeof` + `isFeatureEnabled` reader. Qariah extends with extra fork-only keys (qfAuth, qfUserStateSync, ayahFollowAlong). |
| 10 | `services/dataService.ts` pluggable catalog-source path | **PARTIAL UPSTREAM** | Bayaan landed `data/defaultCatalogProvider.ts` + `types/CatalogProvider.ts` via RFC-007 fix `c665e1d`. Qariah's `services/dataService.ts` could migrate to consume the provider pattern in a future sprint; currently keeps its own `branding.catalog.liveUrl` extension. |
| 11 | Branding-string refactor (~133 inherited UI strings now reading from `config/branding`) | **Already aligned with PR #237** (pre-S6 sync) | Pre-S6 merge migrated all 6 Qariah consumer call sites to upstream's flat field names. PR #237 (`refactor: migrate hardcoded brand strings to config/branding`) is awaiting upstream review. When it merges, our weekly upstream-sync absorbs it as a clean fast-forward — no Qariah-side cleanup PR needed. |
| 12 | `package.json` `prebuild` LANG prefix + `bootstrap-android-local-properties.js` postinstall | **Upstream PR drafted Sprint 6 (S6.6)** | [thebayaan/Bayaan#239](https://github.com/thebayaan/Bayaan/pull/239) — `chore: UTF-8-safe prebuild + auto-bootstrap android/local.properties`. Combines #12 + #13. Awaiting upstream review. |
| 13 | `scripts/bootstrap-android-local-properties.js` (60 LOC, generic) | (folded into #12's PR #239) | — |
| 14 | `scripts/wait-for-app-launch.sh` (Android boot-gate auto-detect) | **Upstream PR drafted Sprint 6 (S6.6)** | [thebayaan/Bayaan#240](https://github.com/thebayaan/Bayaan/pull/240) — `chore: add Android boot-gate auto-detect script`. Awaiting upstream review. |
| 15 | `scripts/migrate-v3-to-r2.ts:transcodeToMp3()` pipe → temp-file fix | Local-only (S5) | OPEN — Bayaan doesn't use this script. Convert the `spawnSync({input})` deadlock pattern into a doc note in Bayaan's CONTRIBUTING.md as a standing-rule callout (deferred). |
| 16 | `scripts/ios-archive.sh` + `ExportOptions.example.plist` | **Upstream PR drafted Sprint 6 (S6.6)** | [thebayaan/Bayaan#241](https://github.com/thebayaan/Bayaan/pull/241) — `chore: fork-agnostic ios-archive.sh + ExportOptions.example.plist template`. Awaiting upstream review. |

## Inherited bugs / latent risk

| # | Item | Source | Status |
|---|---|---|---|
| 17 | `expo-dev-client` intercepts `com.qariah.app:/quranoauth2redirect` OAuth callbacks on Android (DevLauncherActivity NPE on `Set.addAll(null)`) | S5 retro | **RESOLVED Sprint 6 (S6.7)** — obviated by Sprint 5 Option A (no auth UI). Will revisit if Option C reintroduces sign-in. Upstream issue filed at `thebayaan/Bayaan` for visibility. |
| 18 | api-v3 leaks each reciter's `qf_access_token` in `GET /reciters` response | S2 retro | **REPORTED Sprint 6 (S6.7)** to Quran Foundation api-v3 maintainer. **Runtime not affected** — the app fetches catalog from R2 (`new.qariah-storage.xyz/catalog/catalog-v1.json`) at runtime; api-v3 is only the SOURCE for `scripts/generate-catalog.mjs`. Long-term decoupling: replace api-v3 regen with admin tooling once we have it. |
| 19 | Two pre-existing `app.config.ts` Expo type quirks (`teamId`, `screenOrientation`) | S0 retro | **RESOLVED Sprint 6 (S6.7)** — `// @ts-expect-error` with link to Expo upstream issue. |
| 20 | Project-wide audit for other `spawnSync({input})` anti-pattern usages | S5 retro | **RESOLVED Sprint 6 (S6.7)** — single offender at `scripts/migrate-v3-to-r2.ts` already remediated in Sprint 5. No other call sites. |

## Process / workflow debt

| # | Item | Source | Status |
|---|---|---|---|
| 21 | No automated nightly build — every sprint close re-discovers any inherited regression at sprint-close time | implicit | OPEN — low-priority for the dev cadence; revisit when CI minutes budget grows. |
| 22 | No external-tester invite list in any planning doc | S5 retro | OPEN — Sprint 6 deferred external TestFlight per scope. Captured as Sprint 7 candidate in HANDOFF. |
| 23 | `HANDOFF.md` was 140 lines and growing every sprint; would be unreadable by Sprint 10 | implicit | **RESOLVED Sprint 6 (S6.8)** — rotated per-sprint. `HANDOFF.md` is now a short pointer + bootstrap commands; full Sprint-N body lives in `planning/handoffs/handoff-sprint-{N}.md`. |
| 24 | Memory `project_sprint_state.md` was ~127 lines, accumulating per-sprint sections | implicit | **RESOLVED Sprint 6 (S6.8)** — completed-sprint sections moved to `project_sprint_state_archive.md`; main file keeps active + most-recent + one-line list. |

---

## Adding rows

When a sprint surfaces new debt:

1. Add a row to the appropriate section with `OPEN` status.
2. Cross-reference the divergence ledger row if it's also a divergence.
3. Source field = the retro / sprint plan / ADR where it was first noted.
4. Cost-of-delay = a one-line description of what breaks if we don't pay it down.
5. Update status during the sprint that addresses it: `PLANNED` → `IN PROGRESS` → `RESOLVED`.

When a row is resolved, keep it in the table with `RESOLVED Sprint N (SX.Y)` status — the history is useful for post-mortems and quarterly audits. Prune only if the row is no longer informative (e.g., the affected file was deleted).
