// @ai-generated
import {SURAHS} from '@/data/surahData';
import {currentLanguage, type AppLanguage} from './language';
import {
  DIGIT_ZERO,
  SOURCE_LANGUAGE,
  getLanguageConfig,
  type Digits,
} from './languages';
import {loadLanguageResources} from './resources';

/**
 * Internal sentinel artist string stored on untagged user uploads
 * (see `utils/track.ts`). Localized to `home:home.myRecitations` at display
 * time while keeping stored metadata and sentinel comparisons intact.
 */
export const DEFAULT_UPLOAD_ARTIST = 'My Recitations';

function getDefaultUploadArtistDisplay(language: AppLanguage): string {
  const localized = (
    loadLanguageResources(language).home as {home?: {myRecitations?: string}}
  ).home?.myRecitations;
  if (localized) {
    return localized;
  }
  const source = (
    loadLanguageResources(SOURCE_LANGUAGE).home as {
      home?: {myRecitations?: string};
    }
  ).home?.myRecitations;
  return source ?? DEFAULT_UPLOAD_ARTIST;
}

function reciterNameKey(name: string): string {
  return name.toLowerCase().replace(/[^a-z0-9]/g, '');
}

interface ArabicReciterNames {
  byId: Readonly<Record<string, string>>;
  byKey: ReadonlyMap<string, string>;
}

let arabicReciterNames: ArabicReciterNames | null = null;

/** Bundled Arabic reciter names, loaded lazily only when Arabic script names are shown. */
function getArabicReciterNames(): ArabicReciterNames {
  if (!arabicReciterNames) {
    const byId: Record<string, string> = require('@/data/reciterNamesAr.json');
    const fallback: {
      id: string;
      name: string;
    }[] = require('@/data/reciters-fallback.json');
    const byKey = new Map<string, string>();
    for (const reciter of fallback) {
      const arabic = byId[reciter.id];
      if (arabic) {
        byKey.set(reciterNameKey(reciter.name), arabic);
      }
    }
    arabicReciterNames = {byId, byKey};
  }
  return arabicReciterNames;
}

/** Converts ASCII digits to the given CLDR numbering system (`latn`, `arab`, `arabext`, `deva`, `beng`). */
export function convertDigits(value: string | number, digits: Digits): string {
  const text = String(value);
  const zero = DIGIT_ZERO[digits];
  if (zero === DIGIT_ZERO.latn) {
    return text;
  }
  return text.replace(/[0-9]/g, digit =>
    String.fromCodePoint(zero + Number(digit)),
  );
}

/** Converts ASCII digits to the language's digits (e.g. Arabic-Indic for Arabic, Bengali for Bengali). */
export function localizeDigits(
  value: string | number,
  language: AppLanguage = currentLanguage,
): string {
  return convertDigits(value, getLanguageConfig(language).digits);
}

/**
 * Locale-aware uppercase conversion. Preserves Turkish dotted/dotless I rules
 * (`i` -> `İ`, `ı` -> `I`) instead of raw ASCII `.toUpperCase()`.
 */
export function toLocaleUpper(
  text: string,
  language: AppLanguage = currentLanguage,
): string {
  return text.toLocaleUpperCase(language);
}

function usesArabicScriptNames(language: AppLanguage): boolean {
  return getLanguageConfig(language).scriptNameContent === 'ar';
}

/** Decimal separator that matches the language's digits. */
export function decimalSeparator(
  language: AppLanguage = currentLanguage,
): string {
  return getLanguageConfig(language).decimalSeparator;
}

/**
 * Effective grouping separator for UI rendering.
 * Manrope lacks the Unicode Narrow No-Break Space (`U+202F`) glyph that CLDR
 * specifies for French, causing tofu boxes; substitute standard NBSP (`U+00A0`),
 * which every Manrope weight covers.
 */
export function renderGroupSeparator(
  language: AppLanguage = currentLanguage,
): string {
  const {groupSeparator, uiFont} = getLanguageConfig(language);
  if (uiFont === 'manrope' && groupSeparator === '\u202f') {
    return '\u00a0';
  }
  return groupSeparator;
}

/**
 * Formats an integer with CLDR grouping separators (including South Asian
 * secondary grouping of 2 digits for lakh/crore) and localized digits.
 */
export function formatNumber(
  value: number,
  language: AppLanguage = currentLanguage,
): string {
  const {secondaryGroupSize} = getLanguageConfig(language);
  const groupSeparator = renderGroupSeparator(language);
  const integer = Math.trunc(value);
  const digits = Math.abs(integer).toString();
  // First group of 3 from the right, then groups of `secondaryGroupSize`.
  const head = digits.slice(0, -3);
  const groups = head
    ? [
        ...(head.match(
          new RegExp(
            `\\d{1,${secondaryGroupSize}}(?=(\\d{${secondaryGroupSize}})*$)`,
            'g',
          ),
        ) ?? []),
        digits.slice(-3),
      ]
    : [digits];
  const grouped = (integer < 0 ? '-' : '') + groups.join(groupSeparator);
  return localizeDigits(grouped, language);
}

interface NamedSurah {
  name: string;
  name_arabic: string;
}

/** Surah name for display: the Arabic name or the Latin transliteration. */
export function getSurahDisplayName(
  surah: NamedSurah,
  language: AppLanguage = currentLanguage,
): string {
  return usesArabicScriptNames(language) ? surah.name_arabic : surah.name;
}

interface TranslatedSurah {
  translated_name_english: string;
}

/**
 * English meaning of a surah name (e.g. "The Opener"). Only English shows
 * it: the data is English, and other languages show the name itself.
 */
export function getSurahMeaning(
  surah: TranslatedSurah,
  language: AppLanguage = currentLanguage,
): string | null {
  return language === SOURCE_LANGUAGE ? surah.translated_name_english : null;
}

interface TitledTrack {
  title: string;
  surahId?: string;
  isUserUpload?: boolean;
}

/**
 * Track title for display. Surah tracks are titled with the English surah
 * name when queued, so the Arabic name is resolved from `surahId` when the
 * language shows Arabic script names. User uploads keep their own titles.
 */
export function getTrackDisplayTitle(
  track: TitledTrack,
  language: AppLanguage = currentLanguage,
): string {
  if (
    !usesArabicScriptNames(language) ||
    track.isUserUpload ||
    !track.surahId
  ) {
    return track.title;
  }
  const surah = SURAHS[Number(track.surahId) - 1];
  return surah ? surah.name_arabic : track.title;
}

interface NamedReciter {
  id?: string;
  name: string;
  name_arabic?: string | null;
}

/**
 * Reciter name for display. Languages that show Arabic script names prefer the
 * API's `name_arabic`, then the bundled Arabic name (matched by id, then by
 * English name). Everything else shows the English name. Reciter names are
 * data, not UI strings: they never go in the locale files (see
 * docs/i18n/README.md).
 */
export function getReciterDisplayName(
  reciter: NamedReciter,
  language: AppLanguage = currentLanguage,
): string {
  if (!usesArabicScriptNames(language)) {
    return reciter.name;
  }
  if (reciter.name_arabic) {
    return reciter.name_arabic;
  }
  if (reciter.id) {
    const byId = getArabicReciterNames().byId[reciter.id];
    if (byId) {
      return byId;
    }
  }
  return (
    getArabicReciterNames().byKey.get(reciterNameKey(reciter.name)) ??
    reciter.name
  );
}

/**
 * Artist line on a queued track. Uploads keep custom artist names verbatim,
 * while the default untagged `'My Recitations'` sentinel localizes to
 * `home:home.myRecitations`.
 */
export function getTrackArtistDisplay(
  track: {artist: string; reciterId?: string; isUserUpload?: boolean},
  language: AppLanguage = currentLanguage,
): string {
  if (track.isUserUpload) {
    if (!track.artist || track.artist === DEFAULT_UPLOAD_ARTIST) {
      return getDefaultUploadArtistDisplay(language);
    }
    return track.artist;
  }
  if (!usesArabicScriptNames(language) || !track.reciterId) {
    return track.artist;
  }
  return getReciterDisplayName(
    {id: track.reciterId, name: track.artist},
    language,
  );
}
