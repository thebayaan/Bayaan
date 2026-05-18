/**
 * Qariah v2 — Feature flags.
 *
 * Hide upstream Bayaan features that Qariah v2 doesn't ship at launch.
 * **Never delete** the upstream code — deletions cause merge conflicts on
 * every weekly upstream sync. Hide behind a flag instead, and the flag flips
 * back on (or the feature un-hides) when Qariah is ready to launch it.
 *
 * Conforms to upstream's RFC-007 feature-flag layer (merge ebf37ea): same
 * `featureFlags as const` shape + `FeatureFlag` keyof type + `isFeatureEnabled`
 * reader. Qariah extends with extra fork-only keys (qfAuth, qfUserStateSync,
 * ayahFollowAlong) — these widen the `FeatureFlag` union automatically via
 * `keyof typeof`.
 *
 * Status legend on each flag:
 *   - `// v2`        — final state for v2 launch
 *   - `// v2.x`      — re-evaluate in a v2.x sprint
 *   - `// permanent` — Qariah will never ship this; not coming back
 */

export const featureFlags = {
  // ───────── Hidden in v2 (revisitable in v2.x) ─────────

  /** Adhkar / Tasbeeh module — no women-audio canon at launch. */
  adhkar: false, // v2.x

  /** Ambient audio overlay during reading sessions. Bayaan-specific UX polish. */
  ambientAudioOverlay: true, // v2

  /** User uploads / custom MP3 imports. DRM ambiguity, malware risk. */
  userUploads: false, // v2.x

  /** Word-by-word transliteration overlay. Separate render path. */
  wordByWordTransliteration: false, // v2.x

  /** Push notifications (FCM). Defer until Qariah has a content cadence to push. */
  pushNotifications: false, // v2.x

  /** Colored highlights (5 colors) — keep simple binary bookmarks for v2. */
  coloredHighlights: false, // v2.x

  /** Per-verse text notes. Native QF resource fits when un-hidden. */
  verseNotes: true, // v2 — Sprint 18 launch (local-only baseline; QF sync ships in Slice B)

  /**
   * Sprint 18 — Recent reading carousel (replaces the single CONTINUE READING
   * hero with a horizontal rail of the last 5 stopping points). Falls back to
   * the single-hero behavior when false. Pairs with upstream RFC-011
   * (`branding.continueReadingHistorySize?: number`).
   */
  qariahRecentPagesCarousel: true, // v2 (degrades to single hero when false)

  // ───────── Permanently dropped ─────────

  /** Background video overlay (legacy Flutter Qariah feature). Not in upstream; not coming back. */
  backgroundVideoOverlay: false, // permanent

  // ───────── Kept (great features upstream ships polished) ─────────

  /** Multi-translation overlay + reordering. */
  multiTranslation: true, // v2

  /** Tafsir overlay. */
  tafsir: true, // v2

  /** Sleep timer. Standard Quran-app feature. */
  sleepTimer: true, // v2

  // ───────── Qariah-only features ─────────

  /** QF OAuth sign-in flow. Upstream has no auth. */
  qfAuth: true, // v2

  /** Sync user state to QF user-data API. Restore-on-reinstall. */
  qfUserStateSync: true, // v2

  /** Ayah follow-along highlight. Works for reciters with timing data. */
  ayahFollowAlong: true, // v2 (degrades gracefully when timing data is missing)

  // ───────── Sprint 8 — feedback-driven home rows (Qariah-only) ─────────

  /**
   * Home-row: "Browse by Country/Region". Surfaces reciters grouped by
   * `Reciter.country`. Hidden until the catalog has country values populated
   * (planning/reciter-bios-template.csv is the source-of-truth; data ships
   * via the catalog regen pipeline).
   */
  qariahCountryRow: true, // v2.x — Sprint 14: catalog now has country for all 63 reciters

  /**
   * Home-row: "Browse by Translation". Surfaces translations available in
   * the app, keyed off the multi-translation feature. Hidden until
   * translation metadata is curated for the home surface.
   */
  qariahTranslationsRow: false, // v2.x — flip to true once translation metadata is curated

  // (Sprint 17 S17.7 — 11 dead qariah*Row flags removed after Sprint 15
  // S15.1's `branding.homeRowConfig.enabled` became the sole driver for
  // which home rows appear. Removed: qariahMostPlayedRow, qariahTrendingRow,
  // qariahFollowAlongRow, qariahExclusivesRow, qariahExploreBySurahRow,
  // qariahNewToQuranRow, qariahFeaturedRecitersRow, qariahYourPlaylistsRow,
  // qariahBestForTajweedRow, qariahBestForMemorizationRow,
  // qariahFromCollectionRow. Live row flags retained below.)

  // ───────── Sprint 11 — Browse filter overrides (Qariah-only) ─────────

  /**
   * Browse → Filter modal: "Recitation Styles" section (Mojawwad / Molim /
   * Murattal chips). Bayaan uses this taxonomy; Qariah's female-reciter
   * catalog does not categorize reciters this way.
   * Hiding the section prevents user confusion without touching Bayaan's
   * filter data model — `FilterOptions.styles` field remains on the type
   * but is always treated as empty when this flag is off.
   */
  qariahRecitationStyleFilter: false, // permanent — Qariah does not use this taxonomy

  // ───────── Sprint 13 — Listen tab redesign (Qariah-only) ─────────

  /**
   * Sprint 14 — Listen-tab top region: 3-tile grid (Reciters + Surahs
   * stacked left, tall Shuffle right). Replaces the Sprint 13 stacked
   * BrowseAllHero + RandomRecitationHero layout. Setting this `false`
   * falls back to the upstream `RecitersHero` (BrowseAllHero stacked
   * over RandomRecitationHero).
   */
  qariahListenTabTopGrid: true, // v2

  /**
   * Home-row: "Honored Reciters". Curated collection of reciters in
   * `HONORED_RECITER_NAMES` (data/reciterCollections.ts). Empty until
   * the Sprint 13 curation CSV is filled and applied. Auto-hides when
   * the resolved list is empty.
   */
  qariahHonoredRecitersRow: true, // v2 (auto-hides when empty)

  /**
   * Home-row: "Paradise Reciters". Curated collection — same pattern as
   * Honored. Empty until curation lands.
   */
  qariahParadiseRecitersRow: true, // v2 (auto-hides when empty)

  /**
   * Home-row: "Newly Added". Filters `RECITERS` by `Reciter.date` within
   * the last 30 days. Today's catalog has no reciters in that window;
   * the row auto-hides when empty and populates as new reciters land via
   * `scripts/generate-catalog.mjs`.
   */
  qariahNewlyAddedRow: true, // v2 (auto-hides when empty)

  /**
   * Home-row: "Full Recording". Reciters who have at least one rewayat
   * covering all 114 surahs. Today the catalog has 2 (Hajjah Maria Ulfah
   * and Zaynab Talha) — populates as catalog grows.
   */
  qariahFullRecordingRow: true, // v2 (auto-hides when empty)

  /**
   * `BrowseAllHero` background: when true, renders an animated mosaic of
   * reciter photos pulled from `catalog.json` `image_url`; when false,
   * falls back to the Sprint 0 colored-tile mosaic. Flag is the perf-
   * degradation safety valve — flip to false if ~280 `<Image>` tiles
   * drop frames on low-end devices.
   */
  qariahReciterFaceCollage: true, // v2 (fallback to colored tiles when false)

} as const;

export type FeatureFlag = keyof typeof featureFlags;

/** Read a feature flag. Prefer this over direct object access. */
export function isFeatureEnabled(flag: FeatureFlag): boolean {
  return featureFlags[flag];
}
