/**
 * Sprint 8 — bundled per-rewayat ayah-timing data.
 *
 * Why this exists:
 *   Qariah's reciters are not in MP3Quran or QuranCDN's catalogs (the
 *   two upstream timing sources `TimestampFetchService` knows about), so
 *   the Mushaf Player Settings reciter dropdown was permanently empty
 *   regardless of how good our audio is. This module is a third source —
 *   `'local'` — that ships timing JSON inside the app bundle.
 *
 * Adding a reciter:
 *   1. Get per-ayah timing data from your source-of-truth (waveform tool,
 *      manual ear-marking, etc.) into the `AyahTimestamp[]` shape:
 *        { surahNumber, ayahNumber, timestampFrom, timestampTo, durationMs }
 *      with all millisecond values.
 *   2. Drop the data here as `BUNDLED_TIMINGS[<rewayat-id>][<surah-number>]`.
 *   3. The `TimestampFetchService.getSourceForRewayat()` will pick it up
 *      via `hasBundledTimings()`, and the rewayat will appear in the
 *      Mushaf Player Settings dropdown automatically.
 *
 * Structure:
 *   `BUNDLED_TIMINGS` is keyed by `Rewayat.id` (UUID from catalog.json),
 *   then by surah number (1–114). The inner array MUST be sorted by
 *   `ayahNumber` ascending — `mushafPlayerStore` and follow-along
 *   tracking assume order.
 *
 * Bundle size:
 *   A typical surah of ~10 ayat at 24 bytes each ≈ 250 bytes; 114 surahs
 *   per rewayat ≈ 30 KB. Even 5 reciters fully bundled = 150 KB. Pure
 *   JSON, gzip-friendly. Safe to bundle in the JS bundle.
 *
 * Future:
 *   - When the dataset gets large enough that bundle size matters,
 *     migrate to per-surah JSON files loaded lazily via `require()`.
 *   - When a remote-fetch path is appropriate (e.g. R2-hosted timing
 *     data we author ourselves), add a `'remote'` source to
 *     `TimestampSource` and a corresponding fetch path.
 */

import type {AyahTimestamp} from '@/types/timestamps';

/** Per-rewayat per-surah ayah timings. See file header for invariants. */
export const BUNDLED_TIMINGS: Record<string, Record<number, AyahTimestamp[]>> =
  {
    // Zaynab Talha — Hafs A'n Assem (rewayat ID confirmed against
    // assets/data/catalog.json). 114 surahs covered. Awaiting timing JSON
    // import — see scripts/import-bundled-timings.ts (or paste raw data
    // here directly during development).
    'f543c610-837d-5fc5-825f-0b51752aa3a4': {
      // 1: [
      //   {surahNumber: 1, ayahNumber: 1, timestampFrom: 0,    timestampTo: 4500,  durationMs: 4500},
      //   {surahNumber: 1, ayahNumber: 2, timestampFrom: 4500, timestampTo: 9200,  durationMs: 4700},
      //   ...
      // ],
      // 2: [...],
    },
  };

/** True if any surah has bundled timings for this rewayat. */
export function hasBundledTimings(
  rewayatId: string,
  surahNumber?: number,
): boolean {
  const byRewayat = BUNDLED_TIMINGS[rewayatId];
  if (!byRewayat) return false;
  if (surahNumber === undefined) {
    return Object.keys(byRewayat).length > 0;
  }
  const arr = byRewayat[surahNumber];
  return Array.isArray(arr) && arr.length > 0;
}

/** Returns sorted timestamps or null if not bundled. */
export function getBundledTimings(
  rewayatId: string,
  surahNumber: number,
): AyahTimestamp[] | null {
  const byRewayat = BUNDLED_TIMINGS[rewayatId];
  if (!byRewayat) return null;
  const arr = byRewayat[surahNumber];
  if (!Array.isArray(arr) || arr.length === 0) return null;
  return arr;
}
