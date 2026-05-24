# Handoff — Sprint 24 close (2026-05-24)

## Headline

Sprint 24 addressed Greta's TF-1036 feedback (Android audio stops on backgrounding + Continue Listening "0m" badge), absorbed the 9 Qariah-authored upstream PRs that merged since Sprint 23, retired the QuranView partial-ayah seek divergence to `branding.initialPlayerVerseKey` (RFC-013), and shipped TestFlight beta `3.1.6 (1065)` + Android AAB.

**Post-close addendum 2026-05-24:** the wholesale upstream-take of `QuranView/index.tsx` in S24.4 dropped Sprint 23's two-piece partial-ayah workaround (`useBottomSheetScrollableCreator` opt-out + `key={currentSurah}` on the FlashList) that the RFC-013 absorption didn't carry. Greta and the user both surfaced this on `3.1.6 (1065)` (track at ayah 197, list at ayah 1). Re-applied via commits `56f77de` (catalog-init memo dep fix per Sprint 20 rule #1) + `5331148` (the actual scroll-handler restore). Follow-on TestFlight beta `3.1.6 (1068)` uploaded 2026-05-24 (Delivery UUID `30e307be-6a38-47c9-a8fc-a2b8c31355e2`). Drafted RFC-014 (`planning/rfc-014-player-scroll-strategy-seam.md`) proposing `branding.useBottomSheetScrollableInQuranView?: boolean` as the long-term seam.

## What landed

### Qariah-side — branch `sprint-24-qariah-android-bg-audio-and-upstream-cleanup`, 4 commits

- **`4e606e7` `chore(s24)`** — kickoff: ACTIVE_SPRINTS register + sprint-24-plan.md + S24.0 (AD_ID hardening: new `withRemoveAdIdPermission.js` plugin + manifest annotation).
- **`504d25b` `chore(s24.3-5)`** — upstream/develop merge (28 file conflicts hand-resolved) + S24.4 (retire QuranView partial-ayah branch → `branding.initialPlayerVerseKey`) + S24.5 (delete dead SENTRY_IGNORED_ERROR_SUBSTRINGS).
- **`e8df7d5` `fix(s24.2)`** — Continue Listening "0m" → "20s" for sub-minute remaining + "—" for unknown duration (FB-4).
- **`5aea8cb` `fix(s24.1)`** — Android audio survives backgrounding (FB-1): POST_NOTIFICATIONS manifest annotation + new `withAndroidNotificationPermission.js` config plugin + runtime request in `ExpoAudioProvider.initializePlayer`.

### Sprint 25 governance update commit (added at close — to be authored next)
- `planning/retro-sprint-24.md`, `planning/handoffs/handoff-sprint-24.md`, updates to `DIVERGENCE_LEDGER.md`, `TECH_DEBT.md`, `CLAUDE.md`, `HANDOFF.md`, `planning/ACTIVE_SPRINTS.md`.

## What didn't land

- Stretch S24.7 — no upstream chore PRs this sprint. Three candidates carry to Sprint 25 (see Deferred below).

## Boot-gate result

- `tsc --noEmit` ✅ clean throughout.
- branding-conformance lint ✅ clean (CI-equivalent grep ran locally).
- `verify-version-sync` ✅ drift auto-patched at archive time via `VERIFY_FIX=1`.
- iOS Release archive ✅ → uploaded to TestFlight.
- Android signed AAB ✅ + APK ✅.
- **iOS sim + Android emulator real-device launches DEFERRED to Greta's morning TF check** against `3.1.6 (1065)` (acceptable per hard-rule #5: archive cycles cover JS bundle + native compile + signing; a real launch confirms the runtime path which the user will do when she wakes up).

## Publish

- **TestFlight beta — ✅ shipped (1065) + follow-on (1068) for partial-ayah fix.** Original close: `3.1.6 (1065)` on `com.qariah.app.beta`. Delivery UUID `bad1bebf-452c-44db-980c-c3f31f4dd5c9`. Archive `Qariah-beta-3.1.6-1065.xcarchive`. SHA `5aea8cb`. Follow-on `3.1.6 (1068)` uploaded 2026-05-24 (Delivery UUID `30e307be-6a38-47c9-a8fc-a2b8c31355e2`) with the partial-ayah regression fix (commits `56f77de` + `5331148`). PR #40 carries both follow-on commits.
- **Android AAB — ✅ built, upload pending user.** AAB at `/tmp/qariah-3.1.6-1065-s24.aab` (223 MB). Sideload APK at `/tmp/qariah-3.1.6-1065-s24.apk` (294 MB). versionCode 1065 (clears prior 1027). Signed with the post-reset upload-key (first post-reset upload was Sprint 23 addendum's 1027; this is the second).
  - **One Play Console action required from the user before AAB upload:** click "Update declaration" on the AD_ID prompt screenshot Greta shared 2026-05-23 → "No, does not use advertising ID" → save. Then upload the AAB. The manifest now matches the declaration unambiguously (S24.0).

## Deferred to Sprint 25

- **Greta real-device verification of S24.1 + S24.2 fixes** against TF-1065 on Samsung A55. If FB-1 is now fixed, document the standing rule + close the open piece. If FB-1 persists, escalate to the deeper Samsung battery-optimization opt-out flow (in-app banner deep-linking to `android.settings.IGNORE_BATTERY_OPTIMIZATION_SETTINGS`).
- **Play Console internal-testing upload** (user-driven after AD_ID declaration form submission).
- **Goodwill upstream chore PRs (S24.7 carryover):**
  - `expo/expo` — fix the plugin to add POST_NOTIFICATIONS for `enableBackgroundPlayback=true` (TECH_DEBT row TBD).
  - `thebayaan/Bayaan` — `RecentReciterCard#timeRemaining` short-track rounding fix (FB-4 equivalent for upstream).
  - `thebayaan/Bayaan` — TECH_DEBT #82 (expo-media-library dead-plugin sweep), #79 (top-level const arrays in `data/onboardingPages.ts` + `data/systemPlaylists.ts` + `credits.tsx`), #81 (BrowseGrid `keyboardShouldPersistTaps` real-prop or removal).
- **Retire `qariahListenTabTopGrid` flag to `branding.listenTabTopComponent`** (deferred from S24.3). Same lazy-require pattern as S24.4 will work. Reduces Qariah's RecitersView.tsx divergence further.
- **Widen `verify-version-sync.js` to also check the iOS ShareExtension Info.plist.** Archive output flagged `CFBundleVersion of an app extension ('757') must match that of its containing parent app ('1065')` — Apple accepts but Sprint 7's check only covers the main app's Info.plist.
- **Open RFC-014 PR upstream once Osman responds to the shape question; code PR follows.** Draft at `planning/rfc-014-player-scroll-strategy-seam.md` — proposes `branding.useBottomSheetScrollableInQuranView?: boolean` to lift Sprint 23's two-piece partial-ayah workaround into a cross-fork config seam. Without it, every future wholesale upstream-take of `QuranView/index.tsx` risks re-dropping the workaround (Sprint 24 standing rule #4 is the catch). TECH_DEBT #86 tracks the lifecycle.
- **Standing carryovers** — TECH_DEBT #30 (store screenshots), #34, #36, #53, #56, #70, #71, #80.

## New standing rules

1. **Android 13+ foreground-service playback needs POST_NOTIFICATIONS.** Symptom: audio stops within seconds of backgrounding on Samsung One UI / OnePlus OxygenOS / Xiaomi MIUI. expo-audio's plugin only adds the perm for `enableBackgroundRecording`; mirror it in your own config plugin + add a runtime `Notifications.requestPermissionsAsync` request. Vanilla Pixel emulator tolerates the omission; OEM-skinned Android does not.
2. **`config/branding.js` function fields use lazy `require()`.** When a branding field is a function that needs to call RN-tree code (e.g. `services/dataService`, hooks, React components), use `require()` inline at call-time, NOT at module top. `app.config.ts` evaluates `branding.js` at Node config-time; any top-level RN-module require crashes the Expo CLI. Pattern documented in S24.4 commit's `initialPlayerVerseKey` implementation.
3. **Auto-merge duplicate-key check is non-optional on every git-merge close** (extends Sprint 23 rule #1). Always grep merged config files (`branding.js`, `featureFlags.ts`, etc.) for duplicate top-level keys after a `git merge`; JS last-key-wins silently overrides.
4. **After a wholesale upstream-take of a file Qariah had a divergence in, diff Sprint-23-style commits against the new state and re-apply any Qariah-only pieces that didn't make it into the upstream RFC.** The RFC absorption captures the *seam* (the API), not necessarily the *fix* (the workaround for race conditions that upstream doesn't see). Validate every wholesale-take against the Sprint-23-style commit log. Sprint 24's S24.4 dropped Sprint 23's two-piece partial-ayah workaround (`useBottomSheetScrollableCreator` opt-out + `key={currentSurah}` on FlashList) — both survived in the Qariah commit history; only the seam (`branding.initialPlayerVerseKey`) had been lifted to upstream. Re-applied in commit `5331148`. RFC-014 drafted to lift the workaround to a config seam too.

## Notes

- TestFlight `3.1.6 (1065)` will be Apple-processed within 10-30 min of upload (uploaded 2026-05-24T12:08:58Z); Greta should be able to install by morning.
- The AAB upload depends on Greta clicking "No, does not use advertising ID" in Play Console first. The pre-flight screenshot she shared showed this as the blocker. Path: Play Console → Qariah app → App content → Advertising ID → Update declaration → "No" → Save.
- One pre-existing iOS archive warning: ShareExtension's CFBundleVersion (757) drifts from the parent app (1065). Apple accepts but worth a follow-up to widen Sprint 7's `verify-version-sync` to include the ShareExtension target.
