# Handoff — Sprint 9 close (2026-05-09)

**Branch:** `qariah-main` after merge of `sprint-9-qariah-debt-paydown`.
**Worktree:** main `~/claude/qariah-v2`. Sprint 9 worktree at `~/claude/qariah-v2-sprint-9` may be removed once merge is verified.

Read once at session start. Operational source-of-truth: `CLAUDE.md`, `planning/retro-sprint-9.md`, `TECH_DEBT.md`, `DIVERGENCE_LEDGER.md`.

---

## State at handoff

- **Sprint 9 — CLOSED** same-day kickoff + close 2026-05-09. Theme: pure debt paydown after 9 of 10 outstanding upstream PRs landed in `thebayaan/Bayaan` between Sprint 8 close and Sprint 9 kickoff.
- **20 upstream commits absorbed.** 9 merged PRs status-flipped on ledger + tech-debt rows. No new divergences introduced.
- **TECH_DEBT #39 RESOLVED** — `verify-version-sync.js` gained `--fix` auto-sed flag; wired into `scripts/ios-archive.sh`.
- **TECH_DEBT #35 partial** — 236 → 39 ESLint findings (83% reduction); 2 real bugs fixed (showFollowAlong card variants); rule stays at `'warn'`.
- **2 new upstream PRs filed:** #251 (verify-version-sync), #252 (showFollowAlong cards). 5 open total.
- **Branding-conformance lint:** ✓ GREEN.
- **Typecheck:** ✓ COMPLETELY CLEAN.

## Boot-gate evidence

| Platform | Stage | Status |
|---|---|---|
| iOS | `tsc --noEmit` | ✅ clean |
| iOS | `expo export --platform ios` | ✅ green |
| iOS | TestFlight upload | ⏸ deferred — no app-code changes warrant a new build this sprint; #244 ReciterImage fix already in TestFlight 827 from S8 |
| iOS | Real-device install of build 827 | ⏳ user-paced (in progress per kickoff) |
| Android | `expo export --platform android` | ✅ green |
| Android | `npm run android` build | ✅ BUILD SUCCESSFUL in 3m 8s |
| Android | Real-emulator install | ✅ after `adb uninstall` workaround for stale debug-keystore install |
| Android | Real-emulator launch past splash | ✅ Qariah onboarding rendered, JS bundle loaded; visual evidence in retro |

## Active artifacts (where things live)

| Artifact | Location | Notes |
|---|---|---|
| iOS xcarchive (Sprint 8) | `~/Library/Developer/Xcode/Archives/2026-05-07/Qariah-3.1.0-827.xcarchive` | unchanged |
| iOS IPA (Sprint 8) | `build/export/Qariah.ipa` | unchanged |
| Android signed AAB (Sprint 7) | `android/app/build/outputs/bundle/release/app-release.aab` | unchanged; Play Store deferred |
| Android debug APK (Sprint 9 boot-gate) | `android/app/build/outputs/apk/debug/app-debug.apk` | from Sprint 9 emulator verify |
| `.env.local` keys | unchanged | gitignored |
| App Store Connect API .p8 | `~/.appstoreconnect/private_keys/AuthKey_V6QYR99WNX.p8` | gitignored; consumed by `scripts/ios-archive.sh` |

## Sprint 9 outcomes summary

1. **9 upstream PRs absorbed** via single merge commit `37830ca`: #237, #238, #239, #240, #241, #243, #246, #247, #248.
2. **7 ledger rows + 7 TECH_DEBT rows status-flipped to Resolved/Merged.**
3. **TECH_DEBT #39 RESOLVED** — `verify-version-sync.js --fix`.
4. **TECH_DEBT #35 partial (83% cleared)** — 236 → 39 findings; 2 real bugs fixed mirroring ReciterImage prop-drop pattern.
5. **2 new upstream PRs filed:** #251, #252.
6. **Bonus call-site cleanup** — 3 require()-style branding imports normalized to upstream idiom.
7. **Android boot-gate refreshed** with visual evidence.

## What's next (Sprint 10 — start here)

Sprint 10 has not been kicked off. Run `qariah-sprint-kickoff` skill once scope is set. Default candidates by priority:

1. **🟢 TECH_DEBT #35 — remaining 39 findings.** ~26 RN renderItem false positives + ~13 real-bug candidates needing per-component decisions. Goal: flip `react/no-unused-prop-types` from `'warn'` → `'error'`. ~3-4 hours.
2. **🟡 TECH_DEBT #36/#37/#38 (user S8.6 follow-ups).** Empty Mushaf Player Settings dropdown long-term fix; country values fill (gated on user data entry); translations row destination route decision.
3. **🟡 PostHog dashboards build-out** — 3 dashboards × 16 insights from `planning/posthog-dashboards.md`. (User UI work, but Claude can prep specs / queries.)
4. **🟡 Sentry alerts UI** — 3 alert rules to configure. (User UI.)
5. **🟡 App Store Connect listing UI paste-in.** (User UI.)
6. **🟡 F path / v1 keystore handoff.** External network blocker.
7. **🟡 Bio CSV ingestion** if filled CSV returns.
8. **🟡 Phone screenshots** for stores.
9. **🟢 Watch upstream PR review queue.** 5 open: #244, #245, #249, #251, #252. When any merge, weekly upstream-sync absorbs.
10. **🟢 Re-prebuild iOS** before next archive — Sprint 5's prebuild output (committed `ios/Qariah/Info.plist` + `android/app/build.gradle`) will be 30+ commits stale by then. `verify-version-sync.js --fix` will catch and patch in archive.

## Standing rules (don't break)

(Carrying forward from S0–S8 + adding S9 additions.)

1. **Multi-tenant first.** `upstream-first-refactor-check` skill before any divergent change.
2. **Feature flags, not deletions.** Hide via `config/featureFlags.ts`.
3. **DIVERGENCE_LEDGER.md + TECH_DEBT.md are single source of truth.**
4. **Branding-conformance lint is hard CI gate.** Comment-aware (S6.2). Currently GREEN.
5. **Boot-gate on iOS + Android is non-negotiable.** ≤2 consecutive sprints of skipped device verification.
6. **No force-push, no `--no-verify`, no commit amends.** (Sprint 9 self-flagged a slip on the upstream PR branch — single commit, no remote yet, but still against the rule.)
7. **Worktree path discipline** — except on small/focused sprints (S7, S8 precedent).
8. **HEAD-200 is not catalog verification.** Always magic-byte sniff.
9. **`.gitignore config.ts` rule** — upstream's `.gitignore` ignores ALL `config.ts` files.
10. **`npx expo export` before `npm run ios|android`.**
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
21. **Re-prebuild after `app.config.ts` version bumps** OR run `verify-version-sync.js --fix` (now wired into `scripts/ios-archive.sh`).
22. **`xcodebuild -allowProvisioningUpdates`** on every archive.
23. **Sentry org tokens with `org:ci` scope** suffice for source-map upload.
24. **Mid-stream "let's do X" sessions get a 10-line scope summary up front.**
25. **"Defer for this sprint" is not a unilateral call.** Surface, ask, act.
26. **Visual verification > all other proofs.**
27. **A prop declared but never destructured is a silent bug class** (TECH_DEBT #31 / S9.3 examples).
28. **Don't run PostHog/Sentry wizards on inherited SDK wiring.**
29. **Working-tree-first version sync.** Sed-patch Info.plist + build.gradle, archive, THEN commit. (Sprint 9 closes this with `--fix` flag, but the rule still applies — the flag is a safety net, not an excuse to commit-first.)
30. **For stacked Edits to a single file, serialize the tool calls.** *(Sprint 9 lesson — multi-Edit batches can silently no-op.)*
31. **Cold emulator with stale debug install: `adb uninstall com.qariah.app` first.** *(Sprint 9 lesson — skip the install-fail cycle.)*
32. **Direct `am start -n <pkg>/.MainActivity`** > `monkey` for Android boot-gate. *(Sprint 9 lesson.)*
33. **Survey-then-attack on inherited lint surfaces.** *(Sprint 9 lesson — bucket findings by prop / file frequency before per-case triage.)*
34. **Data-prop drops are bugs; styling-switch drops are convention.** *(Sprint 9 lesson — use this lens to disposition `react/no-unused-prop-types` findings.)*

## Build environment notes (unchanged from S7 + S7-post-close + S8)

- **ffmpeg required for `migrate-v3-to-r2.ts`** (`brew install ffmpeg`).
- **Android:** `JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-21.jdk/Contents/Home`, `ANDROID_HOME=$HOME/Library/Android/sdk`. Java 25 breaks CMake — pin 21. `local.properties` auto-written by `postinstall`.
- **iOS:** `LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8` for CocoaPods. `pod install` on worktree switch.
- **app.config.ts imports** must resolve `.js` at runtime. Pattern: `.js` runtime + `.d.ts` types.
- **iOS archive script** (`scripts/ios-archive.sh`):
  - First step: `verify-version-sync.js --fix` (S9 — auto-patches on drift).
  - API-key auth via `.env.local` (`APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `~/.appstoreconnect/private_keys/AuthKey_<KEY>.p8`).
  - Archive lives at `~/Library/Developer/Xcode/Archives/<date>/<APP>-<VER>-<BUILD>.xcarchive`.
- **Sentry source-map upload at build time:** env vars `SENTRY_AUTH_TOKEN`, `SENTRY_ORG`, `SENTRY_PROJECT`.

## Open follow-ups

- **TECH_DEBT #35** — 39 remaining findings, Sprint 10 candidate.
- **TECH_DEBT #36/#37/#38** — user S8.6 follow-ups.
- **External TestFlight testers** — currently internal admin only.
- **Sentry alerts** — 3 to configure in UI.
- **PostHog dashboards** — 3 to build in UI.
- **Phone screenshots** for both stores.
- **Bio CSV** — author bios.
- **App Store Connect listing UI paste-in.**
- **F path / v1 keystore handoff.**
- **Open upstream PRs (5):** #244, #245, #249, #251, #252.

## How to start the next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# Optional: clean up Sprint 9 worktree
git worktree remove ../qariah-v2-sprint-9 2>/dev/null || true
git branch -d sprint-9-qariah-debt-paydown 2>/dev/null || true

# When kickoff scope is set:
git worktree add ../qariah-v2-sprint-10 -b sprint-10-qariah-{descriptor} qariah-main
cd ../qariah-v2-sprint-10
cp ~/claude/qariah-v2/.env.local . 2>/dev/null
cp ~/claude/qariah-v2/ios/ExportOptions.plist ios/ 2>/dev/null
npm install
```

Then prompt the agent (verbatim):

> Read `CLAUDE.md`, then `HANDOFF.md`, then `planning/handoffs/handoff-sprint-9.md`, then `planning/retro-sprint-9.md`.
>
> Sprint 9 closed: 9 upstream PRs absorbed via merge; 7 ledger rows + 7 TECH_DEBT rows flipped to Resolved/Merged; verify-version-sync.js --fix flag (TECH_DEBT #39 RESOLVED); ESLint react/no-unused-prop-types findings 236 → 39 (TECH_DEBT #35 partial, 2 real bugs fixed); 2 new upstream PRs filed (#251, #252); Android boot-gate refreshed.
>
> Sprint 10 priorities — defer to user, but consider: (1) TECH_DEBT #35 finish (remaining 39 findings → flip `'warn'` to `'error'`); (2) TECH_DEBT #36/#37/#38 (user S8.6 follow-ups); (3) PostHog dashboards / Sentry alerts UI work; (4) re-prebuild iOS before next archive.
>
> Run `qariah-sprint-kickoff` skill once user picks scope.

---

**Last updated:** 2026-05-09, end of Sprint 9 close session.
**Next session starting point:** confirm Sprint 10 scope; run `qariah-sprint-kickoff`.
