/**
 * Sprint 8 — translation home-row registry.
 *
 * Surfaces translation languages on the home tab as a parallel concept to
 * Rewayat / Country (browse-by axis). The actual translation **content**
 * already ships via Bayaan upstream (multiTranslation feature flag); this
 * module only owns the **home-row presentation** of which translations to
 * highlight.
 *
 * Hidden behind the `qariahTranslationsRow` feature flag until the user
 * curates which translations to surface and we wire the destination
 * screen.
 *
 * Future work:
 *   - Wire to the actual translation registry (likely under
 *     `services/translations/` or `data/translations/`) to pull live
 *     counts of available reciters/recitations per translation language.
 *   - Decide a destination screen for the "Browse by Translation" link.
 */

export interface TranslationInfo {
  /** Kebab-case slug — e.g. "english", "urdu". */
  id: string;
  /** Display name — e.g. "English", "اردو". */
  name: string;
  /** ISO 639-1 / 639-2 language code — e.g. "en", "ur". */
  languageCode: string;
  /** Number of curated translations or reciters tied to this language. */
  itemCount: number;
}

const CURATED_TRANSLATIONS: readonly TranslationInfo[] = [
  // Populate with the translations Qariah wants to highlight on home.
  // Examples (uncomment + adjust as the upstream multiTranslation registry
  // is queried for live counts):
  //
  // {id: 'english', name: 'English', languageCode: 'en', itemCount: 0},
  // {id: 'urdu', name: 'اردو', languageCode: 'ur', itemCount: 0},
  // {id: 'french', name: 'Français', languageCode: 'fr', itemCount: 0},
  // {id: 'spanish', name: 'Español', languageCode: 'es', itemCount: 0},
  // {id: 'malay', name: 'Bahasa Melayu', languageCode: 'ms', itemCount: 0},
];

/** All curated translations — empty until populated. */
export function getAllTranslations(): TranslationInfo[] {
  return [...CURATED_TRANSLATIONS];
}
