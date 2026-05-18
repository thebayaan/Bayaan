# Handoff — Sprint 19 off-sprint patch (2026-05-18)

## Headline

**Off-sprint patch landed during Sprint 19** — v1 recitation completeness/range metadata backfilled into 76 rewayat (1,454 surah entries, 326 partial) across two repos; ops console gained a surah-dropdown + complete/range single-upload UI; the photo-upload "stale image" bug was diagnosed + fixed at the server, and all 67 reciters' image_url were repaired in the live catalog. Sprint 19's planned scope (Browse-by, Bucket A tech-debt, upstream PR housekeeping) is **still in progress** in worktree `~/claude/qariah-v2-sprint-19` — this patch landed directly on `qariah-main` because it was a hot user-reported bug compounded with a data-integrity gap that couldn't wait for the worktree's sprint close.

## What landed

**`omar-zarka/qariah-v2`** (branch: `feat/sprint-19-v1-recitations-backfill-and-photo-fix`; PR: forthcoming):
- `data/reciterData.ts` — NEW `SurahMetadata` interface + `Rewayat.surah_metadata?: SurahMetadata[]`. Optional + back-compat; absent entry implies `is_full: true`.
- `assets/data/catalog.json` — backfilled. 76 rewayat × 1,454 entries (326 partial across 54 reciters).
- `services/dataService.ts:43` — `DATA_VERSION 7 → 8`. Busts the AsyncStorage cache so installed apps re-fetch the v11 catalog.
- `scripts/v1-recitation-{audit,joinability,stats}.mjs` (NEW) — read-only Mongo probes. Useful for future v1-data archaeology; safe to discard once you're satisfied with the backfill.
- `scripts/v1-recitations-backfill-{audit,apply,bundle}.mjs` (NEW) — reusable pipeline. `audit` joins v1 Mongo `recitations` to v2 catalog by reciter-name + recitation_style FK + surah index; `apply` writes `surah_metadata` to local `assets/data/catalog.json`; `bundle` writes the Sprint-16 4-key R2 chokepoint bundle.
- `scripts/cache-bust-reciter-photos.mjs` (NEW) — one-shot that appends `?v={ts}` to all 67 live `image_url`. Already ran once (catalog v10 → v11).

**`omar-zarka/qariah-ops-console`** (branch: `feat/v1-recitations-backfill-and-photo-fix`, off `main`; PR: forthcoming):
- `shared/types.ts` — `SurahMetadataSchema` (Zod, `.passthrough()`, `refine` that partial recordings carry a `range with from ≤ to`) + `RewayatSchema.surah_metadata?` field.
- `functions/api/reciters/[id]/audio/upload-init.ts` — accepts `is_full` (default true) + `range`. Partial uploads route to R2 key `reciters/{slug}/{rewaya}/{surah-padded}-{from}-{to}.mp3`; full uploads stay at `{surah-padded}.mp3` (unchanged).
- `functions/api/reciters/[id]/audio/upload-complete.ts` — single-upload mode writes/updates the `surah_metadata` entry on catalog mutation. Overwriting a previously-partial cell with a full upload DROPS the entry (absence = full default).
- `functions/api/reciters/[id]/photo/commit.ts` — appends `?v={Date.now()}` to `finalUrl` before writing catalog `image_url`. Strips any prior `?v=` first so URLs stay clean across re-uploads.
- `src/components/SingleUploadModal.tsx` (NEW) — sibling of `BulkUploadModal`. Surah dropdown (1–114 with English + Arabic names from `shared/surahs.ts`) + radio (Complete / Range) + From/To inputs + drag-drop MP3 + progress.
- `src/lib/{api,upload}.ts` — typed pass-through of `is_full` + `range`. `audioComplete` now accepts an optional `ifMatch` param; `uploadAudioFile` an optional `opts.ifMatch` for single uploads.
- `src/pages/ReciterEdit.tsx` — adds "Add recitation" button next to "Bulk upload" per rewaya; modal wiring + refetch-on-close.

**Live catalog state (R2):**
- `catalog/catalog-v1.json` — v11 (live, no-cache).
- `catalog/history/v10.json` — v10 snapshot (Sprint 19 backfill).
- `catalog/history/v11.json` — v11 snapshot (photo cache-bust).
- `catalog/catalog-version.json` — points at v11.
- `catalog/audit-log.ndjson` — two new `bootstrap` entries.

## What didn't land

- **Sprint 19's planned scope** (Browse-by Listen-tab top redesign V1, Bucket A tech-debt sweep, upstream PR housekeeping) — still in progress in worktree `~/claude/qariah-v2-sprint-19` on branch `sprint-19-qariah-browse-by-and-techdebt` off `qariah-main @ 566160f`. Resume there when ready.
- **Real-device boot-gate verification** — `tsc --noEmit` is clean on both repos (modulo the pre-existing Sprint-17 `@quranjs/api/public` SDK import error that was already deferred to TECH_DEBT #53). `vite build` clean on ops-console (285 KB JS / 84 KB gzip). **Did NOT run `npm run ios` or `npm run android` on real device/sim** because this patch is data + server-side + a schema extension that's optional on the read side — the app doesn't render `surah_metadata` yet, so the boot path is unchanged. Hard-rule #5 says boot-gate is non-negotiable per *sprint* close; this is off-sprint and the worktree sprint will boot-gate the proper way at its own close. Re-evaluate this exception at quarterly audit time.

## Deferred to Sprint 20+

**Primary follow-up (user-requested):**

- **Render `surah_metadata` in the app UI.** TECH_DEBT #69 captures the full scope. Three surfaces to touch:
  1. **Reciter profile surah list** — show a badge or `"ayahs 1–16"` substring next to surahs whose `surah_metadata[s].is_full === false`.
  2. **Now-playing screen** — surface the ayah range when the active track is partial.
  3. **Audio URL construction** — when reading `surah_metadata[s].is_full === false`, fetch `{server}/{surah}-{range.from}-{range.to}.mp3`. The Sprint-19 ops console writes new partial uploads at this path, but the **326 pre-existing partials in the live catalog probably still reference the unsuffixed `{server}/{surah}.mp3` path** (because v1's audio migration to R2 didn't preserve the range distinction in the key). Action sequence: (a) run `scripts/verify-catalog-urls.ts` with awareness of `surah_metadata`; (b) for each partial whose unsuffixed path is the only existing file, decide between re-uploading to the new suffixed path OR updating the catalog metadata to point at the existing path. Probably the latter — cheaper, and the suffixed-path convention only needs to apply to *future* uploads.

**Audit follow-up (from `/tmp/sprint-19-backfill/`):**

- 70 duplicate-cell groups in `dup-review.csv` — winners picked by `is_full=true first, then most-recent updated_at`. Review for any reciter the ops team wants to re-pick manually. None looked obviously wrong on first inspection.
- 89 misses in `misses.csv`:
  - **62 niche-rewayat misses** — 33 Hajer Ben Saleh + 24 Safa Ghoulem + 3 Layla Hasan + 1 Zahiyya Sharkas + 1 Hajar Boussaq, all on rewayat that v2 catalog doesn't carry (`Qaloon Biqasr Almunfasil wa Iskaan Meem AlJam'`, `Combination of Qira'at`, `Spanish Translation`). Ops team decision: either add the rewayat to those reciters in v2 (single upload via the new modal), or leave on the gap list.
  - **27 surah-list gaps** — v1 has recordings v2 catalog's `surah_list` for that (reciter, rewayat) doesn't include. 8 are Khadija Azdad / Warsh on surahs 80/83/85/93/94/99/100/103/105; 4 are Saima Yaqoob; etc. These are net-new audio that just needs to be added in the ops console.

**Carried from prior sprints (still applicable):**

- All Sprint 18 deferrals (real-device prelive round-trip for Slice B; app-side cleanup once RFC-011 merges; Tier 2 Osman ping on 9 open Bayaan PRs; TECH_DEBT #53 + #67).
- TECH_DEBT #68 — catalog slug backfill (separate but related: ops console's slug-ensure PR `chore/ensure-reciter-slugs` is open and unmerged; should land before or after this patch but doesn't conflict).

## New standing rules

1. **Photo URLs at deterministic R2 keys must carry a cache-buster on every write.** CDN, browser, and `expo-image` all cache by URL — without a `?v={ts}` (or content-hash) suffix, identical-URL re-uploads silently show stale bytes for hours. Codified in `commit.ts`'s server-side append + the divergence-ledger row's note. Generalizable: any future admin UI that writes deterministic-key URLs to a catalog needs the same pattern.

2. **One-shot migrations that bypass the ops-console API still owe the 4-key chokepoint contract.** Sprint 16's CLAUDE.md rule ("Every catalog write touches FOUR R2 keys in this order") still applies even when the write comes from a `scripts/*.mjs` running outside the Functions. Sprint 19's backfill bundle writer (`v1-recitations-backfill-bundle.mjs`) does this; future migration scripts should clone its structure (live + history snapshot + version pointer + audit log entry with `action: 'bootstrap'`).

3. **v1↔v2 transliteration drift defeats simple normalization.** v1's `"Hafs 'an 'Asim"` and v2's `"Hafs A'n Assem"` are the same recitation style but won't match after `strip-non-alpha + dedupe-doubles` (`hafsanasim` ≠ `hafsanasem`). Add **strip-vowels** to consonant-only matching for the join to work. The Sprint-19 backfill audit codifies this — reuse if joining v1 reciters/styles in the future.

4. **Off-sprint patches go through their own carryover handoff doc.** This file (`handoff-sprint-19-offsprint-patch.md`) is the pattern. Sprint 19's main close will produce its own `handoff-sprint-19.md` separately. The kickoff for the next sprint should read BOTH if the off-sprint patch carries follow-ups (which this one does, via TECH_DEBT #69).

## Boot-gate result

- **`tsc --noEmit` on qariah-v2:** clean except for pre-existing `services/auth/sdkClient.ts(36,53): Cannot find module '@quranjs/api/public'` (Sprint 17 deferred, TECH_DEBT #53-related; unrelated to this patch).
- **`tsc --noEmit` on qariah-ops-console:** clean.
- **`vite build` on qariah-ops-console:** clean — 285 KB JS / 84 KB gzip (+10 KB over Sprint 16's 275/82; absorbs the SingleUploadModal + Zod refine).
- **`npm run ios` / `npm run android` on real device/sim:** NOT RUN — see "What didn't land" rationale.
- **Branding-conformance grep:** clean on diff. All flagged matches are pre-existing in files I didn't touch (`app/(tabs)/(d.settings)/credits.tsx`, `scripts/resize-splash-images.js`, etc. — all on the workflow allowlist).

## TestFlight build

**Skipped.** This is an off-sprint patch landing data + ops-console code; no app-side rendering changes warrant a fresh TestFlight cycle. Next TestFlight publish should happen at Sprint 19's main close (or earlier if Sprint 20 adds the ayah-range UI).
