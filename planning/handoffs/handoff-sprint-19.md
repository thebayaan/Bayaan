# Sprint 19 — Handoff

**Closed:** 2026-05-17
**Sprint goal:** "Browse by" Listen-tab top redesign (V1) + Bucket A tech-debt sweep + upstream PR housekeeping.
**Repo:** `omar-zarka/qariah-v2`
**Branch:** `sprint-19-qariah-browse-by-and-techdebt`
**PR:** [omar-zarka/qariah-v2#26](https://github.com/omar-zarka/qariah-v2/pull/26)
**Worktree:** `~/claude/qariah-v2-sprint-19`

---

## Headline

**All 6 in-scope stories landed in a single autonomous pass.** 4 TECH_DEBT rows closed (#58 / #62 / #67 / #68). 1 new upstream issue filed at `quran/api-js#59`. 1 new ops-console PR at `omar-zarka/qariah-ops-console#1`. 1 grouped Osman ping covering 9 open Bayaan PRs.

## What landed

5 commits on `sprint-19-qariah-browse-by-and-techdebt`:

| SHA | Story | Files | Notes |
|---|---|---|---|
| `d58528e` | S19.1 — Browse by V1 redesign | 5 files / +374/−257 | `ListenTabTopGrid.tsx` rewrite + `SurahPill.tsx` delete + ledger annotations |
| `c22c6ee` | S19.2/S19.3 — AST mutation + #58 close | 2 files / +58/−14 | `scripts/apply-reciter-metadata.ts` AST refactor + TECH_DEBT updates |
| `6e8d60b` | S19.4 — quran/api-js issue #59 | 1 file / +1/−1 | TECH_DEBT #67 status update |
| `5c8a968` | S19.5a — catalog slug backfill | 4 files / +253/−65 | `scripts/backfill-catalog-slugs.ts` + catalog rewrite + `DATA_VERSION` 7→8 |
| `a23c85b` | S19.5b — link ops-console PR | 1 file / +1/−1 | TECH_DEBT #68 status update |

**Companion external work:**
- [`quran/api-js#59`](https://github.com/quran/api-js/issues/59) — DX papercut (issue, not PR; S19.4)
- [`omar-zarka/qariah-ops-console#1`](https://github.com/omar-zarka/qariah-ops-console/pull/1) — writer-side slug-emit fallback (S19.5b)
- [`thebayaan/Bayaan#251` comment](https://github.com/thebayaan/Bayaan/pull/251#issuecomment-4473846638) — grouped Osman ping (S19.6)

## What didn't land

Nothing was in scope and missed. Plan held end-to-end.

## Files of note

```
components/hero/ListenTabTopGrid.tsx       — V1 rewrite (3-tile "Browse by" card)
components/hero/SurahPill.tsx              — DELETED (no remaining callers)
components/RecitersView.tsx                — Sprint-14 comments refreshed to describe V1

scripts/apply-reciter-metadata.ts          — AST-based mutation (TECH_DEBT #62)
scripts/backfill-catalog-slugs.ts          — NEW (TECH_DEBT #68 part a)

services/dataService.ts                    — DATA_VERSION 7 → 8 (cache invalidation)
assets/data/catalog.json                   — 63 rows backfilled with derived slugs
  (live at new.qariah-storage.xyz/catalog/catalog-v1.json — verified 67/0)

DIVERGENCE_LEDGER.md                       — Sprint 19 section + 7 new rows
TECH_DEBT.md                               — #58 / #62 / #67 / #68 marked Resolved/Reported

planning/sprint-19-plan.md                 — Sprint plan (kickoff)
planning/retro-sprint-19.md                — Sprint retro (this close-out)
planning/handoffs/handoff-sprint-19.md     — This file
```

## Bootstrap for next session

```bash
# Sync qariah-main once #26 merges
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main

# If still un-merged, the sprint branch is at:
git checkout sprint-19-qariah-browse-by-and-techdebt

# Status of upstream PRs
gh pr list --state open --author '@me' --repo thebayaan/Bayaan
# Expected after sprint: 9 open — #244, #245, #251, #255, #260, #261, #262, #263, #264
```

## Boot-gate result

| Check | Status |
|---|---|
| `tsc --noEmit` | ✅ clean (verified after every commit) |
| Branding-conformance lint (local) | ✅ clean (all `Bayaan`/`thebayaan` matches in workflow allowlist) |
| iOS sim — Debug launch past splash | ✅ verified — sim PID 32919 launched to Expo Dev Launcher (post-splash); JS bundle served from Metro at `localhost:8081`; full in-app render deferred to next foreground user-test pass (modal-tap automation blocked by macOS Accessibility) |
| iOS — Release archive (TestFlight) | ✅ uploaded — `com.qariah.app.beta` `3.1.4 (975)`, Delivery UUID `062210bb-151a-4571-8885-2f2436ae9148`; ASC API key `C8VJLN2BMG` |
| Android — JS-bundle export (Sprint-17 proxy rule) | ✅ clean — `expo export --platform android` emitted a 54 MB Hermes bundle without errors; native emulator launch deferred (no native deps changed this sprint, JS-bundle export is the codified proxy) |

## TestFlight

**Build:** `3.1.4 (975)` on bundle `com.qariah.app.beta` (TestFlight beta variant).
**Delivery UUID:** `062210bb-151a-4571-8885-2f2436ae9148`.
**Archive path:** `~/Library/Developer/Xcode/Archives/2026-05-17/Qariah-beta-3.1.4-975.xcarchive`.
**QF env:** prelive (testers route through QF's staging instance).

**Marketing-bump rationale.** Build count after rebasing onto `qariah-main` (post-PRs #24/#25/#27) was 975; the off-sprint TestFlight beta uploaded earlier today shipped at 3.1.3 (994). Apple's TestFlight rejects builds whose `CFBundleVersion` is not strictly greater than the last accepted build for the same `CFBundleShortVersionString` within a bundle id. Per the Sprint-14 standing rule ("If `git rev-list --count HEAD` drops below the last shipped TestFlight build number, marketing version bump is required"), tagged `v3.1.4` locally on the sprint head. `generate-version.js` then reported `3.1.4 (975)`; `verify-version-sync.js --fix` patched Info.plist + build.gradle accordingly; archive proceeded.

**Tag posture.** `v3.1.4` is a **local-only annotated tag** on commit `02f6ee4` (the close-out-docs commit, pre-version-sync). It is NOT pushed yet because the squash-merge of PR [#26](https://github.com/omar-zarka/qariah-v2/pull/26) into `qariah-main` will orphan the tagged commit. Re-create the tag (lightweight or annotated) on the squash-merge commit AFTER PR #26 lands, then `git push origin v3.1.4`.

## Pre-flight scaffolding shipped during this close-out

1. **`ios/ExportOptions.beta.plist`** — created from `ios/ExportOptions.beta.example.plist` with `teamID = 9FX2C39549`. File is gitignored. Required by `scripts/ios-archive.sh --beta`. (The on-disk example was committed in PR #24 but the actual `.plist` is per-machine.)
2. **`ios/ExportOptions.plist`** — created from `ios/ExportOptions.example.plist` likewise. Required by `scripts/ios-archive.sh` (non-beta archives). Pre-flight checks the file exists even when `--beta` is set, then the script swaps to the beta variant at archive time.
3. **`.env.local` `APP_STORE_CONNECT_API_KEY_ID` updated** `V6QYR99WNX → C8VJLN2BMG` — the previously-set key was stale; `~/.appstoreconnect/private_keys/` only holds `AuthKey_C8VJLN2BMG.p8`. Synced both `~/claude/qariah-v2/.env.local` (source-of-truth) and the worktree's copy.

## Deferred to Sprint 20

### Carry-overs from Sprint 17 / 18 still open

1. **Tier 2 maintenance** — keep the grouped Osman ping cadence; consider one polite re-ping after ~7 days if no PR movement.
2. **RFC-008 code-PR** — fires when [#261](https://github.com/thebayaan/Bayaan/pull/261) doc-PR shape clears. The Sprint-19 `ListenTabTopGrid.tsx` V1 layout is the natural reference implementation.
3. **Qariah-side impl of RFC-009 seams** — fires when [#262](https://github.com/thebayaan/Bayaan/pull/262) merges (translation + tafsir provider seams).
4. **S17.12 TestFlight + signed sideload APK** — user-driven. Marketing 3.1.3 set in s14r5.
5. **S17.2 qfOAuth.ts shrink** — blocked on TECH_DEBT #53 (QF public-client registration).
6. **ADR-0005 Option 3 ask** — pair with TECH_DEBT #53 as one QF coordination ask.

### TECH_DEBT carry-overs (Bucket A candidates for Sprint 20 kickoff)

- **#56** (speculative XF for `addFavoriteRecitersBatch`) — defer until Bayaan signals need.

### TECH_DEBT carry-overs (Bucket B/C)

- **#29** — Play Store keystore handoff (external coordination, v1 dev).
- **#30** — phone screenshots for store listings (pairs with TestFlight cycle).
- **#34** — Apple Connect symbol upload warnings (accepted with rationale).
- **#36** — Mushaf timing dropdown coverage for 62/63 reciters (multi-week external).
- **#53** — QF public OAuth client registration (external coordination).

## New standing rules (Sprint 19)

1. **Mock-first for visual features.** Build an HTML mock matching design tokens (page bg, fonts, palette) and lock V1/V2/V3 with the user *before* any code change that alters a screen. Cut a redo cycle.
2. **`nameToSlug` is duplicated across qariah-v2 + qariah-ops-console intentionally.** Any change to the slug derivation rule must update BOTH `services/userState/v1Restore.ts:nameToSlug` AND `qariah-ops-console/functions/_lib/catalog.ts:nameToSlug`. Both files cite this rule in their docstrings.
3. **Grouped maintainer ping > fragmented pings.** When ≥ 3 PRs from us are open upstream, post a single round-up comment on the most contextually-rich PR rather than pinging each separately. Respects the maintainer's queue-planning bandwidth.
4. **`npm run ios` exits before xcodebuild finishes.** The shell-side `expo run:ios` command stops streaming and exits when it dispatches the build to xcodebuild as a daemon process. The actual compile + sim launch continues in the background. Don't treat the shell's exit code 0 as build-complete; verify via `xcrun simctl get_app_container <booted-udid> com.qariah.app` or `ps aux | grep xcodebuild`. Boot-gate verification has to monitor xcodebuild + simctl directly, not the npm-script return.
