# Handoff — Sprint 47 (Pass C: Expo SDK 57 and the Arabic UI, then the link and reader set)

## Status

**Close-out written 2026-10-19.** All 14 tasks are done, Tier 1 is green, and both whole-branch reviews found no High
finding. Tier-2 release gate: <TIER2>. Betas: <BETAS>. PR
[#628](https://github.com/omar-zarka/qariah-v2/pull/628) is open.

**What Omar must do:**
1. **Test the betas** with the owner cases below (<OWNER-CASES>).
2. **Decide the GATE 2 items** (section "Owner decisions"): the reciter header counts (#306), the native-speaker
   review (#308), and the "USA" fix in the live catalog.
3. **Review and merge PR [#628](https://github.com/omar-zarka/qariah-v2/pull/628)** with a merge commit (never a
   squash). The merge closes GitHub #580.
4. **Upstream candidates:** nothing was posted upstream, and no draft was written. I can write the drafts in
   `planning/upstream-drafts/sprint-47/`. Reply "go".

**Where:**
- Branch `sprint-47-qariah-pass-c`; PR [#628](https://github.com/omar-zarka/qariah-v2/pull/628).
- Plan `planning/sprint-47-plan.md`; tasks `planning/sprint-47-tasks.md`; merge notes
  `planning/sprint-47-merge-notes.md`; survival audit `planning/sprint-47-merge-audit.md`; retro
  `planning/retro-sprint-47.md`.
- Evidence: Tier 1 `~/claude/.scratch/sprint-47/tier1/`; Tier 2 `~/claude/.scratch/sprint-47/tier2/`; the R2 write
  `~/claude/.scratch/sprint-47/task9/write.log`; the #285 work `~/claude/.scratch/sprint-47/task12/`.
- Divergences: `DIVERGENCE_LEDGER.md` → the sections "2026-10-19 — Sprint 47 Pass C: …" (the merge section first).
- Debt: `TECH_DEBT.md` → "Sprint 47 additions (2026-10-19)" (#301–#309) and "2026-10-19 additions (Sprint 47 Task
  12)" (#300).

## Headline

Pass C is in the sprint branch with a merge commit (`5b63e227` of upstream `91c63554`): Expo SDK 57, React Native
0.86.3 and upstream's Arabic UI, with Qariah's own Arabic text, Arabic reciter names and bios (bundled and live
catalog v89), the link and reader fixes (#281, #282; #283 by upstream), the widget Play position (#285) and the queue
insets (#295).

## What landed

PR [#628](https://github.com/omar-zarka/qariah-v2/pull/628): 294 commits in `863bde79..2dbd1cc8` (64 of them are
Sprint 47 commits; the rest come from upstream), 854 files changed, +64,256 / −12,305 lines. Detail:
`planning/retro-sprint-47.md` → "What landed". Commits after the merge, in order: `9f6633ab`, `943cdf16` (merge notes,
survival audit); `1506fea5`, `bb284977`, `845839d4`, `3776977f`, `90d5da75`, `da60bd8a` (native, #291–#293);
`1daf3302`, `e74ba9de` (adhkar gates); `9664b3b3`..`eead2c25` (the `qariah` namespace, the overrides, the app name);
`7c6f4c63`, `811d6c1e`, `8fd0d488` (native Arabic); `81772e35`..`7fb2b3ad`, `4b1cb6c9` (catalog Arabic, live v89);
`51ad326a`, `e5359b24`, `945d548c`, `36a25a40`, `78ad0959` (links); `1a396914`, `7d3ea786`, `6d06233d`, `550a3cb2`
(analytics); `33634c36`, `911c44c9`, `9d00a782` (#285); `436745a0`, `9f41efc8` (#295, #284); `14841fe2`, `2dbd1cc8`
(review fixes).

## What did not land

- **Ops-console fields** for `name_arabic` / `bio_ar` (#301, separate repository).
- **Some Arabic gaps** (#304, #305): a few rewayah names and widget strings stay English in Arabic mode.
- **Upstream posts and drafts:** none (see "Deferred", item 4).

## Owner decisions (GATE 2)

- **(a) #306 — the reciter header counts.** Upstream's editorial header shows "45 surahs · 5 rewayat", and the Qariah
  rows under the name show "45 recitations" and the narration list. Keep both, or merge them into one row?
- **(b) #308 — the native-speaker review.** Your reviewer did not see: Samia Mubarak's Arabic name and bio (live in
  catalog v89), `planning/pass-c/arabic-review/ui-strings.csv` rows 300–306 (added in this sprint), and the native
  strings that the generator placed. A correction goes into the CSV; an agent then runs the generators and, for a name
  or a bio, the live-catalog script.
- **(c) The "USA" fix in the live catalog.** Task 9 changed Samia Mubarak's `country` from "USA" to "United States of
  America" in R2 v89, so the Listen tab shows one US country card, not two. Keep it, or ask for a revert.
- **Still open from Sprints 45 and 46:** the Pass A visible changes, the sign-out copy, #256 (H3 trade-off), #252
  (upstream `native-build.yml`), #289 (a beta App Group), #286 (ask Osman about the car tiles).

## Deferred to Sprint 48

1. **New debt from this sprint** (`TECH_DEBT.md` → "Sprint 47 additions"):
   - Bucket A: #302 (the audit-log append race in `scripts/catalog-r2-mutate.mjs`), #303
     (`data/countryCollections.ts` opens MMKV at import), #307 (a render test for the `PlayerContent` #295 wiring).
   - Bucket B: #301 (ops-console Arabic fields), #304 (Arabic rewayah gaps; owner content decision), #305 (native
     strings that stay English; an upstream candidate), #308 (owner review).
   - Bucket C: #306 (owner design decision), #309 (`hooks/useVerseActions.ts` is dead upstream code; an upstream
     cleanup candidate).
2. **#300** — each widget tap on a stopped Android app waits 3 s (`controlSession()` never connects). Upstream code.
3. **Toolchain remainder:** #291 (PARTIAL — the prebuild still strips the comments and re-renders the icons) and #294
   (the `@bacons/apple-targets` 5.0.0 patch; 5.0.0 is still the latest).
4. **Upstream candidates recorded in the ledger this sprint — nothing was posted upstream, and no draft was written:**
   - The `adhkar` flag gates: the engine start in `ExpoAudioProvider.tsx`, the `adhkar-playing` route, the adhkar
     route-group layout and `hooks/useLeaveHiddenRoute.ts`.
   - The reader links: `components/mushaf/ReaderLinkRedirect.tsx` (`router.dismissTo`), `hooks/useReaderLinkPage.ts`,
     `navigateToPage` in `store/mushafNavigationStore.ts` (#281, #282).
   - An i18n fork-overlay seam (`i18n/qariahOverrides.ts`) and a `branding.localizedAppName` seam (partial).
   - An `ar` String Catalog for the widget target and a `values-ar` in `modules/bayaan-widgets` (the gender-neutral
     rows), with the four `String` rows of #305.
   - The optional `name_arabic` type line in `data/reciterData.ts`.
   - `rewayah_id` on `playback_completed` (#296) and the verse-annotation analytics seam (#297).
   - The #285 fix: `isRestoreSeekPending()` in `restoreSession.ts`, the provider position guard, and the widget
     command that plays a held source.
   - The #295 queue insets (`QueueList.tsx`, `PlayerContent/index.tsx`).
   - The deletion of `hooks/useVerseActions.ts` (#309) and the #300 controller path.
   - Still waiting from Sprint 45: `planning/upstream-drafts/sprint-45/`; the Sprint 46 candidates in
     `planning/handoffs/handoff-sprint-46.md`.
5. **#233** — retire `release/3.2.0-pre-sdk56` only after a `qariah-main` build is in production on both stores.
6. **#245, #247, #248, #249** — unchanged (the QF sync direction, the diagnostics/auth cleanup, the upstream seam PRs,
   the QF upstream posts Bayaan #362 / #363).
7. **Carried, not in Sprint 47 scope:** #287, #288, #290 (Bucket B/C); #298 (retire `scripts/upload-catalog.mjs`);
   #299 (XCUITest on the test iPhone); the owner request for the Listen tab and notifications
   (`planning/listen-tab-notifications-proposal-2026-10-18.md`); #516 share links; the possible catalog typos (Pass C
   finding 5, in `HANDOFF.md`); the loop-queue crashes #585, #593, #594, #601 (production-line builds); PR #284
   (Sprint 43, CONFLICTING; Pass C makes its conflicts larger).

## New standing rules

Folded into CLAUDE.md "Standing rules" (Sprint 47): `expo prebuild --no-clean` and the plugin-driven Android outputs;
`scripts/bootstrap-worktree.sh` after a cleaning prebuild; the extra disk cleanup; the live-catalog script; the
`qariah` namespace and override rule; no i18n import in a global Jest setup; cold links on a release build; the
emulator release build for timing races; CI ESLint is advisory; React Native 0.86 `WindowMetrics` (#284).

## Review results

- `/code-review` (high) over `5b63e227..HEAD`: 6 findings, none High; 4 fixed in `14841fe2`, 2 recorded (#303, #307).
- `/security-review`: no High or Medium; 2 Low fixed in `2dbd1cc8`, 1 recorded (#302).

## Boot-gate result

Tier 1 green at `76d54d91`. Tier 2 and the Stage-2 regression: <TIER2>. Case results: <CASES>. Detail in
`planning/retro-sprint-47.md` → "Verification".

## Owner test cases

<OWNER-CASES>

New catalog cases for this sprint: I18N-01 to I18N-09 (I18N-07 is the owner case: a phone with the device language in
Arabic), LNK-04 to LNK-06, WID-10. Run the I18N agent cases once on a physical iPhone and on the Pixel too
(`docs/operations/regression-test-plan.md` → 3a).

## Builds

<BETAS>

## External writes

- Live R2 catalog v88 → v89 (2026-10-19T05:42Z): `name_arabic` 68, `bio_ar` 63, Samia Mubarak's `country`. Four keys
  and an audit line in `qariah-backups/audit/audit-log.ndjson`. Verified by public reads.
- The betas (above). No production write. No upstream post.
