# Handoff — Sprint 52 (Qariah on iPad)

## Status

1. **Status:** DONE. PR #800 merged (`890b5e89f`, 2026-11-08). The internal betas 3.2.5 (4406) are on TestFlight (`com.qariah.app.beta`) and the Play internal track, built from `qariah-main` `971c500d1` (tag `v3.2.5`). Tier 1 and Tier 2 pass on both platforms.
2. **What Omar must do:** 
   - Run the two owner checks and sign off the release notes in the tester guide (link below; about 35 min).
   - Choose the version of the iPad release (3.3.0 is the natural one). The release notes and the update pages follow it.
   - Optional: the Arabic review of the new drafts (`planning/pass-c/arabic-review/ui-strings.csv` rows 379–389, `native-strings.csv` rows 31–46).
3. **Where each thing is:**
   - PR [#800](https://github.com/omar-zarka/qariah-v2/pull/800), branch `sprint-52-qariah-ipad`.
   - Retro: `planning/retro-sprint-52.md`. Plan: `planning/sprint-52-plan.md`. Tasks: `planning/sprint-52-tasks.md`.
   - Mocks and the decision: `planning/ux/385-ipad-native/` (proposal artifact https://claude.ai/artifact/KijMfxnwcJ6fKXdDorW7zK).
   - Ayah-panel test plan and results: `planning/test-plans/sprint-52-ayah-panel.md`; evidence `planning/test-plans/evidence/`.
   - Tier 2 evidence: `~/claude/.scratch/sprint-52/tier2-android/`, `~/claude/.scratch/sprint-52/tier2-ios/`.
   - Tester guide (owner checks and the release-notes sign-off): https://claude.ai/artifact/XvwqFyjGdXV3QB5ecsneDC

## Headline

Qariah has upstream Bayaan's iPad layout on Expo SDK 58 (Pass D), the Qariah screens follow the iPad rules, and a new ayah side panel opens Tafsir, Reflections and Personal Notes beside the Mushaf. Tier 1 and Tier 2 pass on both platforms. The internal betas come from `qariah-main` after the merge.

## What landed

See the retro table. In short: Pass D (`ced2bf25f`, upstream `64f675a5d`, 137 conflicts, no lost seam), Tasks 1b–9, two base merges of `qariah-main` (`15fad050b`, `b8c91b3ae`; the held queue #749 moved to upstream's player files; the Skia #777 patch retired at Skia 2.14.0). 442 commits over `qariah-main` (95 from this sprint).

## What did not land

- The pinned profile hero at 13-inch landscape (TECH_DEBT #403) and the reader toolbar button for the panel (#404).
- No iOS check of the iPad layout by an agent: no UI driver starts on an iOS simulator with Xcode 26.6 (#407). The Android tablet emulator stood in.
- No upstream PR: the candidates are in the retro ("Deferred").

## Deferred to Sprint 53

- **Added 2026-11-08 (the divergence-audit close):** run owner case AUTH-13 on the first build that has #699 (SEM-S3, the shorter QF consent screen; owner-queue #815), and pick up the unblocked TECH_DEBT #359 (d) and (g). Detail: `planning/handoffs/handoff-divergence-audit-2026-10.md`.
- **PR [#803](https://github.com/omar-zarka/qariah-v2/pull/803)** — found after the merge, in the release-notes screenshots: the iOS Language screen and its alert said "Bayaan's Settings" (upstream keys with no Qariah override). The PR adds the overrides and a test that fails on the upstream app's name in any English or Arabic UI string. It must be in 3.2.5 before a public or production upload (the deployment-pipeline session owns 3.2.5).
- **The 3.2.5 notes** (the pipeline's release PR): the update pages are still the 3.2.3 ones, the Arabic notes are English, and the iPhone lists the Android Lite-mode line.
- **The iPad look on a real iPad** (an owner case; see below) and the fixes it finds.
- **#407** — install the iOS 26.6 simulator platform (`xcodebuild -downloadPlatform iOS`, ~8–10 GB) and try Maestro on an iPad simulator again; then run DEV-03 to DEV-09 on iOS.
- **#405** (error-screen event id), **#406** (`UIPrefersShowingLanguageSettings` on the test iPhone), **#408** (Android tablets letterbox), **#409** (tafsir range line in Arabic), **#410** (a deep link after a view-type change), **#402** (bidi cut of a name with an honorific).
- **The Arabic review** of this sprint's drafts: `planning/pass-c/arabic-review/ui-strings.csv` rows 379–389 and `native-strings.csv` rows 31–46 (Confidence `not reviewed`).
- **Upstream candidates** (none posted): the `TabletReciterHero` `details` slot, the sidebar section params, the Settings sections seam, the `userUploads` gate in `AddToCollectionSheet`, the 420 pt spread floor, the Android RTL pager start, and the ayah panel (an RFC first, with `qariah-rfc-author`).
- **The iPad release notes and the version.** This beta is 3.2.4; the iPad release needs a new version (3.3.0 is the natural one: Expo SDK 58 + a new layout). Its changelog entry and update pages wait for the owner's version choice.

## New standing rules

Folded into `CLAUDE.md` ("Standing rules"): the expo-router `Link asChild` array-style throw on SDK 58 and the mock rule; width classes are window classes; the Android tablet emulator with `wm density` as the iPad stand-in while #407 is open; a TECH_DEBT reservation must be pushed at kickoff; an SDK-upgrade sprint needs about 30 GB free; Gradle's transforms can vanish under a running daemon (`--stop` and build again).

## Review results

Per task: spec review by the controller, code review by `feature-dev:code-reviewer` (Task 8: three rounds). Whole branch: the Pass D resolutions (no High, no Medium) and a security pass (one Medium fixed). Detail in the retro.

## Boot-gate result

Tier 2 on release builds with telemetry off, the publish candidate before the last JavaScript-only commits:

- Android: Pixel 3 and Galaxy A10s — smoke 4/4, past splash, #114 surah rows, no crash marker, QP-05, QP-08 PASS; audio onset 0 underrun.
- iOS: the test iPhone (iOS 27.2) — boot gate, smoke 4/4, QP-05 to QP-08 PASS.
- Stage 2 regression: Android 11/13, iOS 13/15; the 2 failures on each were one flow fault (fixed in `49b9af183`; 2/2 on the A10s).

Final gate on the publish candidate 3.2.4 (4399) at `b8c91b3ae`: the A10s and the Pixel 3 (smoke 4/4, #114, no crash marker), the test iPhone (boot gate, smoke 4/4, PLY-06, UPG-04): PASS. UPG-01 and UPG-02 on the Pixel 3 (3.2.3 (3813) → 4399, data set D kept; first Mushaf 4.7 s): PASS.

## Owner test cases

Owner test cases for the Sprint 52 internal beta: (1) the iPad look and feel — DEV-04 to DEV-09 on a real iPad (no iPad is attached, and no agent can drive an iPad simulator, #407), about 20 min; (2) the QF sign-in, Settings and a Personal Note — QP-11 (AUTH-01, AUTH-03), the signed-in part of DEV-06, AP-16 step 7 (needs a QF account; the agents' test accounts are not set up), about 10 min; (3) the release-notes sign-off, about 5 min. About 35 min in all. Run on the RC: UPG-01 and UPG-02 on iOS (needs the store account), downloads in airplane mode (rule R8, weekly).

## Builds

Owner decision (2026-11-08): merge #800 first, then build the internal betas from `qariah-main` (the sprint branch's build number 4400 would have blocked the daily 3.2.4 betas). The deployment-pipeline session then merged #802 (the 3.2.5 notes) and tagged `v3.2.5` on `971c500d1`.

| Platform | Build | Commit | Where |
|---|---|---|---|
| iOS | 3.2.5 (4406), `com.qariah.app.beta`, QF prelive | `971c500d1` | TestFlight, Delivery UUID `10b49b0a-48cd-4e10-834d-c7e1c4f8475b` (the archive ran with `VERIFY_FIX=1`: the committed native version files read 3.2.4) |
| Android | vc4406 (3.2.5), QF prelive | `971c500d1` | Play internal track, Edit `08385802587398120297`, committed; APK `~/qariah-releases/qariah-3.2.5-4406-971c500d1.apk` |

The publish commit differs from the gated commit (`b8c91b3ae`) in app code only by `data/changelog.json` (the 3.2.5 notes, PR #802); the What's New screenshots in the tester guide show it. Fixed-in stamp: none — build 4406 fixes no filed issue that a lower build did not already carry (#749 → 3942, #763 → 3774; #777 closed). Added to `engagement.buildsToWatch`.

## External writes

- TestFlight `com.qariah.app.beta` 3.2.5 (4406) and the Play internal track vc4406 (2026-11-08). No public beta, no production, no R2, no upstream PR.
- The App Store 3.2.5 production version and the public beta belong to the deployment-pipeline session (`com.qariah.app`).
