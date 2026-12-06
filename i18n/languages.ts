// @ai-generated
// The single list of UI languages Bayaan ships, and what the app needs to
// know about each one. Code asks this registry for a property ("is this
// language RTL?", "which digits?") instead of comparing language codes, so
// adding a language is a new entry here plus its locale files.
//
// No React Native imports: i18next.config.ts and the Jest suites read this
// file outside the app. See docs/i18n/README.md.

export const SOURCE_LANGUAGE = 'en';

/** Every shipped, beta, or in-progress UI language, as BCP 47 tags without region. */
export const SUPPORTED_LANGUAGES = [
  'en',
  'ar',
  'id',
  'ur',
  'tr',
  'fr',
  'bn',
  'ms',
  'fa',
  'es',
  'de',
  'ru',
  'hi',
  'sw',
  'ha',
  'uz',
  'bs',
  'nl',
  'ml',
  'ta',
] as const;

export type AppLanguage = (typeof SUPPORTED_LANGUAGES)[number];

/** ISO 15924 script code, the same value Intl.Locale#maximize() reports. */
export type Script =
  | 'Latn'
  | 'Arab'
  | 'Beng'
  | 'Deva'
  | 'Taml'
  | 'Mlym'
  | 'Cyrl'
  | 'Ethi'
  | 'Hans'
  | 'Thai'
  | 'Thaa';

/**
 * Scripts where positive or negative letter spacing breaks glyph joining,
 * detaches vowel matras, or splits conjunct ligatures.
 */
export const NO_LETTER_SPACING_SCRIPTS: readonly Script[] = [
  'Arab',
  'Beng',
  'Deva',
  'Taml',
  'Mlym',
  'Thaa',
];

/** CLDR numbering system used for digits in UI text. */
export type Digits = 'latn' | 'arab' | 'arabext' | 'deva' | 'beng';

/**
 * Code point of the digit zero in each numbering system (checked against
 * Intl in the tests). `arabext` is Persian/Urdu-India, `deva` Hindi/Marathi,
 * `beng` Bengali; add a system here before a language can use it.
 */
export const DIGIT_ZERO: Readonly<Record<Digits, number>> = {
  latn: 0x30,
  arab: 0x660,
  arabext: 0x6f0,
  deva: 0x966,
  beng: 0x9e6,
};

/**
 * Font family the Manrope style aliases resolve to (see i18n/fonts.ts).
 * `'system'` delegates to the OS typeface so 40+ scripts ship with 0 MB extra
 * font binary bloat while Latin keeps Manrope and Arabic/Urdu/Persian keep
 * IBM Plex Sans Arabic.
 */
export type UiFont = 'manrope' | 'plexSansArabic' | 'system';

/** Whether UI typography loads bundled font binaries or uses OS system fallback. */
export type FontStrategy = 'bundled' | 'systemFallback';

/** Release readiness lifecycle for a UI language. */
export type LanguageStatus = 'shipped' | 'beta' | 'inProgress';

/** Provenance of a language's translation files (protects hand-crafted locales). */
export type L10nSource = 'source' | 'git' | 'ai' | 'crowdin';

export interface LanguageConfig {
  code: AppLanguage;
  /** The language's name in its own script, shown in the language picker. */
  endonym: string;
  /** English name. Also matches catalogue language fields ("arabic"). */
  englishName: string;
  direction: 'ltr' | 'rtl';
  script: Script;
  digits: Digits;
  /** CLDR separators for `digits` (checked against Intl in the tests). */
  groupSeparator: string;
  decimalSeparator: string;
  /**
   * CLDR secondary grouping size: 3 for 1,234,567; 2 for the South Asian
   * lakh/crore 12,34,567 (Bengali, Hindi, Tamil, Malayalam). The first group
   * from the right is always 3 digits.
   */
  secondaryGroupSize: 2 | 3;
  uiFont: UiFont;
  fontStrategy: FontStrategy;
  /** False for cursive and Indic scripts where letter spacing breaks shaping. */
  allowsLetterSpacing: boolean;
  /**
   * Which script side to show for proper names that exist in Arabic & Latin
   * (surah names, reciter names, calligraphic surah glyph suppression).
   * Arabic-script languages like Urdu use `'ar'` here even when readers do not
   * understand Arabic editorial prose.
   */
  scriptNameContent: 'ar' | 'en';
  /**
   * Which side of editorial prose that only exists in Arabic and English to
   * show: theme passage titles, word-study grammar labels, adhkar
   * super-category titles, and untranslated tafsir catalogue fallbacks.
   */
  bilingualContent: 'ar' | 'en';
  /**
   * Readers understand Arabic: the English translation starts off and tafsir
   * comes before translations. Transliteration also starts off for any
   * Arabic-script language (see `defaultShowTransliteration`).
   */
  understandsArabic: boolean;
  /**
   * 'shipped' languages must be complete (enforced by the locale tests and
   * CI). 'beta' languages are complete enough for opt-in/release exposure with
   * English fallback. 'inProgress' languages may have missing keys and are
   * development-only (once bundled).
   */
  status: LanguageStatus;
  /** Source of truth for translation updates (e.g. 'git' protects hand-crafted Arabic). */
  l10nSource: L10nSource;
}

export const LANGUAGES: Readonly<Record<AppLanguage, LanguageConfig>> = {
  en: {
    code: 'en',
    endonym: 'English',
    englishName: 'English',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'source',
  },
  ar: {
    code: 'ar',
    endonym: 'العربية',
    englishName: 'Arabic',
    direction: 'rtl',
    script: 'Arab',
    digits: 'arab',
    groupSeparator: '٬',
    decimalSeparator: '٫',
    secondaryGroupSize: 3,
    uiFont: 'plexSansArabic',
    fontStrategy: 'bundled',
    allowsLetterSpacing: false,
    scriptNameContent: 'ar',
    bilingualContent: 'ar',
    understandsArabic: true,
    status: 'shipped',
    l10nSource: 'git',
  },
  id: {
    code: 'id',
    endonym: 'Bahasa Indonesia',
    englishName: 'Indonesian',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ur: {
    code: 'ur',
    endonym: 'اردو',
    englishName: 'Urdu',
    direction: 'rtl',
    script: 'Arab',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 3,
    uiFont: 'plexSansArabic',
    fontStrategy: 'bundled',
    allowsLetterSpacing: false,
    scriptNameContent: 'ar',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  tr: {
    code: 'tr',
    endonym: 'Türkçe',
    englishName: 'Turkish',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  fr: {
    code: 'fr',
    endonym: 'Français',
    englishName: 'French',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    // CLDR groups French digits with narrow no-break space (U+202F).
    // formatNumber substitutes U+00A0 when Manrope is active (lacks U+202F).
    groupSeparator: '\u202f',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  bn: {
    code: 'bn',
    endonym: 'বাংলা',
    englishName: 'Bengali',
    direction: 'ltr',
    script: 'Beng',
    digits: 'beng',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 2,
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: false,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ms: {
    code: 'ms',
    endonym: 'Bahasa Melayu',
    englishName: 'Malay',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  fa: {
    code: 'fa',
    endonym: 'فارسی',
    englishName: 'Persian',
    direction: 'rtl',
    script: 'Arab',
    digits: 'arabext',
    groupSeparator: '٬',
    decimalSeparator: '٫',
    secondaryGroupSize: 3,
    uiFont: 'plexSansArabic',
    fontStrategy: 'bundled',
    allowsLetterSpacing: false,
    scriptNameContent: 'ar',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  es: {
    code: 'es',
    endonym: 'Español',
    englishName: 'Spanish',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  de: {
    code: 'de',
    endonym: 'Deutsch',
    englishName: 'German',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ru: {
    code: 'ru',
    endonym: 'Русский',
    englishName: 'Russian',
    direction: 'ltr',
    script: 'Cyrl',
    digits: 'latn',
    groupSeparator: '\u00a0',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  hi: {
    code: 'hi',
    endonym: 'हिन्दी',
    englishName: 'Hindi',
    direction: 'ltr',
    script: 'Deva',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 2,
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: false,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  sw: {
    code: 'sw',
    endonym: 'Kiswahili',
    englishName: 'Swahili',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ha: {
    code: 'ha',
    endonym: 'Hausa',
    englishName: 'Hausa',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 3,
    // Manrope lacks Hausa hooked letters (ɓ, ɗ, ƙ, Ɓ, Ɗ, Ƙ); use OS typeface.
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  uz: {
    code: 'uz',
    endonym: 'O\u2018zbek',
    englishName: 'Uzbek',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '\u00a0',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    // Manrope lacks Uzbek modifier letters (ʻ U+02BB, ʼ U+02BC); use OS typeface.
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  bs: {
    code: 'bs',
    endonym: 'Bosanski',
    englishName: 'Bosnian',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  nl: {
    code: 'nl',
    endonym: 'Nederlands',
    englishName: 'Dutch',
    direction: 'ltr',
    script: 'Latn',
    digits: 'latn',
    groupSeparator: '.',
    decimalSeparator: ',',
    secondaryGroupSize: 3,
    uiFont: 'manrope',
    fontStrategy: 'bundled',
    allowsLetterSpacing: true,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ml: {
    code: 'ml',
    endonym: 'മലയാളം',
    englishName: 'Malayalam',
    direction: 'ltr',
    script: 'Mlym',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 2,
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: false,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
  ta: {
    code: 'ta',
    endonym: 'தமிழ்',
    englishName: 'Tamil',
    direction: 'ltr',
    script: 'Taml',
    digits: 'latn',
    groupSeparator: ',',
    decimalSeparator: '.',
    secondaryGroupSize: 2,
    uiFont: 'system',
    fontStrategy: 'systemFallback',
    allowsLetterSpacing: false,
    scriptNameContent: 'en',
    bilingualContent: 'en',
    understandsArabic: false,
    status: 'shipped',
    l10nSource: 'ai',
  },
};

/** Languages complete enough for release builds. */
export const SHIPPED_LANGUAGES: AppLanguage[] = SUPPORTED_LANGUAGES.filter(
  language => LANGUAGES[language].status === 'shipped',
);

export function isAppLanguage(value: unknown): value is AppLanguage {
  return (
    typeof value === 'string' &&
    SUPPORTED_LANGUAGES.some(language => language === value)
  );
}

export function getLanguageConfig(language: AppLanguage): LanguageConfig {
  return LANGUAGES[language];
}

/** BCP 47 locale for Intl date formatting. */
export function getIntlLocale(language: AppLanguage): string {
  return language === SOURCE_LANGUAGE ? 'en-US' : language;
}
