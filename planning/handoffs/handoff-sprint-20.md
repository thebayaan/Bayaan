# Sprint 20 — Handoff

**Closed:** 2026-05-18
**Sprint goal:** Ayah-range UI for the Sprint-19 off-sprint `surah_metadata` backfill + Android safe-zone math fix + onboarding copy refresh.
**Repo:** `omar-zarka/qariah-v2`
**Branch:** `sprint-20-qariah-ayah-range-and-android-icons`
**PR:** [omar-zarka/qariah-v2#34](https://github.com/omar-zarka/qariah-v2/pull/34)
**Worktree:** `~/claude/qariah-v2-sprint-20`

---

## Headline

All 4 in-scope story groups landed in 3 commits. TECH_DEBT #69 closed (ayah-range visible in UI); #70 opened with a clear trigger gate for the deferred URL-builder branch. TestFlight beta `3.1.5 (979)` on `com.qariah.app.beta`.

## What landed

3 commits + 1 review-fix commit on `sprint-20-qariah-ayah-range-and-android-icons`:

| SHA | Story | Files | Notes |
|---|---|---|---|
| `0a94e46` | S20.2a–d — Android safe-zone fix + onboarding copy | 36 / +189/−22 | Source PNG regens + recipe rewrite + native folder regen + config-plugin drift bake-in |
| `b632920` | S20.1a–d — Ayah-range UI + 326-row audit | 7 / +275/−6 | Three UI surfaces + helpers + audit script. S20.1c branch implemented + reverted same commit. |
| `03a05cc` | Sprint-20 review fixes | 4 / +26/−7 | `useReciterStore.isInitialized` memo dep + JSDoc correction |

## What didn't land

Nothing in-scope. S20.3 (upstream maintenance) was no-action by decision — Sprint-19 ping is 1 day old, below the 7-day re-ping threshold.

## Files of note

```
services/dataService.ts                    — getSurahMetadataSync + formatAyahRange (new)
                                              fetchAudioUrl unchanged (S20.1c reverted)
                                              JSDoc on Rewayat.surah_metadata corrected
components/SurahItem.tsx                   — secondary-line ayah-range suffix
components/cards/SurahCard.tsx             — translated-name ayah-range suffix
components/player/v2/PlayerContent/
  TrackInfo.tsx                            — rewayat-subtitle ayah-range append + standalone fallback row

assets/branding/adaptive-icon.png          — REGEN 70% → 55% (560/1024)
assets/branding/splash-icon.png            — REGEN 50% → 30% (360/1200)
assets/branding/splash-icon-dark.png       — REGEN 50% → 30%
assets/branding/README.md                  — recipe + safe-zone math comments
android/app/src/main/res/...               — regenerated via `expo prebuild --platform android --no-install`
android/app/build.gradle + AndroidManifest.xml + strings.xml — pre-existing config-plugin drift baked in

data/onboardingPages.ts                    — S20.2b/c (Curated Catalog + Follow Along bodies)
app/onboarding/index.tsx                   — S20.2d (Welcome body)

scripts/audit-partial-audio-paths.mjs      — NEW. Re-runnable HEAD-probe audit.
planning/sprint-20-partial-audio-audit.md  — NEW. Audit writeup + decision rationale.
planning/sprint-20-plan.md                 — sprint plan
planning/retro-sprint-20.md                — sprint retro
planning/handoffs/handoff-sprint-20.md     — this file
planning/ACTIVE_SPRINTS.md                 — Sprint 20 → Active; Sprint 19 main → Closed
DIVERGENCE_LEDGER.md                       — new "2026-05-18 Sprint 20" section, 14 rows
TECH_DEBT.md                               — #69 → RESOLVED Sprint 20; #70 NEW (deferred)
CLAUDE.md                                  — "Last updated" + Sprint 20 summary
```

## Bootstrap for next session

```bash
cd ~/claude/qariah-v2
git fetch
git pull --ff-only origin qariah-main          # after PR #34 merges
git worktree remove ../qariah-v2-sprint-20     # after merge confirmed
```

## Boot-gate

| Check | Status |
|---|---|
| `tsc --noEmit` | ✅ clean throughout |
| Branding-conformance lint | ✅ clean (no Sprint-20 introductions) |
| Android JS-bundle export (Sprint-17 proxy rule) | ✅ clean at kickoff baseline |
| iOS Release archive (TestFlight beta) | ✅ — `com.qariah.app.beta`, `3.1.5 (979)`, archive at `~/Library/Developer/Xcode/Archives/2026-05-18/Qariah-beta-3.1.5-979.xcarchive` |
| iOS sim Debug launch past splash | ⚠️ DEFERRED — `expo run:ios`'s embedded `pod install` crashed reproducibly (standalone `pod install` had succeeded with 150 pods). Release archive used `xcodebuild` directly and passed; real-device launch verification deferred to TestFlight install. |
| Android emulator full launch | ⚠️ DEFERRED — JS-bundle export ran clean; visual launcher-icon + splash verification deferred to user device install of the next beta build. |

## TestFlight

- **Build:** `3.1.5 (979)` on `com.qariah.app.beta` (BETA-banded AppIcon + "Qariah Beta" display name per S19 round 1 infrastructure).
- **Delivery UUID:** `ebff53bf-bdad-424b-b353-e0f620f37a51`. `UPLOAD SUCCEEDED with no errors` per altool.
- **ASC API key:** `C8VJLN2BMG`.
- **Marketing version:** 3.1.5 (unchanged from S19 round 1; build count 979 > prior beta's 973, no marketing bump needed).
- **QF env:** prelive (per `--beta` archive flag).

After the next user install, two visual checks worth running:
1. Bouchra Ferhat → Al-Baqarah → row shows "Al-Baqarah · ayah 216" or similar; tapping plays a short partial audio segment.
2. Cold-boot the new beta over the prior install (or fresh install side-by-side): splash logo visibly smaller than prior + no edge clipping; launcher tile shows the full C glyph with margin.

## Deferred to Sprint 21

### Carry-overs from Sprint 20

1. **iOS sim Debug boot-gate verification on a working `expo run:ios` path.** Today's failure mode: `expo run:ios`'s embedded `pod install` crashes in CocoaPods config-resolution. Diagnose at next kickoff. Possible angles: dirty `Podfile.lock`, rbenv ruby vs system Ruby mismatch in the expo CLI's spawn env, `bundle exec pod install` vs bare. Codified as Sprint-20 standing rule #5.
2. **Android emulator real-device verification of S20.2a.** Pixel circle mask + (if available) Samsung-style squircle. JS-bundle export proxy was clean — but the safe-zone fix's value is only verifiable in the rendered launcher tile and splash. User can capture this on first install.
3. **TECH_DEBT #70 re-evaluation.** Re-run `scripts/audit-partial-audio-paths.mjs` at every Sprint-21+ kickoff that plans to touch `surah_metadata` or any ops-console partial-upload flow. If `suffixedOnly` returns ≥ 1, ship the staged migration: `audio_path?: 'suffixed'` schema flag in `data/reciterData.ts`, ops-console writer emit, URL-builder branch.

### Carry-overs still applicable (from prior sprints)

4. **Tier 2 upstream maintenance** — Sprint-19's grouped Osman ping on [#251](https://github.com/thebayaan/Bayaan/pull/251) was 2026-05-17. If still no movement on the 9 open PRs (#244, #245, #251, #255, #260, #261, #262, #263, #264) by 2026-05-24, polite follow-up comment on the same PR (don't fragment).
5. **RFC-008 code-PR** — fires when [#261](https://github.com/thebayaan/Bayaan/pull/261) doc-PR shape clears. Sprint-19 `ListenTabTopGrid.tsx` V1 is the reference implementation.
6. **Qariah-side impl of RFC-009 seams** — fires when [#262](https://github.com/thebayaan/Bayaan/pull/262) merges (translation + tafsir provider seams).
7. **`services/auth/qfOAuth.ts` shrink** — blocked on TECH_DEBT #53 (QF public-client registration, external).
8. **Bucket B/C carry-overs:** #29 (Play Store keystore, external), #30 (phone screenshots, paired with prod TestFlight cycle), #34 (Apple symbols, accepted), #36 (mushaf timing, multi-week), #53 (QF public client, external), #56 (speculative XF).

## New standing rules (Sprint 20)

1. `useMemo` over read-from-RECITERS must subscribe to `useReciterStore(s => s.isInitialized)`.
2. Schema doc-comments must describe current behavior, not aspirational future behavior; future state lives in TECH_DEBT cross-refs.
3. Probe live state before committing infrastructure that depends on an unverified assumption (S20.1c probe-then-revert pattern).
4. Encode platform safe-zone math as inline code comments inside the regen recipe.
5. Don't trust `expo run:ios` exit code at face value — even synchronous `pod install` steps inside it can crash and swallow non-zero exit; use `xcodebuild` directly for boot-gate-critical iOS builds.

## How this sprint went

Cleanly. 3 hours autonomous foreground (kickoff + sprint work + post-sprint). Sub-agent code-review caught two real correctness issues both worth fixing (one stale-memo silent-bug, one misleading JSDoc) — confirms the Sprint-13/14 pattern of "code-reviewer sub-agent before merge" still pays. The S20.1c probe-then-revert moved the URL-builder migration's risk forward into the audit step instead of letting it ship as a regression — codified as standing rule #3.
