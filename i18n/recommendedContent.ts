// @ai-generated
// Language-aware recommended Quran translation & tafseer registry covering
// every shipped UI language. Used both by Settings -> Translations & Tafaseer
// (to highlight and pin the top edition for the user's language) and by the
// future onboarding language-selection download flow.
//
// No React Native imports: safe for scripts, Jest, and pure-TS callers.
import {AVAILABLE_TAFASEER} from '@/data/availableTafaseer';
import {AVAILABLE_TRANSLATIONS} from '@/data/availableTranslations';
import {
  BUNDLED_TRANSLATIONS,
  type BundledTranslationId,
  type RemoteTranslationEdition,
} from '@/types/translation';
import type {TafseerEdition} from '@/types/tafseer';
import type {AppLanguage} from './languages';

/** Bundled English translation active by default before any download. */
export const DEFAULT_TRANSLATION_ID: BundledTranslationId = 'saheeh';

/** Bundled English tafseer imported offline on first launch (TafseerDbService). */
export const BUNDLED_TAFSEER_ID = '169';

export interface RecommendedLanguageContent {
  /**
   * Recommended Quran translation edition ID (either a bundled ID like
   * `'saheeh'` or a downloadable ID in `AVAILABLE_TRANSLATIONS`), or `null`
   * when the language does not need a translation (Arabic).
   */
  translationId: string | null;
  /**
   * Recommended native Tafseer ID in `AVAILABLE_TAFASEER`, or `null` when no
   * hosted tafseer is available from the current provider for this language.
   */
  tafseerId: string | null;
}

/**
 * Curated default translation and tafseer recommendation for each of Bayaan's
 * 20 shipped UI languages.
 *
 * Every non-null `translationId` is verified against `BUNDLED_TRANSLATIONS`
 * (for English) or `AVAILABLE_TRANSLATIONS` (for all 18 non-EN/AR locales).
 * Every non-null `tafseerId` is verified against `AVAILABLE_TAFASEER`
 * (Quran.com v4 `/api/v4/resources/tafsirs`).
 */
export const RECOMMENDED_CONTENT_BY_LANGUAGE: Readonly<
  Record<AppLanguage, RecommendedLanguageContent>
> = {
  en: {translationId: 'saheeh', tafseerId: '169'},
  ar: {translationId: null, tafseerId: '16'},
  id: {translationId: 'id.indonesian', tafseerId: null},
  ur: {translationId: 'ur.jalandhry', tafseerId: '160'},
  tr: {translationId: 'tr.diyanet', tafseerId: null},
  fr: {translationId: 'fr.hamidullah', tafseerId: null},
  bn: {translationId: 'bn.bengali', tafseerId: '164'},
  ms: {translationId: 'ms.basmeih', tafseerId: null},
  fa: {translationId: 'fa.fooladvand', tafseerId: null},
  es: {translationId: 'es.garcia', tafseerId: null},
  de: {translationId: 'de.bubenheim', tafseerId: null},
  ru: {translationId: 'ru.kuliev', tafseerId: '170'},
  hi: {translationId: 'hi.hindi', tafseerId: null},
  sw: {translationId: 'sw.barwani', tafseerId: null},
  ha: {translationId: 'ha.gumi', tafseerId: null},
  uz: {translationId: 'uz.sodik', tafseerId: null},
  bs: {translationId: 'bs.korkut', tafseerId: null},
  nl: {translationId: 'nl.siregar', tafseerId: null},
  ml: {translationId: 'ml.abdulhameed', tafseerId: null},
  ta: {translationId: 'ta.tamil', tafseerId: null},
};

const TRANSLATIONS_BY_ID: ReadonlyMap<string, RemoteTranslationEdition> =
  new Map(AVAILABLE_TRANSLATIONS.map(e => [e.identifier, e]));

const TAFSEER_BY_ID: ReadonlyMap<string, TafseerEdition> = new Map(
  AVAILABLE_TAFASEER.map(e => [e.identifier, e]),
);

function isBundledTranslationId(id: string): id is BundledTranslationId {
  return Object.prototype.hasOwnProperty.call(BUNDLED_TRANSLATIONS, id);
}

export function getRecommendedContentForLanguage(
  lang: AppLanguage,
): RecommendedLanguageContent {
  return RECOMMENDED_CONTENT_BY_LANGUAGE[lang];
}

export function isRecommendedTranslation(
  editionId: string,
  lang: AppLanguage,
): boolean {
  return RECOMMENDED_CONTENT_BY_LANGUAGE[lang]?.translationId === editionId;
}

export function isRecommendedTafseer(
  editionId: string,
  lang: AppLanguage,
): boolean {
  return RECOMMENDED_CONTENT_BY_LANGUAGE[lang]?.tafseerId === editionId;
}

export interface RecommendedDownloads {
  language: AppLanguage;
  /**
   * Recommended remote translation that still needs to be downloaded, or
   * `null` for English (bundled), Arabic (no translation needed), or when
   * already downloaded.
   */
  translation: RemoteTranslationEdition | null;
  /**
   * Recommended remote tafseer that still needs to be downloaded, or `null`
   * for English (bundled `'169'`), languages without a hosted tafseer yet, or
   * when already downloaded.
   */
  tafseer: TafseerEdition | null;
  /** True when at least one recommended download is still pending. */
  hasPendingDownloads: boolean;
}

/**
 * Returns the recommended Quran translation and/or tafseer that are not yet
 * available offline for `lang`. Designed so the future onboarding language
 * picker can directly ask non-English users to download their native content
 * in one tap.
 */
export function getRecommendedDownloadsForLanguage(
  lang: AppLanguage,
  downloadedTranslationIds: Iterable<string> = [],
  downloadedTafseerIds: Iterable<string> = [],
): RecommendedDownloads {
  const recommended = RECOMMENDED_CONTENT_BY_LANGUAGE[lang];
  const downloadedTranslations =
    downloadedTranslationIds instanceof Set
      ? downloadedTranslationIds
      : new Set(downloadedTranslationIds);
  const downloadedTafaseer =
    downloadedTafseerIds instanceof Set
      ? downloadedTafseerIds
      : new Set(downloadedTafseerIds);

  let translation: RemoteTranslationEdition | null = null;
  if (
    recommended.translationId !== null &&
    !isBundledTranslationId(recommended.translationId) &&
    !downloadedTranslations.has(recommended.translationId)
  ) {
    translation = TRANSLATIONS_BY_ID.get(recommended.translationId) ?? null;
  }

  let tafseer: TafseerEdition | null = null;
  if (
    recommended.tafseerId !== null &&
    recommended.tafseerId !== BUNDLED_TAFSEER_ID &&
    !downloadedTafaseer.has(recommended.tafseerId)
  ) {
    tafseer = TAFSEER_BY_ID.get(recommended.tafseerId) ?? null;
  }

  return {
    language: lang,
    translation,
    tafseer,
    hasPendingDownloads: translation !== null || tafseer !== null,
  };
}
