/**
 * Bayaan feature flags.
 *
 * All flags default to true — Bayaan ships every feature.
 * Forks override by replacing this file with their own values.
 *
 * These flags are for fork-configurable feature gating, not per-user A/B tests.
 * Use a runtime experiment framework for user-targeted rollouts.
 *
 * See docs/rfcs/007-app-layer-multi-tenancy.md.
 */
export const featureFlags = {
  adhkar: false, // Qariah: no women-audio canon at launch
  ambientAudioOverlay: false, // Qariah: not part of the women-reciter mission
  userUploads: false, // Qariah: DRM ambiguity, malware risk
  wordByWordTransliteration: false, // Qariah: a separate render path
  pushNotifications: false, // Qariah: no reader in either repo
  coloredHighlights: false, // Qariah: simple binary bookmarks
  verseNotes: true,
  backgroundVideoOverlay: false, // deprecated; removed from UI
  multiTranslation: true,
  tafsir: true,
  sleepTimer: true,
  // @ai Qariah-only (Sprint 30, TECH_DEBT #116): on a cold cache the catalog
  // loads from the bundled assets/data/catalog.json at once and the live one
  // in the background; false = the blocking first-launch fetch. The other
  // Qariah flags are in config/qariahFeatureFlags.ts; this one moves there
  // when its reader, services/dataService.ts, reads isQariahFeatureEnabled.
  bundleFirstCatalog: true,
} as const;

export type FeatureFlag = keyof typeof featureFlags;

/** Read a feature flag. Prefer this over direct object access. */
export function isFeatureEnabled(flag: FeatureFlag): boolean {
  return featureFlags[flag];
}
