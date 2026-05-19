# Sprint 20 — S20.1d partial-audio audit results

**Run:** 2026-05-18, autonomous sprint kickoff.
**Catalog:** live `new.qariah-storage.xyz/catalog/catalog-v1.json` v12.
**Tool:** `scripts/audit-partial-audio-paths.mjs`.

## Headline

**326 of 326 partial recordings (100%) are at the legacy unsuffixed path** (`{server}/{surah-padded}.mp3`). Zero are at the Sprint-19 ops-console suffixed path (`{server}/{surah-padded}-{from}-{to}.mp3`). Zero are missing.

| Bucket | Count |
|---|---|
| Both paths exist | 0 |
| **Unsuffixed only (legacy v1 convention)** | **326** |
| Suffixed only (Sprint-19+ ops-console) | 0 |
| Neither (broken — re-upload candidates) | 0 |

## Decision

S20.1c URL builder uses `{server}/{surah-padded}.mp3` for ALL surah lookups (including partials). This matches today's 100%-unsuffixed reality.

The originally-planned suffixed-path branch (try `{server}/{surah-padded}-{from}-{to}.mp3` when `surah_metadata[s].is_full === false && range`) was implemented in S20.1c, then reverted in the same commit when this audit returned 326/326 unsuffixed. Shipping the suffixed branch would have 404'd all 326 partials.

The reverted code has a comment block in `services/dataService.ts:fetchAudioUrl` referencing TECH_DEBT #70 — when the first ops-console partial upload lands in the live catalog, that's the trigger to add an `audio_path?: 'suffixed'` flag on `SurahMetadata` and re-extend the builder.

## Why "unsuffixed only" is correct

Pre-Sprint-19, v1's audio migration to R2 (Sprint 2/3) uploaded every recording to `{slug}/{rewaya}/{surah-padded}.mp3` regardless of whether the v1 source was a full surah or a partial. The recording *content* is partial (e.g. just ayahs 1–16) but the *path* matches the full-surah naming convention. From the audio fetcher's perspective, the unsuffixed path always works.

Sprint 19's off-sprint patch introduced two new things in parallel:

1. **Catalog schema** — `Rewayat.surah_metadata?: SurahMetadata[]` with `is_full` + `range` fields. Backfilled from v1 Mongo. Tells the *app* "this surah's audio is partial, covering ayahs N–M."
2. **Ops-console single-upload mode** — new uploads of partial recordings go to `{slug}/{rewaya}/{surah-padded}-{from}-{to}.mp3` (suffixed). For *full* uploads, path stays `{surah-padded}.mp3`.

The schema and the path convention are independent. Today, all `surah_metadata` rows reference recordings at the legacy unsuffixed path. As ops-console writes start landing, that mix shifts.

## How to detect the shift

Re-run `scripts/audit-partial-audio-paths.mjs` periodically (suggested cadence: at every Sprint kickoff that touches `surah_metadata`, or whenever an ops-console partial upload is announced). The moment "Suffixed only" returns ≥ 1, file TECH_DEBT #70 actionable + ship the URL-builder branch + schema flag.

## Notes for future audits

- The "Both exist" bucket is the safest steady state — re-upload to suffixed while leaving unsuffixed in place means the URL builder can branch freely without 404 risk. Consider a one-time bulk R2 self-copy as a future hygiene pass once the schema flag lands.
- The "Neither" bucket would surface partial-recording rows whose audio bytes never made it from v1 to R2. Today, 0 — the v1 → R2 migration covered all 326 partials. If a future audit returns Neither > 0, those rows need either re-upload or `surah_list` removal.
- All probes are HEAD-only — no body bytes downloaded. Safe to re-run cheaply.

## Sample rows (verification)

The first 8 probed sample (for cross-reference if anyone wants to manually verify):

| Reciter | Rewayat | Surah | Range | Unsuffixed | Suffixed |
|---|---|---|---|---|---|
| Maryam Amir | Hafs A'n Assem | 37 | 180–182 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 3 | 62–70 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 7 | 98–108 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 18 | 6–16 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 29 | 64–69 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 30 | 1–7 | 200 | 404 |
| Zeina Chewaf | Qalon A'n Nafi' | 52 | 26–46 | 200 | 404 |
| Bara'a Mahfouz | Hafs A'n Assem | 46 | 33–35 | 200 | 404 |
