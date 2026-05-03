/**
 * Qariah v2 — Feature flags.
 *
 * Hide upstream Bayaan features that Qariah v2 doesn't ship at launch.
 * **Never delete** the upstream code — deletions cause merge conflicts on
 * every weekly upstream sync. Hide behind a flag instead, and the flag flips
 * back on (or the feature un-hides) when Qariah is ready to launch it.
 *
 * The long-term goal is for Bayaan upstream to read its own feature gates
 * from a compatible flag layer, so Qariah's delta is just different flag
 * values. PR multi-tenant feature-flag refactors upstream — see
 * CONTRIBUTING-QARIAH.md.
 *
 * Status legend on each flag:
 *   - `// v2`        — final state for v2 launch
 *   - `// v2.x`      — re-evaluate in a v2.x sprint
 *   - `// permanent` — Qariah will never ship this; not coming back
 */

export const featureFlags = {
  // ───────── Hidden in v2 (revisitable in v2.x) ─────────

  /** Adhkar / Tasbeeh module — no female-audio canon at launch. */
  adhkar: false, // v2.x

  /** Ambient audio overlay during reading sessions. Bayaan-specific UX polish. */
  ambientAudioOverlay: false, // v2.x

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

  /** Background video overlay (legacy Flutter Qariah feature). Not in Bayaan; not coming back. */
  backgroundVideoOverlay: false, // permanent

  // ───────── Kept (great features Bayaan ships polished) ─────────

  /** Multi-translation overlay + reordering. Bayaan's UI is solid. */
  multiTranslation: true, // v2

  /** Tafsir overlay. Bayaan's Quran.com integration is solid. */
  tafsir: true, // v2

  /** Sleep timer. Standard Quran-app feature. */
  sleepTimer: true, // v2

  // ───────── Qariah-only features ─────────

  /** QF OAuth sign-in flow. Bayaan has no auth. */
  qfAuth: true, // v2

  /** Sync user state to QF user-data API. Restore-on-reinstall. */
  qfUserStateSync: true, // v2

  /** Ayah follow-along highlight. Works for reciters with timing data. */
  ayahFollowAlong: true, // v2 (degrades gracefully when timing data is missing)
} as const;

export type FeatureFlag = keyof typeof featureFlags;

/** Read a feature flag. Use this in code instead of the raw object access. */
export function isFeatureEnabled(flag: FeatureFlag): boolean {
  return featureFlags[flag];
}
