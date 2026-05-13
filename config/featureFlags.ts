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
  verseNotes: false, // v2.x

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
  qariahCountryRow: false, // v2.x — flip to true once catalog has country values

  /**
   * Home-row: "Browse by Translation". Surfaces translations available in
   * the app, keyed off the multi-translation feature. Hidden until
   * translation metadata is curated for the home surface.
   */
  qariahTranslationsRow: false, // v2.x — flip to true once translation metadata is curated

  /**
   * Home-row: "Most Played by You". Backed by `LocalAggregationStore`
   * (MMKV, pure client). Always safe to show — degrades to hidden when
   * the user hasn't listened to anything yet.
   */
  qariahMostPlayedRow: true, // v2 (auto-hides when empty)

  /**
   * Home-row: "Trending This Week". Backed by a server-side aggregate
   * of `playback_started` events published as static JSON to R2 by
   * `scripts/publish-trending-reciters.mjs`. The client fetches with no
   * auth — same path as the catalog. Auto-hides when the upstream JSON
   * is missing (404), empty, or unreachable. Safe to leave on.
   */
  qariahTrendingRow: true, // v2 (auto-hides when empty / unreachable)

  /**
   * Home-row: "Follow Along". Surfaces reciters with verse-by-verse
   * timing data. Hidden in v2 for home-tab simplification — the
   * follow-along feature itself remains available on individual
   * reciter pages (gated by `ayahFollowAlong`).
   */
  qariahFollowAlongRow: false, // v2.x — hidden from home tab; feature still works on reciter pages

  /**
   * Home-row: "Exclusives". Surfaces Bayaan-curated content. Hidden
   * in v2 — Qariah doesn't have an exclusive-content track of its
   * own yet, and the upstream curation surfaces Bayaan brand.
   */
  qariahExclusivesRow: false, // v2.x — flip when Qariah has an exclusive content track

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
} as const;

export type FeatureFlag = keyof typeof featureFlags;

/** Read a feature flag. Prefer this over direct object access. */
export function isFeatureEnabled(flag: FeatureFlag): boolean {
  return featureFlags[flag];
}
