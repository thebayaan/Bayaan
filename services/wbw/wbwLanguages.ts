// @ai-generated
/**
 * Word-by-word (WBW) translation language registry for Quran.com API v4.
 *
 * Verified live against:
 *   - `GET https://api.quran.com/api/v4/resources/word_by_word_translations`
 *   - `GET https://api.quran.com/api/v4/verses/by_chapter/1?language=<code>&words=true`
 *   - `GET https://api.quran.com/api/v4/verses/by_key/2:255?language=<code>&words=true`
 *
 * Across all 20 shipped Bayaan locales, Quran.com v4 provides distinct WBW
 * word translations for 8 languages:
 *   - Bundled offline: `en` (`data/wbw/wbw-en.db`)
 *   - On-demand (7):   `ur`, `id`, `bn`, `tr`, `fa`, `hi`, `ta`
 *
 * Explicitly excluded:
 *   - `ar`: Arabic speakers do not need non-Arabic WBW glosses, and Word Study
 *     (I'rab / Gharib / Rasm) remains Arabic.
 *   - `fr`, `ms`, `es`, `de`, `ru`, `sw`, `ha`, `uz`, `bs`, `nl`, `ml`:
 *     Quran.com v4 currently falls back to English for these codes, so Bayaan
 *     serves the bundled `wbw-en.db` directly without wasted network requests.
 *
 * No React Native imports: Node scripts (`scripts/fetch-wbw-translations.js`)
 * and Jest tests can rely on the same metadata without RN runtime shims.
 */

import type {Script} from '@/i18n/languages';

export type WbwDirection = 'ltr' | 'rtl';

/** Bundled offline fallback WBW language (`data/wbw/wbw-en.db`). */
export const WBW_BUNDLED_LANGUAGE = 'en' as const;

/**
 * Shipped non-EN/AR languages with verified distinct Quran.com v4 WBW glosses.
 * Ordered by audience size / rollout priority.
 */
export const WBW_ON_DEMAND_LANGUAGES = [
  'ur',
  'id',
  'bn',
  'tr',
  'fa',
  'hi',
  'ta',
] as const;

export type WbwOnDemandLanguageCode = (typeof WBW_ON_DEMAND_LANGUAGES)[number];

/** Every shipped language that has distinct Quran.com v4 WBW translations. */
export const WBW_SUPPORTED_LANGUAGE_CODES = [
  WBW_BUNDLED_LANGUAGE,
  ...WBW_ON_DEMAND_LANGUAGES,
] as const;

export type WbwLanguageCode = (typeof WBW_SUPPORTED_LANGUAGE_CODES)[number];

export interface WbwLanguageConfig {
  /** Bayaan `AppLanguage` code (never `'ar'`). */
  code: WbwLanguageCode;
  /** ISO language parameter passed to Quran.com API v4 (`?language=`). */
  quranComLang: string;
  /** Quran.com v4 `/resources/word_by_word_translations` resource ID. */
  quranComResourceId: number;
  /** Writing direction of the word gloss text (`'rtl'` for Urdu & Persian). */
  direction: WbwDirection;
  /** ISO 15924 script code of the word glosses. */
  script: Script;
  /** True only for English, which is bundled offline in `data/wbw/wbw-en.db`. */
  bundled: boolean;
}

export const WBW_SUPPORTED_LANGUAGES: Readonly<
  Record<WbwLanguageCode, WbwLanguageConfig>
> = {
  en: {
    code: 'en',
    quranComLang: 'en',
    quranComResourceId: 59,
    direction: 'ltr',
    script: 'Latn',
    bundled: true,
  },
  ur: {
    code: 'ur',
    quranComLang: 'ur',
    quranComResourceId: 104,
    direction: 'rtl',
    script: 'Arab',
    bundled: false,
  },
  id: {
    code: 'id',
    quranComLang: 'id',
    quranComResourceId: 100,
    direction: 'ltr',
    script: 'Latn',
    bundled: false,
  },
  bn: {
    code: 'bn',
    quranComLang: 'bn',
    quranComResourceId: 99,
    direction: 'ltr',
    script: 'Beng',
    bundled: false,
  },
  tr: {
    code: 'tr',
    quranComLang: 'tr',
    quranComResourceId: 555,
    direction: 'ltr',
    script: 'Latn',
    bundled: false,
  },
  fa: {
    code: 'fa',
    quranComLang: 'fa',
    quranComResourceId: 552,
    direction: 'rtl',
    script: 'Arab',
    bundled: false,
  },
  hi: {
    code: 'hi',
    quranComLang: 'hi',
    quranComResourceId: 551,
    direction: 'ltr',
    script: 'Deva',
    bundled: false,
  },
  ta: {
    code: 'ta',
    quranComLang: 'ta',
    quranComResourceId: 554,
    direction: 'ltr',
    script: 'Taml',
    bundled: false,
  },
};

function normalizeCode(code: string | null | undefined): string {
  if (!code) return '';
  return code.trim().toLowerCase().split(/[-_]/)[0] ?? '';
}

/** True when `code` has distinct Quran.com v4 WBW data (excludes `'ar'`). */
export function isWbwSupportedLanguage(
  code: string | null | undefined,
): code is WbwLanguageCode {
  const normalized = normalizeCode(code);
  return Object.prototype.hasOwnProperty.call(
    WBW_SUPPORTED_LANGUAGES,
    normalized,
  );
}

/** True when `code` is a non-EN/AR language fetched on demand from Quran.com v4. */
export function isWbwOnDemandLanguage(
  code: string | null | undefined,
): code is WbwOnDemandLanguageCode {
  const normalized = normalizeCode(code);
  return (
    normalized !== WBW_BUNDLED_LANGUAGE &&
    Object.prototype.hasOwnProperty.call(WBW_SUPPORTED_LANGUAGES, normalized)
  );
}

/** Returns the WBW language metadata, or `null` for `'ar'` / unsupported codes. */
export function getWbwLanguageConfig(
  code: string | null | undefined,
): WbwLanguageConfig | null {
  const normalized = normalizeCode(code);
  if (!isWbwSupportedLanguage(normalized)) return null;
  return WBW_SUPPORTED_LANGUAGES[normalized];
}

/**
 * Resolves an app language code to the WBW dataset language to serve.
 *
 * - `'ur'`, `'id'`, `'bn'`, `'tr'`, `'fa'`, `'hi'`, `'ta'` -> themselves
 * - `'en'`, `'ar'`, and unsupported locales -> `'en'` (bundled offline DB,
 *   zero network fetches)
 */
export function resolveWbwLanguage(
  appLanguage: string | null | undefined,
): WbwLanguageCode {
  const normalized = normalizeCode(appLanguage);
  if (isWbwSupportedLanguage(normalized)) return normalized;
  return WBW_BUNDLED_LANGUAGE;
}

/**
 * Writing direction for WBW gloss text in `language`.
 *
 * Returns `'rtl'` only for Arabic-script WBW gloss languages (`'ur'`, `'fa'`).
 * Returns `'ltr'` for `'en'`, `'ar'` (whose bundled WBW fallback is English),
 * and all LTR / unsupported languages.
 */
export function getWbwGlossDirection(
  language: string | null | undefined,
): WbwDirection {
  const resolved = resolveWbwLanguage(language);
  return WBW_SUPPORTED_LANGUAGES[resolved].direction;
}

export function isWbwGlossRTL(language: string | null | undefined): boolean {
  return getWbwGlossDirection(language) === 'rtl';
}
