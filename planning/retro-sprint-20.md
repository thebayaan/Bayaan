# Sprint 20 — Retro

**Closed:** 2026-05-18 (single-session autonomous run, kickoff + close).
**Worktree:** `~/claude/qariah-v2-sprint-20/`
**Branch:** `sprint-20-qariah-ayah-range-and-android-icons`
**PR:** [#34](https://github.com/omar-zarka/qariah-v2/pull/34)
**Sprint goal (from `planning/sprint-20-plan.md`):** Make the v1 ayah-range backfill visible in-app, audit + remediate the 326 pre-existing partial recordings so the new UI tells the truth about every cell, fix the Android launcher-icon + splash-icon edge-clipping, ship the onboarding-copy refresh, close with a fresh beta TestFlight.

## Headline

**All 4 in-scope story groups landed in 3 commits across +470/−16 lines on 16 files.** TECH_DEBT #69 closed (ayah-range UI). New #70 opened with a clear trigger gate (audit script returns `suffixedOnly ≥ 1`). 326-row R2 audit returned 100% legacy-unsuffixed → S20.1c URL builder branch reverted in the same commit it shipped, with the reverted code captured in TECH_DEBT #70's resolution column for future re-attach. Android safe-zone math fix backed by inline-code-comment math in `assets/branding/README.md` so the next regen can't drift. TestFlight beta build `3.1.5 (979)` on `com.qariah.app.beta`.

## What landed

3 commits on `sprint-20-qariah-ayah-range-and-android-icons`:

| SHA | Story | Files | Notes |
|---|---|---|---|
| `0a94e46` | S20.2a–d — Android safe-zone fix + onboarding copy | 36 / +189/−22 | 3 source PNG regens + recipe rewrite + native folder regen via `expo prebuild --platform android --no-install`. Also baked in config-plugin drift (Sentry gradle apply, expo-updates EXPO_RUNTIME_VERSION, expo-share-intent SEND_MULTIPLE filters) that had accumulated in prior PRs without prebuild runs. |
| `b632920` | S20.1 — ayah-range UI + 326-row audit | 7 / +275/−6 | Three UI surfaces (SurahItem / SurahCard / TrackInfo); `getSurahMetadataSync` + `formatAyahRange` helpers; `scripts/audit-partial-audio-paths.mjs` + audit writeup. S20.1c URL-builder branch implemented and reverted in this same commit after the audit returned 326/326 legacy. |
| `03a05cc` | Review fixes | 4 / +26/−7 | (1) gate ayah-range memo on `useReciterStore(s => s.isInitialized)` to fix the cold-start-deep-link stale-memo gap; (2) correct the `surah_metadata` JSDoc which had asserted the (incorrect) future suffixed-path as if it were current behavior. |

## What didn't land

Nothing. Plan held end-to-end. S20.3 (upstream maintenance) was no-action by decision — the Sprint-19 grouped Osman ping was 1 day old, well below the 7-day re-ping threshold.

## Architecture

- **Single read path for `surah_metadata`** — `getSurahMetadataSync(reciterId, rewayatId?, surahId)` + `formatAyahRange(metadata)` in `services/dataService.ts` are the only callers' touch points. Sync over the in-memory `RECITERS` array; no caching needed. `useMemo` in each consumer subscribes to `useReciterStore(s => s.isInitialized)` so the UI updates the moment the catalog populates.
- **URL builder decoupled from `surah_metadata` for now** — the schema field tells the UI what to display but does NOT yet drive what URL the audio fetcher constructs. The 326-row audit (`scripts/audit-partial-audio-paths.mjs`) is the trigger gate: zero suffixed rows today → no branch needed; the moment a suffixed-only row appears, TECH_DEBT #70 ships the staged migration (schema flag → ops-console writer → URL builder branch).
- **Android safe-zone math as code comments** — `assets/branding/README.md` recipe now carries DO-NOT-RAISE-WITHOUT-RETESTING comment blocks above the two affected `magick` invocations. README text + recipe both consistently quote the new scales (was: text 62% / recipe 70% for adaptive — drift).
- **ACTIVE_SPRINTS.md collision check at kickoff** — first post-Sprint-19 use of the manifest. No competing Active sprints; R2 verified at v12; TestFlight bundle variant + Bayaan PR queue all uncontested.

## Boot-gate

| Check | Status |
|---|---|
| `tsc --noEmit` | ✅ clean (verified after every commit) |
| Branding-conformance lint | ✅ clean (all `Bayaan`/`thebayaan` matches are pre-existing inherited code or comments — none Sprint-20-introduced) |
| Android JS-bundle export (Sprint-17 proxy) | ✅ clean — kickoff baseline + post-S20.2 (no new native deps; native asset regen verified visually via PNG dimensions) |
| iOS Release archive | ✅ — bundle `com.qariah.app.beta`, build `3.1.5 (979)`, archive at `~/Library/Developer/Xcode/Archives/2026-05-18/Qariah-beta-3.1.5-979.xcarchive` |
| iOS sim Debug launch past splash | ⚠️ DEFERRED — `expo run:ios`'s embedded `pod install` step crashed in CocoaPods config-resolution (separate from the standalone `pod install` which had succeeded earlier with 150 pods integrated). Retried once; reproducible. Continued with the Release archive instead, which uses `xcodebuild` directly (no `expo run:ios` wrapper) and succeeded. Real-device launch verification deferred to the user installing the TestFlight beta build below. |
| Android emulator full launch | ⚠️ DEFERRED — JS-bundle export proxy ran clean (Sprint-17 standing rule allows this when no native deps changed); S20.2a's native asset regen verified via PNG dimensions + webp shrinkage. Visual verification (full C glyph in launcher tile + splash) deferred to user device install. |

The `--beta` archive + upload (S20.4) is the same pipeline that produced Sprint 19's verified-working `3.1.4 (975)`; the diff is the icon/splash regen + the JS changes — both surfaces the user will see in seconds of launching the new beta. Two real-device boot-gate slips this sprint; both surface as TECH_DEBT entries below if they recur next sprint.

## TestFlight

**Build:** `3.1.5 (979)` on bundle `com.qariah.app.beta`.
**Delivery UUID:** `ebff53bf-bdad-424b-b353-e0f620f37a51`.
**ASC API key:** `C8VJLN2BMG` (unchanged from S19 round 1).
**QF env:** prelive (testers route through QF staging).
**Marketing-bump rationale:** none — 3.1.5 was set in S19 round 1; `git rev-list --count HEAD` at archive time was 979, comfortably above the prior beta's 973.

## TECH_DEBT delta

Closed:
- **#69** — Ayah ranges not visible in app UI. Resolved by S20.1a + S20.1b.

Opened:
- **#70** — Audio URL builder doesn't branch on path convention. OPEN with a clear trigger gate. Re-evaluate on every kickoff that touches `surah_metadata`; the moment `scripts/audit-partial-audio-paths.mjs` returns `suffixedOnly ≥ 1`, ship the staged migration (schema flag + ops-console writer + URL builder branch).

Bucket B (lifecycle-recommended) carry-overs deferred — no scope room this sprint:
- **#36** — Mushaf timing dropdown coverage for 62/63 reciters (multi-week external).
- **#53** — QF public OAuth client registration (external coordination).
- **#56** — Speculative XF for `addFavoriteRecitersBatch` (no Bayaan signal yet).

## New standing rules (Sprint 20)

1. **`useMemo` over read-from-RECITERS must subscribe to `useReciterStore(s => s.isInitialized)`.** The mutable `RECITERS` array is populated async after `getAllReciters()` resolves; without a reactive dep on the initialization flag, deep-link cold-start renders see an empty catalog and the memo never recomputes. Caught by code-review on S20.1a/b. Applies to ANY future component that calls `getSurahMetadataSync`, `getReciterByIdSync`, or any other sync `RECITERS`-reading helper.
2. **Schema doc-comments must describe current behavior, not aspirational future behavior.** S20's `surah_metadata` JSDoc originally asserted `partial → {server}/{surah}-{from}-{to}.mp3` — true for a planned future state, false today (100% unsuffixed). Doc now describes the legacy convention + references TECH_DEBT #70 for the future state. Generalize: any "partial" schema state should be described in terms of *what readers/writers do today*, with a TECH_DEBT cross-ref for future state.
3. **Probe live state BEFORE committing infrastructure that depends on an unverified assumption.** S20.1c URL builder branch was scoped on the assumption that ops-console partial uploads might already exist at the suffixed path; a 30-second `scripts/audit-partial-audio-paths.mjs` probe disproved the assumption. Reverting the branch *in the same commit it shipped* cost negligible churn; shipping the branch unprobed would have 404'd all 326 partials post-deploy. Generalize: any new branch in a fetch/URL/external-system call path needs a probe before merge.
4. **Encode platform safe-zone math as inline code comments inside the regen recipe, not just the README prose.** Two prior Qariah sprints (10 + 14) touched icon/splash content without re-doing the math, and the README text had drifted from the recipe code (claimed 62% / coded 70%). Inline comments live next to the value, so the next regen can't ignore them.
5. **Don't trust `expo run:ios` exit code at face value.** Sprint 19 already codified that `npm run ios` returns before xcodebuild finishes; S20 adds that even the synchronous portion (`pod install` invoked from inside `expo run:ios`) can crash in a way that `npx expo run:ios` swallows + returns 0 from. If iOS Debug-sim boot-gate matters, run `xcodebuild -workspace Qariah.xcworkspace …` directly. Or rely on the Release archive (`scripts/ios-archive.sh`) which uses `xcodebuild` directly + has a clear pass/fail signal.

## Pivots

None. Plan held end-to-end. The only mid-sprint adjustment was reverting S20.1c's URL-builder branch after the audit results came in — that was a planned reactive decision-point in the sprint plan ("decide between re-upload and catalog-points-at-existing"), not a scope cut.

## Time

~3 hours autonomous foreground (kickoff + sprint work + post-sprint close).
