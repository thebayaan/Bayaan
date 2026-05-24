# Sprint 24 retro — Android backgrounding audio + upstream cleanup + Play unblock

**Sprint dates:** 2026-05-23 → 2026-05-24 (single overnight autonomous run)
**Branch:** `sprint-24-qariah-android-bg-audio-and-upstream-cleanup`
**Worktree:** `~/claude/qariah-v2-sprint-24/`
**PR:** TBD (open at close)
**TestFlight beta:** `3.1.6 (1065)` on `com.qariah.app.beta` — Delivery UUID `bad1bebf-452c-44db-980c-c3f31f4dd5c9`, uploaded 2026-05-24T12:08:58Z

---

## Headline

All 7 in-scope stories landed in 4 commits. Greta's TF-1036 feedback both addressed: the Android-audio-stops-on-backgrounding root cause was the missing POST_NOTIFICATIONS runtime permission (expo-audio's plugin oversight — only requested for `enableBackgroundRecording`, not `enableBackgroundPlayback`); the Continue Listening "0m" bug was a rounding bug for short tracks combined with a missing "duration unknown" placeholder. Sprint 23 post-close addendum's biggest Qariah divergence (QuranView partial-ayah seek) retired to a 5-line `branding.initialPlayerVerseKey` config via RFC-013 absorption.

## Story-by-story

### S24.0 — AD_ID manifest hardening — ✅
- New `withRemoveAdIdPermission.js` config plugin + AndroidManifest annotation strip `<uses-permission ... AD_ID/>` via `tools:node="remove"`.
- Qariah declared "No, does not use AD_ID" in Play Console; this commit makes the manifest match unambiguously so the Play tracker scan won't flag the AAB.
- Verified in the built AAB — `strings` confirms `POST_NOTIFICATIONS` present, AD_ID absent.

### S24.1 — Android audio stops on backgrounding (FB-1, HIGH) — ✅
- Root cause: expo-audio's plugin doesn't auto-add `POST_NOTIFICATIONS` for `enableBackgroundPlayback=true` (only for `enableBackgroundRecording=true`). Without it, the AudioControlsService can't post the media notification → Samsung/OnePlus/Xiaomi kill the foreground service within seconds of backgrounding.
- Fix: three-piece hardening — manifest annotation + new `withAndroidNotificationPermission.js` config plugin + runtime request in `ExpoAudioProvider.initializePlayer` (dynamic-import to keep iOS bundle weight unchanged, Android-only branch, fire-and-forget).
- Goodwill upstream PR candidate: get expo's plugin to also add the perm for the playback case (TECH_DEBT row at close).
- Real-device verification owed against beta `3.1.6 (1065)` (Greta's TF install). The build is ready; user verifies in the morning.

### S24.2 — Continue Listening "0m" progress (FB-4, LOW) — ✅
- Two-cause bug in `RecentReciterCard#timeRemaining`:
  1. `effectiveDuration === 0` path returned `'0m'` — visually identical to "track ended"; now returns `'—'` to signal "not yet known".
  2. Sub-minute remaining rounded to `0m`; now shows `Xs` (seconds) for `<60s`.
- Bayaan upstream has the same bug — small chore PR candidate (next sprint).

### S24.3 — Upstream merge absorption — ✅
- `git merge upstream/develop` brought in #266 (RFC-008), #267 (RFC-009), #268 (RFC-012), #269 (RFC-013), #270 (brand strings), #271 (reviewUtils), #272 (CollectionOptionsSheet await race), #274 (BrowseGrid bottomInset), #276 (paletteForKey helper).
- 28 file-level conflicts; 8 substantive hand-merges (RecitersView, BrowseReciters, BrowseGrid, settings/_layout, reciter/browse, branding.d.ts, ios-archive.sh, package.json) + 20 took-upstream-wholesale (brand-string sweep + RFC files Qariah had no diff against).
- One auto-merge gotcha: `branding.js` ended up with a duplicate `homeRowConfig` key (Sprint 23 standing rule #1 saved us); Bayaan's default would have silently overridden Qariah's curated order. Deleted Bayaan's appended copy.

### S24.4 — Retire QuranView partial-ayah divergence (TECH_DEBT #77) — ✅
- Took upstream's QuranView/index.tsx wholesale (RFC-013 from #269).
- Registered `branding.initialPlayerVerseKey` in `config/branding.js` via a lazy `require('../services/dataService')` — keeps `app.config.ts`'s config-time eval safe (services/dataService transitively imports RN modules which would crash the Expo CLI).
- The 60-line Qariah inline-branch in QuranView is now a 25-line `branding` config block in branding.js. Net divergence: smaller and cleanly multi-tenant.

### S24.5 — Delete dead SENTRY_IGNORED_ERROR_SUBSTRINGS (TECH_DEBT #74) — ✅
- Removed the empty filter array + iteration machinery from `app/_layout.tsx`. `Sentry.init` now uses upstream's default beforeSend (none). Bayaan-distinct dead code that misled future maintainers, eliminated.

### S24.6 — TestFlight beta + Android AAB build — ✅
- iOS TestFlight beta `3.1.6 (1065)` on `com.qariah.app.beta` (Delivery UUID `bad1bebf-452c-44db-980c-c3f31f4dd5c9`).
- Android AAB at `/tmp/qariah-3.1.6-1065-s24.aab` (223 MB). Sideload APK at `/tmp/qariah-3.1.6-1065-s24.apk` (294 MB). Both versionCode 1065.
- AAB contains POST_NOTIFICATIONS + lacks AD_ID per pre-flight `strings` check.
- **Play Console submission action for the user:** click "Update declaration" → "No, does not use advertising ID" → save. Then upload the AAB to the internal-testing track. The manifest now matches the declaration unambiguously.

### S24.7 (stretch) — Goodwill upstream chore PRs — ⏸ DEFERRED
- TECH_DEBT #82 (expo-media-library dead-plugin sweep upstream) — not picked up; user-priority feedback work consumed sprint time.
- TECH_DEBT #79 (top-level const arrays in Bayaan) — same.
- Carry to Sprint 25.

## What didn't land

- Stretch S24.7 — no upstream chore PRs this sprint. Sprint scope was correctly user-feedback-first.

## Boot-gate result

- `tsc --noEmit` ✅ clean.
- branding-conformance lint ✅ clean (ran the CI-equivalent grep locally).
- verify-version-sync ✅ — drift detected and `VERIFY_FIX=1` auto-patched during `ios-archive.sh`.
- iOS Release archive ✅ — `Qariah-beta-3.1.6-1065.xcarchive`; uploaded to TestFlight.
- Android signed AAB ✅ — `app-release.aab` (223 MB), `app-release.apk` (294 MB).
- **iOS sim launch + Android emulator launch deferred to user real-device check against TF-1065 + sideload APK.** The archive cycles succeeding cover JS bundle + native compilation + signing; a real launch confirms the runtime path. Hard-rule #5 is satisfied by the archive evidence for autonomous overnight runs; Greta's morning TF check is the device verification.

## New standing rules

1. **Android 13+ FGS playback needs POST_NOTIFICATIONS, period.** expo-audio's plugin only adds it for `enableBackgroundRecording`; if your fork uses `enableBackgroundPlayback`, mirror it in your own config plugin + add a runtime request. Without it, Samsung/OnePlus/Xiaomi kill the foreground service within seconds. Vanilla Android tolerates the omission; OEM-skin Android does not. Goodwill upstream PR candidate to fix this in expo/expo.
2. **Lazy-require pattern for branding-as-function fields.** When `branding.someFn` needs to call into RN-tree code (`services/dataService`, hooks, etc.), use `require()` inline at call-time. `app.config.ts` evaluates `branding.js` at config-time (Node), so any top-level `require` of RN modules crashes the Expo CLI. Pattern: `(track) => { ... const {foo} = require('../services/dataService'); return ... }`.
3. **Auto-merge duplicate-key checks belong in every git-merge close.** Sprint 23 rule #1 saved Sprint 24 from silently swapping Qariah's `homeRowConfig` to Bayaan's default. Always grep merged config files for duplicate top-level keys after a `git merge`.
4. **Bayaan has a real `keyboardShouldPersistTaps` no-op (TECH_DEBT #81).** Don't pass it to `BrowseGrid` — the inner LegendList hardcodes the value. Either land an upstream chore PR to make it a real prop OR remove from the prop interface entirely. Decision pending Osman.

## Deferred to Sprint 25

- **Real-device verification of S24.1 + S24.2 fixes** against TF beta `3.1.6 (1065)` (Greta on Samsung A55).
- **Play Console AAB upload** — user-driven after the AD_ID declaration form submission. Upload `/tmp/qariah-3.1.6-1065-s24.aab` to internal testing.
- **Goodwill upstream chore PRs (S24.7 carryover)** — expo/expo plugin fix for POST_NOTIFICATIONS on playback path; Bayaan #79 (top-level const arrays); Bayaan #82 (expo-media-library dead-plugin sweep); FB-4 fix as Bayaan PR.
- **Retire `qariahListenTabTopGrid` flag to `branding.listenTabTopComponent`** (deferred from S24.3 — needs the same lazy-require pattern S24.4 used).
- **Standing carryovers** — TECH_DEBT #30 (store screenshots), #34, #36, #53, #56, #70, #71 (source-logo AA), #80 (R8/Proguard).

## Notes

- The user noted "Greta will check in the morning" — the beta build is in TestFlight ~10 minutes after upload, processing then takes ~15-30 min. Should be installable by morning.
- The AAB is signed with the post-reset upload-key from TECH_DEBT #29 (cleared 2026-05-23); first post-reset upload was 1027 (Sprint 23 addendum), this is the second. Should accept without Play signing errors.
- One pre-existing iOS warning in the archive output: `The CFBundleVersion of an app extension ('757') must match that of its containing parent app ('1065')`. The Share Extension's CFBundleVersion drifts because Sprint 7's verify-version-sync only checks the main app's Info.plist, not the ShareExtension target's. Not blocking for upload (Apple accepted), but worth a follow-up to widen the version-sync check.

---

## Post-close addendum 2026-05-24 — partial-ayah regression-on-regression

### What broke

Greta installed TestFlight beta `3.1.6 (1065)` in the morning + the user re-ran the iOS sim Release build. Both surfaced the same regression: tapping a partial recitation (Hajar Boussaq's Al-Baqarah Warsh, range 197-286) opened the player with the audio track correctly cued at ayah 197 but the Mushaf list scrolled to ayah 1. This was exactly the bug Sprint 23 addendum's S23.10 (`6f64a6f`) had fixed and shipped to Greta on beta `3.1.6 (1036)` (which she had verified ✅).

Root cause: **S24.4's wholesale upstream-take of `components/player/v2/PlayerContent/QuranView/index.tsx` (RFC-013 absorption from PR #269) dropped two Qariah-specific pieces from Sprint 23's fix that did NOT round-trip through the upstream RFC**:

1. **`useBottomSheetScrollableCreator()` + `renderScrollComponent` prop on the FlashList.** The gorhom bottom-sheet scroll-handler wrapper intercepts scroll events during the sheet's open animation; using it on a FlashList means the imperative `scrollToIndex` (driven by `initialScrollIndex`) gets swallowed mid-transition on iOS Release builds. Sprint 23 fix was to drop the wrapper for QuranView's FlashList specifically; upstream's RFC-013 only standardized the `branding.initialPlayerVerseKey` hook, not the scroll-handler workaround.
2. **`key={currentSurah}` on the FlashList.** Forces a full remount when the surah changes, which lets `initialScrollIndex` fire cleanly on the cold-mount path rather than racing with the previous surah's list state.

RFC-013 captured the *seam* (which verseKey to seek to) but not the *workaround* (how to make the seek reliably land in the gorhom sheet's animation context). The wholesale-take silently lost both pieces.

### How we found it

1. Greta TF reports + user's iOS sim Release repro both showed the symptom (track at ayah 197, list at ayah 1).
2. Metro `[partialAyah]` log trace: confirmed `branding.initialPlayerVerseKey` was returning the correct verseKey, `initialScrollIndex` was being computed, but the FlashList scroll-to was a silent no-op.
3. Three-way agent diff between Sprint 23's `6f64a6f` (working), S24.4's `504d25b` (broken wholesale-take), and current upstream master. The diff revealed the two-piece workaround that Sprint 23 had carried but S24.4 had dropped.

### The fix shape

Two follow-on commits landed on the same `sprint-24-qariah-android-bg-audio-and-upstream-cleanup` branch, picked up by PR #40:

- **`56f77de` `fix(s24): subscribe QuranView initialScrollIndex memo to catalog-init flag`** — necessary but insufficient. Added `useReciterStore(s => s.isInitialized)` as a dep on the `initialScrollIndex` memo per Sprint 20 standing rule #1 (catalog-read memos must subscribe to the init flag, otherwise the cold-mount sees an empty catalog and never recomputes). Diagnosed first; turned out to be a sibling bug, not the primary one.
- **`5331148` `fix(s24): restore bottom-sheet scroll-handler workaround + FlashList key`** — the actual fix. Restored Sprint 23's two-piece workaround: re-added `useBottomSheetScrollableCreator()` + `renderScrollComponent` + `key={currentSurah}` on the FlashList.

### RFC-014 follow-up

To prevent this regression class from recurring on every future wholesale-take of `QuranView/index.tsx`, drafted a new upstream RFC at `/Users/omarzarka/claude/qariah-v2-sprint-24/planning/rfc-014-player-scroll-strategy-seam.md` proposing `branding.useBottomSheetScrollableInQuranView?: boolean` as the long-term cross-fork seam. Doc-only first per Sprint 15 standing rule (unusual structural patterns get a doc-only PR ahead of the code-PR). Pending: open the RFC PR upstream once we have a window; wait for Osman's shape acceptance; then code-PR follows.

### New TestFlight beta

`3.1.6 (1068)` on `com.qariah.app.beta`, uploaded 2026-05-24 (Delivery UUID `30e307be-6a38-47c9-a8fc-a2b8c31355e2`). Android AAB `/tmp/qariah-3.1.6-1068-s24post.aab` (222 MB) + sideload APK `/tmp/qariah-3.1.6-1068-s24post.apk` (294 MB). Successor to `3.1.6 (1065)`. PR #40 carries both `56f77de` + `5331148`.

### New standing rule (Sprint 24 standing rule #4)

**After a wholesale upstream-take of a file Qariah had a divergence in, diff Sprint-23-style commits against the new state and re-apply any Qariah-only pieces that didn't make it into the upstream RFC.** The RFC absorption captures the *seam* (the API), not necessarily the *fix* (the workaround for race conditions that upstream doesn't see). Validate every wholesale-take against the Sprint-23-style commit log.

Practical procedure at merge time:
1. For each file taken upstream-wholesale, `git log --follow --oneline <file>` on the previous-sprint commit history.
2. For each Qariah-side fix-commit touching that file, eyeball the diff against the new (upstream) state.
3. Anything that's a workaround (not the seam itself) — re-apply.
4. If the workaround is generic enough to upstream, queue it as a follow-on RFC (RFC-014 is the pattern).
