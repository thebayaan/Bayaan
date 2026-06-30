# Handoff — Sprint 39 (Backlog burndown)

**Closed 2026-06-30.** Autonomous via `qariah-sprint-run`. Branch `sprint-39-qariah-backlog-burndown`, worktree `~/claude/qariah-v2-sprint-39`, base `qariah-main @ 49d4c6bd` (post-#250). PR: pending (owner-merge-gated). Full detail: `planning/retro-sprint-39.md` + `planning/sprint-39-plan.md`.

## State at close

- **GitHub issues: 41 → 27 open.** 14 closed with evidence this run; ~6 more set to auto-close via `docs/operations/triage-state.md` once their build goes quiet.
- **PR #250 (Sprint 38) MERGED** to `qariah-main` (`49d4c6bd`) as the GATE-1 unblock — carries `deferNonCriticalBootServices`, the >30s doze-drop, the #234 in-sheet discoverability half, and the frame-lineage Play classifier.
- **1 code fix on the sprint branch:** #104 (notification-permission-denied background-playback guidance). **#234 (Arabic-only hint) was built then DROPPED** (owner decision 2026-06-30) → re-captured as an upstream Mushaf↔Listen **consistency FR** (`planning/fr-mushaf-listen-consistency.md`, TECH_DEBT #166, folds in #56); S39.3 reverted (`bdfdaf1a`). tsc/jest/branding/code-review all green.
- **#104 device-verified on the Pixel 3** (release APK) at the owner's follow-up — see "Device verification" at the foot of this doc.
- **INTERNAL BETA PUBLISHED both platforms — `3.1.8 (1521)`** (2026-06-30, owner-directed, post-#234-drop): iOS `com.qariah.app.beta` TestFlight Delivery UUID `fb9c35e6-0945-4135-acb2-cf22ac6f3782`; Android `com.qariah.app` Play **internal** track Edit `13893017272101006820`, versionCode 1521 (clears the S38 1519/1518 floors). Carries #104 + #250's `deferNonCriticalBootServices` cold-start defer. Open beta / prod promote remain the owner's separate call (per the launch-readiness gate). `ios/ExportOptions.beta.plist` is gitignored — copied from the main checkout into the worktree to archive (note for future worktree publishes).
- **Commits:** `b5beb5d3` kickoff · `7296462f` ledger · `349a2ff6` #104 · `53fcceab` #234 (reverted) · `79bd6410` review-fixes · `bdfdaf1a` revert #234.

## What closed (14)

- **v1 Flutter** (not v2): #85, #201, #231.
- **Fixed:** #55 (PR #62).
- **Not-a-bug / artifact:** #110, #115, #188 (ios-first-ayah data-correct, S35.4), #174 (`app_opened` warm-resume denominator artifact).
- **Stale / superseded build:** #159 (build 1305, watchdog-covered), #197 (members #59/#69 closed), #195/#196/#206/#219 (tiny-denominator release-health on non-shipping builds).

## Auto-close set (ledger-driven — `triage-state.md`)

- **Fixed-in (close on confirmed quiet):** #164 (fixed-in:1345 lazy-open), #165 (fixed-in:1361 Redmi H3 freeze), #186 (fixed-in:1361 deeplink #225), #213 (fixed-in:1361).
- **Resolve on the S39 beta** (carries #250 defer): #71, #109, #112, #218, #221 — the boot-batch-straggler cold-start members.
- **Umbrellas kept open:** #185 (bg-audio-kill, until #168/#213/#237 quiet), #187 (cold-start-hang, until members close + #223 repro'd), #184 (js-thread-freeze, closes when #165 closes).

## Deferred

- **#223** cold-start `catalog-fetch-start` — NOT a blocking-fetch bug (S39.1 trace); needs a device repro. TECH_DEBT #165. Fix-when-repro'd: hard-timeout wrapper on `getAllReciters()`, NOT `{allowStale}`.
- **#247** upstream sync — 31-conflict merge, negligible new content, needs a real-device verification beta. Commented; resolve at a dedicated upstream-sync kickoff.

## Owner-owed (closes most of the remaining 27)

1. **Merge the Sprint 39 PR (#251).** Still owner-merge-gated.
2. **Promote a healthy v2 build → prod** — master lever: closes Play "won't open" #100/#108/#113/#116/#211, voids release-health gates, kills the v1 crash rate, clears #155/#160. Owner deferred "until enough testing feedback" (2026-06-30) — the 1521 internal beta is the vehicle to gather it.
3. ✅ **DONE — internal beta `3.1.8 (1521)` published both platforms** (2026-06-30, owner-directed): iOS `com.qariah.app.beta` UUID `fb9c35e6-0945-4135-acb2-cf22ac6f3782` + Android Play **internal** Edit `13893017272101006820`. Physical-device boot-gate also DONE (Pixel 3 — see Device verification). Cold-start members #71/#109/#112/#218/#221 auto-close once the build goes quiet.
4. **Samsung A-series repro** → #54/#168/#237 (TECH_DEBT #126) + **#223** (TECH_DEBT #165). Owner: no A-series device on hand + never repro'd when they had one → the 1521 **internal + open beta** is the field-repro path (get the build onto real A-series users).
5. **Play reply to #120** — Spanish reply DRAFTED + documented on the issue (Repeat feature + stability-fix-in-beta + open-beta opt-in link). Owner to paste in Play Console (the upload SA lacks the "Reply to reviews" permission → API 403; granting it enables auto-reply).
6. **Dedicated upstream-sync pass** → #247. Owner deferred to the **next sprint** (2026-06-30 — already a lot of changes in flight).

## Open threads / next kickoff inputs

- The 27 open issues partition into: 5 owner-promote-gated (Play won't-open), 3 Samsung-device-gated (#54/#168/#237), the ledger auto-close set (#71/#109/#112/#218/#221 + #164/#165/#186/#213), 3 umbrellas (#184/#185/#187), #223 (device-repro), #247 (upstream pass), #120 (owner reply), #104 (close on PR merge), #234 (closed → upstream consistency FR, TECH_DEBT #166), #244 (pinned digest — never close).
- The cold-start cluster's genuine residual = **#223 only**, device-repro-gated. Everything else in the cluster resolves on #250's defer reaching testers.
- Pairs with TECH_DEBT #157 (no low-end device in the regression matrix) + #140 (Samsung One UI 7 repro gap) — the recurring "we own no slow/S-class device" blind spot.

## Device verification (2026-06-30, owner follow-up — Pixel 3 `8BNX1CU9Z`, Android 12, RELEASE APK `qariah-3.1.8-1519-bdfdaf1a.apk`)

Built the post-#234-revert branch to a signed release APK; clean-installed on the Pixel 3.

**Regression (full path) — PASS:** past splash → onboarding (branding correct) → sign-in skip → **Listen tab renders with live catalog** (Browse by Rewaya: Warsh/Qalun/Al-Susi with Arabic glyphs + reciter counts; Browse by Country with silhouettes; Full Quran) → Warsh reciter list (21) → **single-rewaya reciter profile surah list RENDERS (#114), not skeleton** (Chaima Belmerabta, Warsh·Murattal: JUZ 1 "2. Al-Baqarah · ayahs 183–186", JUZ 4 "4. An-Nisa · ayahs 119–124" — also confirms the Sprint-20 ayah-range labels) → tap surah → **audio plays** (media-session `state=3`, transport controls) → media foreground-service notification posts (`expo_audio_channel`, `mFgServiceShown=true`) → relaunch restores Continue Listening. Zero FATAL / SIGABRT / SIGSEGV.

**#104 focused test — PASS (all four behaviors).** Note: POST_NOTIFICATIONS is an Android-**13+** runtime permission; the Pixel 3 is Android **12**, so the denial was forced via the Settings master "All Qariah notifications" toggle (which makes `getPermissionsAsync()` return `denied`, the exact condition #104 keys off).
1. **Negative** — notifications enabled → **no** Alert (no false-positive nag).
2. **Positive** — notifications disabled + relaunch → Alert **"Allow notifications to play in the background"** with the exact `showNotificationsBlockedGuide()` copy + NOT NOW / OPEN SETTINGS.
3. **OPEN SETTINGS** → deep-links to Qariah's App-info page (`Linking.openSettings()` confirmed).
4. **Once-only guard** — relaunch with notifications still blocked → Alert does **not** re-show (`notificationsPromptShown` persisted; not a nag).

**Caveat carried forward:** the #104 *natural* trigger (the Android-13+ runtime POST_NOTIFICATIONS denial) was exercised via an equivalent forced-denied state on Android 12, not on a real Android-13+ device. The logic path is identical (`getPermissionsAsync().status === 'denied'`), so this is a faithful test; a final confirmation on a real Android-13+ device (e.g. the Samsung A-series, or a cloud Android-13+ device) is a nice-to-have, not a blocker. Device left clean (notifications re-enabled).
