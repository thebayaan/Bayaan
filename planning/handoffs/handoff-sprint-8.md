# Handoff — Sprint 8 close (2026-05-07)

**Branch:** `qariah-main` at `c486e53` (no separate sprint branch — Sprint 7 precedent for small/focused sprints).
**Worktree:** main `~/claude/qariah-v2`.

Read once at session start. Operational source-of-truth: `CLAUDE.md`, `planning/retro-sprint-8.md`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`.

---

## State at handoff

- **Sprint 8 — CLOSED** same-day kickoff + close 2026-05-07. Small/focused: post-launch validation + observability + lint hardening. ~4 hr foreground + parallel background agents.
- **TestFlight 3.1.0 (827) UPLOADED** end-to-end via the new CLI flow. Delivery UUID `138857c6-e6fe-4fad-b38e-ab1641c20872`. No Xcode Organizer GUI fallback needed — first build to validate Sprint 7 post-close infrastructure (TECH_DEBT #32 + #33) under real conditions.
- **Branch state:** `qariah-main` ready to push (commits `aad79dd`, `a920c65`, `b545fe5`, `c486e53` from this session + agent commits `8293c53`, `e23a59d` + user parallel commits `c554642`, `4268fc8`).
- **Branding-conformance lint:** ✓ GREEN.
- **Typecheck:** ✓ COMPLETELY CLEAN.

## Boot-gate evidence

| Platform | Stage | Status |
|---|---|---|
| iOS | `tsc --noEmit` | ✅ clean |
| iOS | `expo export --platform ios` | ✅ green |
| iOS | `scripts/ios-archive.sh --upload` | ✅ END-TO-END CLI: archive + export + altool upload, no GUI fallback |
| iOS | TestFlight 3.1.0 (827) processing | ⏳ in flight |
| iOS | Real-device launch + UI render + analytics events | ⏳ user testing today |
| Android | Real-device launch | ⚠️ verified Sprint 7 post-close (1 sprint stale; Sprint 9 candidate) |

## Active artifacts (where things live)

| Artifact | Location | Status |
|---|---|---|
| iOS xcarchive | `~/Library/Developer/Xcode/Archives/2026-05-07/Qariah-3.1.0-827.xcarchive` | uploaded |
| iOS IPA | `build/export/Qariah.ipa` | uploaded |
| Android signed AAB (S7) | `android/app/build/outputs/bundle/release/app-release.aab` | unchanged from Sprint 7; Play Store deferred |
| `.env.local` keys (since S7) | unchanged: `EXPO_PUBLIC_POSTHOG_API_KEY`, `EXPO_PUBLIC_SENTRY_DSN`, `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT`, `BAYAAN_UPLOAD_*`, `APP_STORE_CONNECT_*` | gitignored |
| App Store Connect API .p8 | `~/.appstoreconnect/private_keys/AuthKey_V6QYR99WNX.p8` | gitignored; consumed by `scripts/ios-archive.sh` |

## Sprint 8 outcomes summary

1. **TestFlight 827** uploaded carrying ReciterImage fix + synthetic crash button + S8.6-user-feature-work + Sprint 8 governance.
2. **3 upstream PRs from S8.4** (#245, #246, #247) + **1 from S8.5** (#248) → **10 total PRs** in flight at `thebayaan/Bayaan`.
3. **3 status corrections** to DIVERGENCE_LEDGER from Q2 audit follow-ups.
4. **`react/no-unused-prop-types` rule** at `'warn'` surfacing 236 inherited findings (TECH_DEBT #35 for triage).
5. **Synthetic Sentry crash button** at Settings → About (5-tap-on-version gesture).
6. **End-to-end CLI iOS archive + upload** validated — Sprint 7 post-close infrastructure proven.
7. **TECH_DEBT #39** added: working-tree-first version-sync workflow.
8. **User parallel S8.6** delivered: home browse-by-region/translation rows + 'local' timing source + most-played-reciters + 8 ledger rows + 3 TECH_DEBT rows (#36/#37/#38).

## What's next (Sprint 9 — start here)

Sprint 9 has not been kicked off. Run `qariah-sprint-kickoff` skill once scope is set. Default candidates by priority:

1. **🟢 Real-device install of build 827** — first walk-through of new analytics/crash path on iOS hardware. Includes:
   - Cold-launch + navigate. Confirm reciter R2 photos render (validates ReciterImage fix on iOS).
   - Walkthrough triggers PostHog events; verify in PostHog Live Events feed under `app_version: "3.1.0 (827)"`.
   - 5-tap version line in Settings → About. Verify Sentry receives synthetic exception with symbolicated stack frames.
2. **🟢 PostHog dashboards build-out** — 3 dashboards × 16 insights from `planning/posthog-dashboards.md`. Detailed instructions in `handoff-sprint-7.md` "Sprint 8 candidates" carry-over.
3. **🟢 Sentry alerts UI** — 3 alert rules + verify they fire on the synthetic crash. Detailed instructions in handoff.
4. **🟡 TECH_DEBT #35 triage** — 236 ESLint `react/no-unused-prop-types` findings to dedupe + fix. ~5-10 hr. Audit tactic: dedupe by interface name first (icon `filled` is one interface; FlatList `item`/`index` are pattern-shared; etc.).
5. **🟡 TECH_DEBT #36/#37/#38 triage** — user's S8.6 follow-ups: empty reciter dropdown long-term fix (need MP3Quran/QDC submission OR Qariah-hosted timing service), country values fill (gated on user data entry → catalog regen), translations row destination route decision.
6. **🟡 App Store Connect listing UI paste-in** — `planning/app-store-listing.md` carry-over (description, keywords, "What's New" for 3.1.0/827).
7. **🟡 F path decision** (v1 keystore handoff) — Sprint 7 carry-over.
8. **🟡 Bio CSV ingestion** if filled CSV returns.
9. **🟢 Watch upstream PR review queue.** 10 PRs open: #237, #239, #240, #241, #243, #244, #245, #246, #247, #248. Once any merges, weekly upstream-sync absorbs.
10. **🟢 Android device boot-gate** — 1 sprint stale (last verified Sprint 7 post-close); refresh on emulator.
11. **🟢 verify-version-sync.js auto-fix flag** (TECH_DEBT #39 long-term) — make `verify-version-sync.js --fix` sed-patch the working tree on drift instead of failing fast. ~30 min.

## Standing rules (don't break)

(Carrying forward from S0–S7 + adding S8 additions.)

1. **Multi-tenant first.** `upstream-first-refactor-check` skill before any divergent change.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`.
3. **DIVERGENCE_LEDGER.md + TECH_DEBT.md are single source of truth.**
4. **Branding-conformance lint is hard CI gate** (currently GREEN; comment-aware as of S6.2).
5. **Boot-gate on iOS + Android is non-negotiable.** ≤2 consecutive sprints of skipped device verification. Sprint 9 should refresh Android.
6. **No force-push, no `--no-verify`, no commit amends.**
7. **Worktree path discipline** — except on small/focused sprints (S7, S8 precedent — single-commit or low-divergence on `qariah-main`).
8. **HEAD-200 is not catalog verification.** Always magic-byte sniff.
9. **`.gitignore config.ts` rule** — upstream's `.gitignore` ignores ALL `config.ts` files; needs negation for any tracked Qariah-only `config.ts`.
10. **`npx expo export` before `npm run ios|android`** — cheapest pre-build smoke.
11. **Verify "where state X is persisted" claims.**
12. **`@ai`-tagged comments on minimal-touch upstream seams.**
13. **Day-one schema versioning** for new SQLite DBs.
14. **Audit the actual running prod service before designing.**
15. **`spawnSync({input})` deadlocks above ~64 KB.** Use temp-file pattern.
16. **Version-bump audit before first store upload** on a fork-on-existing-record.
17. **`ios/ExportOptions.plist` is a build artifact.** Git-ignore; ship `.example.plist`.
18. **`git log qariah-main..upstream/develop`** before writing the sprint plan.
19. **`@ts-expect-error` with cross-ref** for type defs that lag runtime.
20. **Per-sprint memory + handoff archives.** Keep active versions slim.
21. **Re-prebuild after `app.config.ts` version bumps** OR run `verify-version-sync.js` (now wired into `scripts/ios-archive.sh` pre-flight).
22. **`xcodebuild -allowProvisioningUpdates`** on every archive.
23. **Sentry org tokens with `org:ci` scope** suffice for source-map upload.
24. **Mid-stream "let's do X" sessions get a 10-line scope summary up front.**
25. **"Defer for this sprint" is not a unilateral call.** Surface, ask, act.
26. **Visual verification > all other proofs.**
27. **A prop declared but never destructured is a silent bug class** — `react/no-unused-prop-types` rule landed at `'warn'` Sprint 8 (S8.5). Triage findings before flipping to `'error'`.
28. **Don't run PostHog/Sentry wizards on inherited SDK wiring.** They're greenfield-setup tools; will overwrite Bayaan's conventions and create unnecessary divergence. (S8 lesson.)
29. **Working-tree-first version sync.** Sed-patch Info.plist + build.gradle, archive, THEN commit. Committing the sync first bumps git-rev-list count by 1, leaving native files 1 behind. (S8 lesson.)

## Build environment notes (unchanged from S7 + S7-post-close)

- **ffmpeg required for `migrate-v3-to-r2.ts`** (`brew install ffmpeg`).
- **Image migration script** (`migrate-reciter-images-to-r2.ts`): pure HTTPS download + magic-byte sniff + S3 upload, no ffmpeg.
- **Android:** `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home`, `ANDROID_HOME=$HOME/Library/Android/sdk`. Java 25 breaks CMake — pin 21. `local.properties` auto-written by `postinstall`.
- **iOS:** `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. `pod install` on worktree switch.
- **app.config.ts imports** must resolve `.js` at runtime. Pattern: `.js` runtime + `.d.ts` types.
- **iOS archive script** (`scripts/ios-archive.sh`):
  - First step: `verify-version-sync.js` fails fast on drift.
  - API-key auth via `.env.local` (`APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `~/.appstoreconnect/private_keys/AuthKey_<KEY>.p8`).
  - Archive lives at `~/Library/Developer/Xcode/Archives/<date>/<APP>-<VER>-<BUILD>.xcarchive` (Xcode Organizer visibility).
  - xcpretty optional (`||` fallback).
- **Sentry source-map upload** at build time: env vars `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT`. CLI bundled.

## Open follow-ups

- **External TestFlight testers** — currently internal admin only.
- **Sentry alerts** — 3 to configure in UI; instructions in retro / spec.
- **PostHog dashboards** — 3 to build in UI; spec at `planning/posthog-dashboards.md`.
- **Phone screenshots** for both stores.
- **Bio CSV** — author bios.
- **Inherited issue #242** (expo-dev-client OAuth NPE) — filed for visibility.
- **Open upstream PRs (10):** #237, #239, #240, #241, #243, #244, #245, #246, #247, #248.

## How to start the next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# When kickoff scope is set:
git worktree add ../qariah-v2-sprint-9 -b sprint-9-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-9
cp ~/claude/qariah-v2/.env.local . 2>/dev/null
npm install
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/handoffs/handoff-sprint-8.md`, then `planning/retro-sprint-8.md`.
>
> Sprint 8 closed: TestFlight 3.1.0 (827) uploaded end-to-end via the new CLI flow (validates Sprint 7 post-close infra). Synthetic Sentry crash button shipped. ESLint `react/no-unused-prop-types` rule landed at `'warn'` (236 inherited findings → TECH_DEBT #35 triage). Q2 audit + 4 upstream PRs (3 from S8.4 + 1 from S8.5) → 10 total open at thebayaan/Bayaan. User parallel S8.6 (home rows + 'local' timing) landed clean.
>
> Sprint 9 priorities — defer to user, but consider: (1) real-device install of build 827 + walkthrough; (2) PostHog dashboards build-out; (3) Sentry alerts UI; (4) TECH_DEBT #35 triage; (5) TECH_DEBT #36/#37/#38 (user's S8.6 follow-ups).
>
> Run `qariah-sprint-kickoff` skill once user picks scope.

---

**Last updated:** 2026-05-07, end of Sprint 8 close session.
**Next session starting point:** confirm Sprint 9 scope; run `qariah-sprint-kickoff`.
