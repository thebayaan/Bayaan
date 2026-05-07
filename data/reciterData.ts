// Reciter data is no longer bundled — it is fetched from the Bayaan API
// at runtime and stored in AsyncStorage. RECITERS starts as an empty array
// and is populated in-place by dataService.getAllReciters() on first load.
// All importers hold a reference to the same array object, so they see
// the data automatically once it is populated — no import changes needed.

export interface Reciter {
  id: string;
  name: string;
  slug?: string | null;
  date: string | null;
  image_url: string | null;
  rewayat: Rewayat[];
  /**
   * Sprint 6 — total post-filter recitations across all rewayat
   * (sum of `rewayat[].surah_total`). Optional + nullable for back-compat
   * with catalog snapshots predating Sprint 6 + Bayaan API responses
   * that don't carry it.
   */
  recitationsCount?: number | null;
  /**
   * Sprint 8 — country / region of the reciter (e.g. "Egypt", "Saudi
   * Arabia", "Morocco"). Optional + nullable for back-compat with catalog
   * snapshots predating Sprint 8. Source-of-truth lives in
   * `planning/reciter-bios-template.csv`; gets baked into `catalog.json`
   * via `scripts/generate-catalog.mjs`. Drives the "Browse by Country" home
   * row when populated for enough reciters (gated on the
   * `qariahCountryRow` feature flag).
   */
  country?: string | null;
}

export interface Rewayat {
  id: string;
  reciter_id: string;
  name: string; // e.g., "Hafs A'n Assem"
  style: string; // 'murattal', 'mojawwad', 'molim' (with optional number for duplicates)
  server: string;
  surah_total: number;
  surah_list: (number | null)[];
  source_type: string;
  created_at: string;
  mp3quran_read_id?: number;
  qdc_reciter_id?: number;
}

// Mutable array — populated in-place by dataService after API fetch.
// Do NOT reassign this variable; mutate it with splice() to preserve references.
export const RECITERS: Reciter[] = [];
