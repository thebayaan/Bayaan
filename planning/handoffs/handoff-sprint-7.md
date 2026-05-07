# Handoff — Sprint 7 close (2026-05-07)

**Branch:** `qariah-main` at `1eb2db9` (single-commit sprint; no separate sprint branch).
**Worktree:** main `~/claude/qariah-v2` (no sprint worktree this time).

Read this once at session start. Operational source-of-truth: `CLAUDE.md`, `planning/retro-sprint-7.md`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`.

---

## State at handoff

- **Sprint 7 — CLOSED.** Launch push: TestFlight 3.1.0 (812) shipped, Sentry + PostHog runtime live, signed Android AAB built (deferred upload), store graphics generated (placeholder), 3-day docs (Play Console reset, Sentry setup, PostHog dashboards), Q2 divergence audit done, upstream PR #243 opened.
- **Sprint 7 was non-kickoff-driven** — no `sprint-7-plan.md`. Session-driven launch push from the user's "what can we work on that's not waiting on someone else" inventory. Closed via the qariah-post-sprint skill anyway.
- **Branch state:** `qariah-main` already pushed to `origin`. Working tree clean.
- **Worktree state:** main only. No sprint worktree to clean up.
- **Branding-conformance lint:** ✓ GREEN.
- **Typecheck:** ✓ COMPLETELY CLEAN (Sprint 6 achievement preserved through S7).

## Boot-gate evidence

| Platform | Stage | Status |
|---|---|---|
| iOS | `tsc --noEmit` | ✅ clean |
| iOS | `expo export --platform ios` | ✅ 49 MB hbc, no errors |
| iOS | `scripts/ios-archive.sh --upload` | ✅ UPLOAD SUCCEEDED — Delivery UUID `0b229646-529e-4307-867b-7b05f93adb8d` |
| iOS | TestFlight processing | ⏳ in flight (5–10 min from 2026-05-06 20:24 PT) |
| iOS | Real-device launch + UI render | ⏳ user testing today (build 812 + 815; 815 ships ReciterImage fix) |
| iOS | TestFlight 3.1.0 (815) upload | ✅ via Xcode Organizer GUI (post-close addendum) |
| Android | `expo export --platform android` | ✅ 49 MB hbc, no errors |
| Android | `./gradlew bundleRelease` | ✅ BUILD SUCCESSFUL — 221 MB signed AAB |
| Android | Real-device launch + UI render | ✅ **Verified post-close (`qariah_pixel_7` emulator) — TECH_DEBT #26 RESOLVED** |

## Active artifacts (where things live)

| Artifact | Location | Status |
|---|---|---|
| iOS IPA | `build/export/Qariah.ipa` (134 MB) | already uploaded to TestFlight |
| iOS xcarchive | `build/Qariah.xcarchive` | re-uploadable if needed |
| Android signed AAB | `android/app/build/outputs/bundle/release/app-release.aab` (221 MB) | awaiting Play Console reset for upload |
| Android upload keystore | `~/.android/keystores/qariah-upload-key.jks` | gitignored; single-machine; back up if F is prioritized |
| Android upload public cert | `~/.android/keystores/qariah-upload-cert.pem` | for Google reset request |
| iOS ExportOptions.plist | `ios/ExportOptions.plist` | gitignored; team `9FX2C39549`, app-store method |
| `gradle.properties` | `~/.gradle/gradle.properties` | machine-local; sets BAYAAN_UPLOAD_STORE_FILE |
| `.env.local` keys added in S7 | `EXPO_PUBLIC_POSTHOG_API_KEY`, `EXPO_PUBLIC_SENTRY_DSN`, `SENTRY_AUTH_TOKEN`, `SENTRY_ORG=qariah`, `SENTRY_PROJECT=qariahv2`, `BAYAAN_UPLOAD_STORE_PASSWORD`, `BAYAAN_UPLOAD_KEY_PASSWORD`, `BAYAAN_UPLOAD_KEY_ALIAS=upload` | gitignored |

## What just happened (Sprint 7 highlights)

1. **TestFlight 3.1.0 (812) ships.** Internal admins (4 testers) install via TestFlight. Build carries Sprint 6's reciter rich profile + R2 photo migration + narration tag UI.

2. **Three iOS-upload bugs fixed in real time:**
   - Provisioning profile lookup (`-allowProvisioningUpdates` missing)
   - Stale team ID `S4W5Q2L53W` in `pbxproj`
   - Stale `2.2.0/757` in `Info.plist` + `build.gradle`

3. **Sentry + PostHog go from "wired but no events" to live.** Build 812 captures real events from real testers starting now.

4. **Android signing infrastructure stood up.** New upload keystore + gradle config + signed AAB. Ready for Play Console once the upload-key-reset path is decided.

5. **Background agents handled three independent tracks.** O (divergence audit) + Q (Bayaan PR #243) + E (Android boot-gate, hit time limit). Net: ~30 min saved.

## Post-close addendum (2026-05-07, ~3 hr after close)

User pushed back on close-out compromises. All resolved before Sprint 8 kickoff:

- ✅ **Android device boot-gate** (TECH_DEBT #26) — actually verified post-close on `qariah_pixel_7` emulator. App launched past splash, reciter profile rendered with R2 photos.
- ✅ **ReciterImage `imageUrl` prop drop bug** (TECH_DEBT #31) — discovered during boot-gate. Fixed in commit `830150f`. Bug exists verbatim upstream → upstream PR filed: **[thebayaan/Bayaan#244](https://github.com/thebayaan/Bayaan/pull/244)**.
- ✅ **Version-sync infrastructure** (TECH_DEBT #25) — `scripts/verify-version-sync.js` authored + wired into `scripts/ios-archive.sh` first step. Commit `f28bbcc`.
- ✅ **iOS rebuild as 3.1.0 (815) UPLOADED** to App Store Connect via Xcode Organizer GUI (CLI path blocked on cert-rotation + provisioning-profile mismatch — surfaced TECH_DEBT #32 + #33). Build carries the ReciterImage fix. Apple emitted "Upload Symbols Failed" warnings for `React.framework` / `ReactNativeDependencies.framework` / `hermesvm.framework` — RN-prebuilt-frameworks dSYM gap, tracked as TECH_DEBT #34.
- ✅ **TECH_DEBT #32 + #33 RESOLVED** in commit `030b635`. `scripts/ios-archive.sh` now sources `.env.local`, passes App Store Connect API key auth flags (`-authenticationKeyID`/`IssuerID`/`Path`) to xcodebuild on archive + export, and writes the archive to `~/Library/Developer/Xcode/Archives/<date>/<APP>-<VER>-<BUILD>.xcarchive`. Next cold-checkout iOS archive should run end-to-end on CLI without cert/profile-rotation blocks. #34 deferred with rationale.

## What's next (Sprint 8 — start here)

Sprint 8 has not been kicked off. Run `qariah-sprint-kickoff` skill once scope is set. Default candidates by priority:

1. ~~🔴 Android device boot-gate~~ ✅ done post-close 2026-05-07.
2. **🟢 Test build 816 on real iOS device** — first PostHog events from a real install. First Sentry crash report path (now symbolicated, source-maps uploaded by 816's archive). 30 min user-action.
3. **🟢 PostHog dashboards build-out** — `planning/posthog-dashboards.md` has the full spec; create in PostHog UI.
4. **🟢 Sentry alerts + synthetic crash test** — `planning/sentry-setup.md` Steps 2 + 3. Validates source-map upload path.
5. **🟡 App Store Connect listing UI paste-in** — `planning/app-store-listing.md` (description, keywords, "What's New").
6. **🟡 Decide F path** — track down v1 keystore via the original v1 developer, OR submit reset (lose v1 patch capability), OR ship v2 under a new bundle ID.
7. **🟡 Bio CSV ingestion** — when the filled CSV comes back: plumb into `assets/data/bios.json` + render in ReciterHeader.
8. **🟢 Apply Q2 divergence audit's 3 status corrections + queue 4 new upstream-PR candidates.** See `planning/divergence-audit-2026-Q2.md`.
9. **🟢 Watch upstream PR review queue.** PRs #237, #239, #240, #241, #243, #244 — 6 open against thebayaan/Bayaan. Once any merges, weekly upstream-sync absorbs.
10. ~~🟢 `verify-version-sync.js`~~ ✅ done post-close (commit `f28bbcc`).
11. **🟢 Phone screenshots** for store listings (Tech debt #30) — separate session with iOS sim + Android emu.
12. **🟢 ESLint `no-unused-prop-types` rule** — TECH_DEBT #31's silent-bug pattern (declared-but-never-destructured prop) was invisible to TypeScript + the existing lint config. Investigate adding `eslint-plugin-react`'s `no-unused-prop-types` rule. ~30 min if available; could close a whole class of bugs.

## Standing rules (don't break)

(Carrying forward from S0–S6 + adding S7 additions.)

1. **Multi-tenant first.** `upstream-first-refactor-check` skill before any divergent change.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`.
3. **DIVERGENCE_LEDGER.md + TECH_DEBT.md are single source of truth.**
4. **Branding-conformance lint is hard CI gate** (currently GREEN; comment-aware as of S6.2).
5. **Boot-gate on iOS + Android is non-negotiable.** ≤2 consecutive sprints of skipped device verification (Sprint 7 added this rule). Sprint 8 must run Android device launch.
6. **No force-push, no `--no-verify`, no commit amends.**
7. **Worktree path discipline.** `~/claude/qariah-v2-sprint-N` per sprint. (S7 was an exception — single-commit launch push in main worktree.)
8. **HEAD-200 is not catalog verification.** Always magic-byte sniff.
9. **`.gitignore config.ts` rule** — upstream's `.gitignore` ignores ALL `config.ts` files; needs negation for any tracked Qariah-only `config.ts`.
10. **`npx expo export` before `npm run ios|android`** — cheapest pre-build smoke.
11. **Verify "where state X is persisted" claims.** `grep -rn "setItem.*<key>"` before depending.
12. **`@ai`-tagged comments on minimal-touch upstream seams.**
13. **Day-one schema versioning** for new SQLite DBs.
14. **Audit the actual running prod service before designing.** (S5)
15. **`spawnSync({input})` deadlocks above ~64 KB.** Use temp-file pattern. (S5)
16. **Version-bump audit before first store upload on a fork-on-existing-record.** (S5)
17. **`ios/ExportOptions.plist` is a build artifact.** Git-ignore; ship `.example.plist`. (S5)
18. **`git log qariah-main..upstream/develop`** before writing the sprint plan. (S6)
19. **`@ts-expect-error` with cross-ref** for type defs that lag runtime. (S6)
20. **Per-sprint memory + handoff archives.** Keep active versions slim. (S6)
21. **Re-prebuild after `app.config.ts` version bumps** OR run `scripts/verify-version-sync.js`. (S7) ✅ enforced via `scripts/ios-archive.sh` pre-flight as of S7 post-close.
22. **`xcodebuild -allowProvisioningUpdates` on every archive.** (S7)
23. **For Sentry source-map upload, organization tokens with `org:ci`** are sufficient. (S7)
24. **Even mid-stream "let's do X" sessions get a 10-line scope summary up front.** (S7)
25. **"Defer for this sprint" is not a unilateral call.** Surface the option to skip during close-out, ask, then act. (S7 post-close)
26. **Visual verification > all other proofs.** TestFlight upload SUCCEEDED + `expo export` GREEN + `tsc --noEmit` clean were all true while the R2 photo rendering was broken. Run the app and look at the affected screen. (S7 post-close)
27. **A prop declared in the type but never destructured is a silent bug class.** TS doesn't catch it; ESLint may not by default. Investigate `no-unused-prop-types`. (S7 post-close)

## Build environment notes

- **ffmpeg required for `migrate-v3-to-r2.ts`** (`brew install ffmpeg`).
- **Image migration script** (`migrate-reciter-images-to-r2.ts`): pure HTTPS download + magic-byte sniff + S3 upload, no ffmpeg.
- **Android:** `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home`, `ANDROID_HOME=$HOME/Library/Android/sdk`. Java 25 breaks CMake — pin 21. `local.properties` auto-written by `postinstall`.
- **Android emu local-network:** `adb -s <id> reverse tcp:8081 tcp:8081` if Metro can't be reached.
- **iOS:** `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. On worktree switch: `pod install --project-directory=ios` to fix sandbox-not-in-sync.
- **app.config.ts imports** must resolve `.js` at runtime. Pattern: `.js` runtime + `.d.ts` types. `config/branding.{js,d.ts}` is canonical.
- **branding shape** (post-S6): `module.exports = branding` (default). Consumers `import branding from '@/config/branding'` or `require(...) as typeof import(...).default`.
- **iOS archive script** (`scripts/ios-archive.sh`): includes `-allowProvisioningUpdates` post-S7. xcpretty optional (`||` fallback runs raw).
- **Sentry source-map upload** at build time: env vars `SENTRY_AUTH_TOKEN` + `SENTRY_ORG=qariah` + `SENTRY_PROJECT=qariahv2`. CLI bundled at `node_modules/@sentry/cli/bin/sentry-cli`.
- **Android signing**: `BAYAAN_UPLOAD_STORE_FILE` from `~/.gradle/gradle.properties`; passwords from `.env.local`. Source the env before `./gradlew bundleRelease`.
- **iOS ExportOptions.plist** at `ios/ExportOptions.plist` — gitignored. Re-create from `.example.plist` if lost; replace `S4W5Q2L53W` → real team ID after copy.

## Open follow-ups

- **F: v1 keystore handoff** — defer until decided
- **External TestFlight testers** — currently internal admin only
- **Sentry source-map upload** — fires next archive
- **Phone screenshots** for both stores
- **Bio CSV** — author bios (manual or external)
- **Q2 divergence audit recommendations** — apply 3 status corrections + queue 4 new upstream-PR candidates
- **Inherited issue #242** (expo-dev-client OAuth NPE) — filed for visibility
- **Open upstream PRs:** #237 (call-site brand strings), #239 (UTF-8 prebuild), #240 (boot-gate auto-detect), #241 (fork-agnostic ios-archive), #243 (spawnSync doc note), **#244 (ReciterImage imageUrl prop fix — Sprint 7 post-close)**

## How to start the next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# (No worktree to clean from Sprint 7 — single-commit on main)

# When kickoff scope is set:
git worktree add ../qariah-v2-sprint-8 -b sprint-8-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-8
cp ~/claude/qariah-v2/.env.local . 2>/dev/null
npm install
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/handoffs/handoff-sprint-7.md`, then `planning/retro-sprint-7.md`.
>
> Sprint 7 closed: TestFlight 3.1.0 (812) shipped to App Store Connect; PostHog + Sentry runtime live; Android signed AAB built but Play Store deferred; store graphics + listing copy + Q2 divergence audit + upstream PR #243 + 3 multi-doc references all landed. Three iOS-upload bugs fixed (allowProvisioningUpdates, team ID drift, version drift). Sprint 7 was non-kickoff-driven — single commit on qariah-main, no sprint branch.
>
> Sprint 8 priorities — defer to user, but TECH_DEBT row #26 (Android device boot-gate, deferred 3 consecutive sprints) is a hard requirement. Other candidates: real-device test of build 812; PostHog dashboard build-out; Sentry alerts + synthetic crash test; ASC listing UI paste-in; F path decision; Q2 audit follow-up actions.
>
> Run `qariah-sprint-kickoff` skill once user picks scope.

---

**Last updated:** 2026-05-07, end of Sprint 7 close session.
**Next session starting point:** confirm Sprint 8 scope; create worktree; run `qariah-sprint-kickoff`.
