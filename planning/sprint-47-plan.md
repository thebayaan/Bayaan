# Sprint 47 plan — Pass C: Expo SDK 57 + Arabic UI, then the link and reader set

- **Kickoff:** 2026-10-18 (autonomous run through `qariah-sprint-run`; GATE 1 approved by the owner the same day).
- **Branch:** `sprint-47-qariah-pass-c`, base `qariah-main @ 863bde79`.
- **Worktree:** `.claude/worktrees/repo-audit-cleanup-83b6b0` under the main checkout (the session worktree; a
  session hook can block writes outside it, S45).

## Goal

Absorb upstream Bayaan to its tip `91c63554` (Pass C, TECH_DEBT #242: Expo SDK 57, RN 0.86, the Arabic UI and
RTL, plus 25 more upstream PRs), ship Qariah's own Arabic text from the accepted baseline, and then fix the link
and reader set on top of the new base.

## GATE 1 decisions (owner, 2026-10-18)

1. **Scope:** the full list S47.1–S47.8 below.
2. **Arabic reciter names:** a `name_arabic` field in the catalog, written to the live R2 catalog through the
   four-key chokepoint (hard-rule #14 HEAD check first), plus the bundled `assets/data/catalog.json` and
   `DATA_VERSION` 10. Upstream already reads `reciter.name_arabic` (`i18n/format.ts` `getReciterDisplayName`).
   Production apps ignore the extra field.
3. **Beta:** publish internal TestFlight + Play internal at close when every gate is green. The Play internal
   track moves from vc2877 (Pass B) to the Pass C build; TestFlight keeps 2881 selectable.

## Collision check (kickoff Step 0.5)

- `planning/ACTIVE_SPRINTS.md`: no sprint is `Active`. PR #284 (Sprint 43) is `Closing` and CONFLICTING; Pass C
  makes its conflicts larger (upstream #370 is a search overhaul). Not touched by this sprint.
- Other worktrees: `feat/qf-bff-base`, `fix/persist-hydration-guard`, `rfc/022-local-backup` are upstream-PR
  branches on a Bayaan base (no `qariah-v2` PR); `qariah/signals-phase0` (PR #624) touches only `scripts/` and
  `docs/operations/`. No file overlap. Branch off `qariah-main`.
- External state: no other sprint claims R2, TestFlight or Play internal.

## Stories

### S47.1 — Pass C merge (TECH_DEBT #242)

A merge commit (never a squash) of `upstream/develop @ 91c63554` into the sprint branch. Trial merge on
2026-10-18 (`git merge-tree --write-tree`): **63 conflicting files** (merge base `fca03eed`, the Pass B base).

Upstream PRs in the delta: #345 (SDK 57), #349 (Arabic layout), #359 (i18n foundation), #350 (Mushaf 1440
tajweed), #356, #358, #364, #369 (reciter picker), #370 (search overhaul), #365–#368 (adhkar), #348, #360, #372
(deep-link back stack), #373–#376 (adhkar audio, lock screen, verse-of-the-day lock screen), #352, #353 (iOS 27
search tab), #378 (reciter editorial header), #379, #382 (language switch), #384 (What's new 2.3).

Acceptance:
- `npm ci` from the merged lockfile (regenerated with the repo tooling, S42); `tsc`, full Jest
  (`BAYAAN_OVERLAY_DB_DIR=bundled`), ESLint, Prettier (the version the lockfile pins), branding and URL-leak
  checks green.
- Native trees regenerated with `expo prebuild` (S40 pattern). Review the Android prebuild diff before the
  commit (TECH_DEBT #291): keep the Qariah comments, no `RECORD_AUDIO`, no doubled share-intent filters, the
  Qariah icons. iOS: only `qariah` + `exp+qariah` URL schemes in the built app; the App Group, the Sentry phase,
  the icons, the OAuth scheme strip, minimum deployment target.
- Every Qariah divergence in the 63 files survives (S24 rule #4): diff each hand-resolved file against the
  Qariah commit log; `ReciterProfile.tsx` single-tab `useEffect` ("DO NOT DROP").
- Hidden upstream features stay hidden (adhkar flags off; FLG cases). Upstream "What's new 2.3" must not show
  Bayaan copy to Qariah users.
- The temporary `modules/bayaan-car/ios/CarTemplateBuilder.swift` Xcode-26 fix is retired (upstream's version).
- CLAUDE.md RN/SDK rules re-checked against RN 0.86 (timer types, Jest single-instance pin, TS CLI flags).

### S47.2 — Qariah i18n namespace

- `i18n/locales/{en,ar}/qariah.json` (a Qariah namespace, so weekly syncs do not conflict on upstream JSON).
- Source: `planning/pass-c/arabic-review/` (the owner accepted the draft as the baseline, 2026-10-18).
- New inventory of the Qariah strings first (plan §6b names five verse-sheet files that do not exist).
- Section U: the feminine overrides of upstream strings, loaded after upstream's resources.
- Arabic messages for the sign-in, export and import errors (`services/auth/qfOAuth.ts`, section P), not raw
  English technical text.
- Arabic needs six plural forms (zero, one, two, few, many, other) where the draft gives them.
- Native strings: home-screen name, App Shortcuts / App Intent text, widget text that Qariah ships.
- DIVERGENCE_LEDGER section for the namespace and the override bundle.

### S47.3 — Arabic reciter and country names; rewayat

- `name_arabic` for the 67 catalog reciters (from `reciter-names.csv`) in the bundled catalog and the live R2
  catalog (four keys, `catalog-version.json` pointer, private audit log; never `scripts/upload-catalog.mjs`
  with the bundled copy — TECH_DEBT #298). `DATA_VERSION` 9 → 10.
- Arabic country names for `components/cards/CountryCard.tsx` (`countries.csv`).
- Replace `data/rewayatArabic.ts` with upstream i18n; move Qariah copy edits to an English locale overlay
  (`planning/simplify-divergence-review-2026-10-12.md` §3b).
- Ops-console support for `name_arabic` is a separate repository (`qariah-ops-console`): record it, do not
  block on it.

### S47.4 — The link and reader set (TECH_DEBT #281, #282, #283)

On top of upstream #372 (deep-link back stack). Re-test each defect on the merged base first; fix what remains.
- #281: a warm `qariah://mushaf?page=N` must move an open reader to page N.
- #282: a `qariah://mushaf/N` link or the Continue Reading widget must not stack a second reader.
- #283: after a cold link into the reader, iOS shows a back control (or the tab bar); Android Back returns into
  the app.

### S47.5 — Analytics events (TECH_DEBT #297, #296; owner request)

- #297: events for verse note and highlight create/delete, by ayah (`hooks/useVerseActions.ts`). Check the
  upstream analytics seam first.
- #296: `rewayah_id` on `playback_completed`.

### S47.6 — Widget, pager and queue fixes

- #285: Android Continue Listening widget Play with the app stopped starts at 0:00. Reproduce first.
- #284: Android landscape horizontal pager offset (a strip of the next page shows).
- #295: the full player's top bar covers the queue header.

### S47.7 — Toolchain debt (TECH_DEBT #291, #292, #293, #294)

The SDK 57 prebuild touches all four. #293: confirm whether Android release builds upload source maps to
Sentry; restore `sentry.gradle` if not.

### S47.8 — Housekeeping

- CLAUDE.md: `data/reciters-fallback.json` holds 224 Bayaan reciters, not Qariah's catalog (Pass C finding 4).
- Close GitHub #611 (adb shell-induced crash on an emulator, test noise) and #580 (upstream-sync conflicts,
  closed by the merge).

## Not in scope

- Catalog typos (Pass C finding 5): content decisions for the owner; listed in the handoff.
- The loop-queue crashes #585, #593, #594, #601: production-line builds (vc2027, 1718), one user each.
- PR #284 (Sprint 43) and every upstream post (drafts wait for the owner).

## Divergences planned

- The Qariah i18n namespace and the Arabic override bundle (new ledger section).
- The catalog `name_arabic` field is schema-aligned with upstream (no divergence).
- Each Qariah divergence in the 63 conflicting files is kept; the ledger records the resolution.

## Upstream PRs planned

None posted. Candidates go to `planning/upstream-drafts/sprint-47/` for the owner (for example a link-set fix
that upstream still lacks).

## Loop-drafted PRs to adopt at close

None. No open `remediation-drafted` PR exists (the Mac fix loop is disabled; #516 and #457 carry stale
`awaiting-merge` labels — their PRs #518 and #459 merged).

## Reserved counters

- TECH_DEBT: from **#300** (the marker in `TECH_DEBT.md`).
- DIVERGENCE_LEDGER: one dated section "Sprint 47 Pass C".
- `DATA_VERSION`: 9 → **10** (S47.3).
- `VERSION_CODE_OFFSET`: unchanged at 359. Derive at kickoff: 3.2.2 (2897), above the Play floor 2877.

## External-state writes

- Live R2 catalog (`name_arabic`): four keys + audit log, after the hard-rule #14 HEAD check.
- TestFlight `com.qariah.app.beta` and Play internal track: one build each, at close.
- No production write, no public beta, no upstream post.

## Boot-gate verification plan

- Kickoff: baseline debug boot gate on both platforms at `863bde79` (`qariah-boot-gate-verify`).
- Per task: Tier 0 (`docs/operations/verification-tiers.md`).
- Close: Tier-2 release boot gate on both platforms + the full Stage-2 regression (the SDK trigger), local
  first (BrowserStack has no minutes). iOS: the agent test iPhone when attached, else the simulator.

## Test cases

Risk triggers fired:
- **Expo / React Native SDK upgrade** (`expo` 56 → 57, `react-native` 0.85 → 0.86): **every area**. Run UPG,
  PLY, BGA, MSH, ROT, PERF and STB first. DEV-01 and DEV-02 if the minimum OS changes.
- **Upstream Bayaan absorption merge:** the areas of each hand-resolved file, plus FLG.
- **New or changed native module** (`modules/bayaan-car`, `modules/bayaan-widgets`, `ios/`, `android/`,
  plugins): STB, PERF, WID, CAR.
- **Persisted-data change** (upstream store versions in `store/mushafSettingsStore.ts`,
  `store/adhkarSettingsStore.ts`): UPG, EDG-01, EDG-02.

Per story (beyond "every area"):
- S47.1: every area (agent + owner). Add **new Arabic/RTL cases** to the catalog at close (post-sprint Step
  6.5): language switch to Arabic and back, RTL layout, Mushaf in Arabic mode, Arabic search with Arabic and
  Persian digits.
- S47.2: SET, AUTH (sign-in errors), WID (native strings), VRS; UPG-05.
- S47.3: LST, RCP, SRC (Arabic reciter names); UPG (DATA_VERSION bump, EDG-01, EDG-02).
- S47.4: LNK (all), MSH-07, WID-03, AUTH-01 (`app/mushaf/`, `app/_layout.tsx`).
- S47.5: VRS (UPG-02), PLY.
- S47.6: WID, LNK-02 (#285); MSH, ROT (#284); PLY (#295).
- S47.7: STB, PERF (native build config).

Owner cases: every owner case of every area; the Arabic/RTL checks on a physical iPhone and the Pixel.
