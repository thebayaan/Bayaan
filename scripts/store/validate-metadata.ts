/**
 * Blocking CI validator for Bayaan's app-store/ metadata, ASO keywords,
 * screenshot copy, and native plist localizations.
 *
 * Usage:
 *   npx tsx scripts/store/validate-metadata.ts
 *   npx tsx scripts/store/validate-metadata.ts --dir path/to/app-store
 */

import * as fs from 'fs';
import * as path from 'path';
import {
  REQUIRED_IOS_PLIST_KEYS,
  STORE_LIMITS,
  charLength,
  extractNormalizedWords,
  getAppStoreDir,
  getArgValue,
  listStringLocales,
  loadKeywordsFile,
  loadLocaleMetadata,
  loadLocaleNativePlist,
  loadLocaleScreenshots,
  loadLocalesMap,
  utf8ByteLength,
} from './lib';
import type {
  IosKeywordEntry,
  LocaleMapEntry,
  LocalesMapFile,
  StoreKeywordsFile,
  StoreLocaleMetadata,
  StoreLocaleNativePlist,
  StoreLocaleScreenshots,
} from './lib';

export type ValidationSeverity = 'error' | 'warning';

export interface ValidationIssue {
  severity: ValidationSeverity;
  scope: string;
  locale: string;
  field: string;
  message: string;
}

export interface ValidationReport {
  issues: ValidationIssue[];
  errors: ValidationIssue[];
  warnings: ValidationIssue[];
  checkedLocales: string[];
  checkedIosKeywordLocales: string[];
  ok: boolean;
}

const BANNED_STORE_TERMS: ReadonlyArray<{label: string; pattern: RegExp}> = [
  {label: '#1', pattern: /(?:^|[\s(])#1(?=$|[\s),.!?:;])/i},
  {label: 'iPhone', pattern: /\biphone\b/i},
  {label: 'iPad', pattern: /\bipad\b/i},
  {label: 'Apple', pattern: /\bapple\b/i},
];

const UNRESOLVED_PLACEHOLDER_PATTERNS: ReadonlyArray<{
  label: string;
  pattern: RegExp;
}> = [
  {label: 'mustache placeholder', pattern: /\{\{[^}]*\}\}/},
  {label: 'TODO/TBD/FIXME marker', pattern: /\b(?:TODO|TBD|FIXME)\b/},
  {label: 'Lorem ipsum', pattern: /\blorem ipsum\b/i},
];

/**
 * Glossary bans per locale.
 * - id & ms: "Ayah" means "father" in Indonesian/Malay; must always use "ayat".
 * - ms: prevent Indonesian vocabulary leaking into Bahasa Melayu copy.
 */
const LOCALE_GLOSSARY_BANS: Readonly<
  Record<string, ReadonlyArray<{term: string; pattern: RegExp; reason: string}>>
> = {
  id: [
    {
      term: 'Ayah',
      pattern: /\bayah\b/i,
      reason: 'In Indonesian, "ayah" means father; use "ayat" instead.',
    },
  ],
  ms: [
    {
      term: 'Ayah',
      pattern: /\bayah\b/i,
      reason: 'In Malay, "ayah" means father; use "ayat" instead.',
    },
    {
      term: 'gratis',
      pattern: /\bgratis\b/i,
      reason: 'Use authentic Malay "percuma" instead of Indonesian "gratis".',
    },
    {
      term: 'unduh',
      pattern: /\bunduh\b/i,
      reason: 'Use authentic Malay "muat turun" instead of Indonesian "unduh".',
    },
    {
      term: 'dzikir',
      pattern: /\bdzikir\b/i,
      reason: 'Use authentic Malay "zikir" instead of Indonesian "dzikir".',
    },
    {
      term: 'hafalan',
      pattern: /\bhafalan\b/i,
      reason: 'Use authentic Malay "hafazan" instead of Indonesian "hafalan".',
    },
  ],
};

/**
 * Required cross-platform locale mappings (including March 31, 2026 ASC
 * ur-PK / bn-BD expansion).
 */
const REQUIRED_PLATFORM_MAPPINGS: Readonly<
  Record<string, {asc: string; play: string}>
> = {
  en: {asc: 'en-US', play: 'en-US'},
  ar: {asc: 'ar-SA', play: 'ar'},
  id: {asc: 'id', play: 'id'},
  ur: {asc: 'ur-PK', play: 'ur'},
  tr: {asc: 'tr', play: 'tr-TR'},
  fr: {asc: 'fr-FR', play: 'fr-FR'},
  bn: {asc: 'bn-BD', play: 'bn-BD'},
  ms: {asc: 'ms', play: 'ms'},
};

function pushIssue(
  issues: ValidationIssue[],
  severity: ValidationSeverity,
  scope: string,
  locale: string,
  field: string,
  message: string,
): void {
  issues.push({severity, scope, locale, field, message});
}

function checkTextPolicies(
  issues: ValidationIssue[],
  scope: string,
  locale: string,
  field: string,
  value: string,
  options: {checkBannedStoreTerms?: boolean} = {},
): void {
  const {checkBannedStoreTerms = true} = options;

  if (checkBannedStoreTerms) {
    for (const rule of BANNED_STORE_TERMS) {
      if (rule.pattern.test(value)) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          field,
          `Contains prohibited store term "${rule.label}".`,
        );
      }
    }
  }

  for (const placeholder of UNRESOLVED_PLACEHOLDER_PATTERNS) {
    if (placeholder.pattern.test(value)) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        field,
        `Contains unresolved ${placeholder.label}.`,
      );
    }
  }

  const glossaryBans = LOCALE_GLOSSARY_BANS[locale];
  if (glossaryBans) {
    for (const ban of glossaryBans) {
      if (ban.pattern.test(value)) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          field,
          `Disallowed term "${ban.term}": ${ban.reason}`,
        );
      }
    }
  }
}

export function validateLocaleMetadata(
  locale: string,
  metadata: StoreLocaleMetadata,
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const scope = 'metadata';

  const limits: ReadonlyArray<{
    field: keyof StoreLocaleMetadata;
    max: number;
  }> = [
    {field: 'title', max: STORE_LIMITS.TITLE_MAX_CHARS},
    {field: 'subtitle', max: STORE_LIMITS.SUBTITLE_MAX_CHARS},
    {field: 'short_desc', max: STORE_LIMITS.SHORT_DESC_MAX_CHARS},
    {field: 'promo_text', max: STORE_LIMITS.PROMO_TEXT_MAX_CHARS},
    {field: 'full_desc', max: STORE_LIMITS.FULL_DESC_MAX_CHARS},
    {field: 'whats_new_ios', max: STORE_LIMITS.WHATS_NEW_IOS_MAX_CHARS},
    {field: 'whats_new_play', max: STORE_LIMITS.WHATS_NEW_PLAY_MAX_CHARS},
  ];

  for (const {field, max} of limits) {
    const val = metadata[field];
    if (typeof val !== 'string' || val.trim().length === 0) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        field,
        'Field must be a non-empty string.',
      );
      continue;
    }

    const len = charLength(val);
    if (len > max) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        field,
        `Exceeds ${max}-character limit (got ${len}).`,
      );
    }

    checkTextPolicies(issues, scope, locale, field, val);
  }

  if (typeof metadata.title === 'string') {
    const hasBrand =
      locale === 'ar'
        ? metadata.title.includes('بيان')
        : metadata.title.includes('Bayaan');
    if (!hasBrand) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        'title',
        locale === 'ar'
          ? 'Arabic title must include brand name "بيان".'
          : 'Title must include brand name "Bayaan".',
      );
    }
  }

  return issues;
}

export function validateIosKeywordsEntry(
  ascLocale: string,
  entry: IosKeywordEntry,
  baseMetadata: StoreLocaleMetadata,
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const scope = 'keywords';

  const effectiveTitle = entry.titleOverride ?? baseMetadata.title;
  const effectiveSubtitle = entry.subtitleOverride ?? baseMetadata.subtitle;

  if (entry.titleOverride !== undefined) {
    const len = charLength(entry.titleOverride);
    if (len === 0 || len > STORE_LIMITS.TITLE_MAX_CHARS) {
      pushIssue(
        issues,
        'error',
        scope,
        ascLocale,
        'titleOverride',
        `titleOverride must be 1..${STORE_LIMITS.TITLE_MAX_CHARS} chars (got ${len}).`,
      );
    }
    checkTextPolicies(
      issues,
      scope,
      entry.appCode,
      `${ascLocale}.titleOverride`,
      entry.titleOverride,
    );
  }

  if (entry.subtitleOverride !== undefined) {
    const len = charLength(entry.subtitleOverride);
    if (len === 0 || len > STORE_LIMITS.SUBTITLE_MAX_CHARS) {
      pushIssue(
        issues,
        'error',
        scope,
        ascLocale,
        'subtitleOverride',
        `subtitleOverride must be 1..${STORE_LIMITS.SUBTITLE_MAX_CHARS} chars (got ${len}).`,
      );
    }
    checkTextPolicies(
      issues,
      scope,
      entry.appCode,
      `${ascLocale}.subtitleOverride`,
      entry.subtitleOverride,
    );
  }

  const rawKeywords = entry.keywords;
  if (typeof rawKeywords !== 'string' || rawKeywords.trim().length === 0) {
    pushIssue(
      issues,
      'error',
      scope,
      ascLocale,
      'keywords',
      'iOS keywords string must be non-empty.',
    );
    return issues;
  }

  const byteLen = utf8ByteLength(rawKeywords);
  if (byteLen > STORE_LIMITS.IOS_KEYWORDS_MAX_UTF8_BYTES) {
    pushIssue(
      issues,
      'error',
      scope,
      ascLocale,
      'keywords',
      `Exceeds Apple 100 UTF-8 byte ceiling (got ${byteLen} bytes).`,
    );
  }

  if (/,\s|\s,/.test(rawKeywords)) {
    pushIssue(
      issues,
      'error',
      scope,
      ascLocale,
      'keywords',
      'Spaces around commas waste UTF-8 bytes; remove all spaces next to commas.',
    );
  }

  if (/^\s|\s$/.test(rawKeywords)) {
    pushIssue(
      issues,
      'error',
      scope,
      ascLocale,
      'keywords',
      'Keywords must not have leading or trailing whitespace.',
    );
  }

  const rawTokens = rawKeywords.split(',');
  if (rawTokens.some(token => token.trim().length === 0)) {
    pushIssue(
      issues,
      'error',
      scope,
      ascLocale,
      'keywords',
      'Keywords contain an empty token (leading, trailing, or double comma).',
    );
  }

  // Check duplicates within keywords and against Title / Subtitle words
  const titleSubtitleWords = new Set(
    extractNormalizedWords(`${effectiveTitle} ${effectiveSubtitle}`),
  );
  const seenKeywordWords = new Set<string>();

  for (const token of rawTokens) {
    const words = extractNormalizedWords(token);
    for (const word of words) {
      if (seenKeywordWords.has(word)) {
        pushIssue(
          issues,
          'error',
          scope,
          ascLocale,
          'keywords',
          `Duplicate keyword word "${word}" wastes iOS keyword bytes.`,
        );
      }
      seenKeywordWords.add(word);

      if (titleSubtitleWords.has(word)) {
        pushIssue(
          issues,
          'error',
          scope,
          ascLocale,
          'keywords',
          `Keyword word "${word}" duplicates a word already indexed in title/subtitle.`,
        );
      }
    }
  }

  checkTextPolicies(
    issues,
    scope,
    entry.appCode,
    `${ascLocale}.keywords`,
    rawKeywords,
  );

  return issues;
}

export function validateLocaleScreenshots(
  locale: string,
  screenshots: StoreLocaleScreenshots,
  localeConfig: LocaleMapEntry,
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const scope = 'screenshots';
  const max = localeConfig.screenshotMaxChars;

  if (screenshots.locale !== locale) {
    pushIssue(
      issues,
      'error',
      scope,
      locale,
      'locale',
      `screenshots.json locale "${screenshots.locale}" does not match folder "${locale}".`,
    );
  }

  const fg = screenshots.featureGraphic;
  if (!fg) {
    pushIssue(
      issues,
      'error',
      scope,
      locale,
      'featureGraphic',
      'Missing featureGraphic object.',
    );
  } else {
    const fgFields: ReadonlyArray<{
      name: 'badge' | 'headline' | 'subheadline';
      limit: number;
    }> = [
      {name: 'badge', limit: max.badge},
      {name: 'headline', limit: max.headline},
      {name: 'subheadline', limit: max.subheadline},
    ];
    for (const {name, limit} of fgFields) {
      const value = fg[name];
      if (typeof value !== 'string' || value.trim().length === 0) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          `featureGraphic.${name}`,
          'Must be a non-empty string.',
        );
        continue;
      }
      const len = charLength(value);
      if (len > limit) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          `featureGraphic.${name}`,
          `Exceeds ${limit}-char cap for ${localeConfig.script} (got ${len}).`,
        );
      }
      checkTextPolicies(issues, scope, locale, `featureGraphic.${name}`, value);
    }
  }

  if (!Array.isArray(screenshots.slides)) {
    pushIssue(
      issues,
      'error',
      scope,
      locale,
      'slides',
      'slides must be an array.',
    );
    return issues;
  }

  if (screenshots.slides.length !== STORE_LIMITS.EXPECTED_SLIDE_COUNT) {
    pushIssue(
      issues,
      'error',
      scope,
      locale,
      'slides',
      `Expected exactly ${STORE_LIMITS.EXPECTED_SLIDE_COUNT} slides (got ${screenshots.slides.length}).`,
    );
  }

  const seenIds = new Set<string>();
  screenshots.slides.forEach((slide, index) => {
    const prefix = `slides[${index}]`;
    if (!slide.id || seenIds.has(slide.id)) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        `${prefix}.id`,
        `Slide id "${slide.id}" is missing or duplicated.`,
      );
    }
    seenIds.add(slide.id);

    const slideChecks: ReadonlyArray<{
      field: 'badge' | 'headline' | 'subheadline';
      limit: number;
    }> = [
      {field: 'badge', limit: max.badge},
      {field: 'headline', limit: max.headline},
      {field: 'subheadline', limit: max.subheadline},
    ];
    for (const {field, limit} of slideChecks) {
      const val = slide[field];
      if (typeof val !== 'string' || val.trim().length === 0) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          `${prefix}.${field}`,
          'Must be a non-empty string.',
        );
        continue;
      }
      const len = charLength(val);
      if (len > limit) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          `${prefix}.${field}`,
          `Exceeds ${limit}-char cap for ${localeConfig.script} (got ${len}: "${val}").`,
        );
      }
      checkTextPolicies(issues, scope, locale, `${prefix}.${field}`, val);
    }

    if (slide.mockup) {
      for (const field of ['title', 'subtitle', 'highlight', 'meta'] as const) {
        const val = slide.mockup[field];
        if (typeof val !== 'string' || val.trim().length === 0) {
          pushIssue(
            issues,
            'error',
            scope,
            locale,
            `${prefix}.mockup.${field}`,
            'Mockup field must be a non-empty string.',
          );
        } else {
          checkTextPolicies(
            issues,
            scope,
            locale,
            `${prefix}.mockup.${field}`,
            val,
          );
        }
      }
    } else {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        `${prefix}.mockup`,
        'Missing mockup preview metadata.',
      );
    }
  });

  // French ASO differentiator guard: Slide #2 must highlight Warsh / Rewayat
  if (locale === 'fr' && screenshots.slides.length >= 2) {
    const slide2 = screenshots.slides[1];
    if (
      slide2.mockup?.screen !== 'rewayat' ||
      !/warsh/i.test(`${slide2.headline} ${slide2.badge}`)
    ) {
      pushIssue(
        issues,
        'error',
        scope,
        locale,
        'slides[1]',
        'French Slide #2 must showcase Digital Khatt Warsh & Rewayat.',
      );
    }
  }

  return issues;
}

export function validateLocaleNativePlist(
  locale: string,
  plist: StoreLocaleNativePlist,
): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const scope = 'native-plist';

  if (!plist.ios || typeof plist.ios !== 'object') {
    pushIssue(issues, 'error', scope, locale, 'ios', 'Missing ios section.');
  } else {
    for (const key of REQUIRED_IOS_PLIST_KEYS) {
      const value = plist.ios[key];
      if (typeof value !== 'string' || value.trim().length === 0) {
        pushIssue(
          issues,
          'error',
          scope,
          locale,
          `ios.${key}`,
          `Required InfoPlist key "${key}" must be a non-empty string.`,
        );
      } else {
        // Allow "Apple Music" in NSAppleMusicUsageDescription, still check glossary & placeholders
        checkTextPolicies(issues, scope, locale, `ios.${key}`, value, {
          checkBannedStoreTerms: key !== 'NSAppleMusicUsageDescription',
        });
      }
    }
  }

  if (
    !plist.android ||
    typeof plist.android.app_name !== 'string' ||
    plist.android.app_name.trim().length === 0
  ) {
    pushIssue(
      issues,
      'error',
      scope,
      locale,
      'android.app_name',
      'Required Android app_name must be a non-empty string.',
    );
  } else {
    checkTextPolicies(
      issues,
      scope,
      locale,
      'android.app_name',
      plist.android.app_name,
    );
  }

  return issues;
}

export function validateLocalesMap(map: LocalesMapFile): ValidationIssue[] {
  const issues: ValidationIssue[] = [];
  const scope = 'locales.map';

  if (!map.app?.iosAppId || !map.app?.androidPackage) {
    pushIssue(
      issues,
      'error',
      scope,
      'global',
      'app',
      'locales.map.json must declare app.iosAppId and app.androidPackage.',
    );
  }

  const seenAppCodes = new Set<string>();
  const byAppCode = new Map<string, LocaleMapEntry>();

  for (const entry of map.locales) {
    if (seenAppCodes.has(entry.appCode)) {
      pushIssue(
        issues,
        'error',
        scope,
        entry.appCode,
        'appCode',
        `Duplicate appCode "${entry.appCode}".`,
      );
    }
    seenAppCodes.add(entry.appCode);
    byAppCode.set(entry.appCode, entry);

    if (entry.dir !== 'ltr' && entry.dir !== 'rtl') {
      pushIssue(
        issues,
        'error',
        scope,
        entry.appCode,
        'dir',
        `Invalid direction "${String(entry.dir)}".`,
      );
    }

    if (!entry.crowdin || !entry.iosBundle || !entry.androidRes) {
      pushIssue(
        issues,
        'error',
        scope,
        entry.appCode,
        'mapping',
        'crowdin, iosBundle, and androidRes must all be non-empty.',
      );
    }
  }

  for (const [appCode, expected] of Object.entries(
    REQUIRED_PLATFORM_MAPPINGS,
  )) {
    const entry = byAppCode.get(appCode);
    if (!entry) {
      pushIssue(
        issues,
        'error',
        scope,
        appCode,
        'locale',
        `Missing required Wave 0/1 locale "${appCode}" in locales.map.json.`,
      );
      continue;
    }
    if (entry.asc !== expected.asc) {
      pushIssue(
        issues,
        'error',
        scope,
        appCode,
        'asc',
        `Expected ASC code "${expected.asc}" for "${appCode}" (got "${String(entry.asc)}").`,
      );
    }
    if (entry.play !== expected.play) {
      pushIssue(
        issues,
        'error',
        scope,
        appCode,
        'play',
        `Expected Play code "${expected.play}" for "${appCode}" (got "${String(entry.play)}").`,
      );
    }
  }

  return issues;
}

export function validateAppStoreDirectory(
  appStoreDir = getAppStoreDir(),
): ValidationReport {
  const issues: ValidationIssue[] = [];
  const checkedLocales: string[] = [];
  const checkedIosKeywordLocales: string[] = [];

  const localesMap = loadLocalesMap(appStoreDir);
  issues.push(...validateLocalesMap(localesMap));

  const localeMapByCode = new Map(
    localesMap.locales.map(entry => [entry.appCode, entry]),
  );

  const stringLocales = listStringLocales(appStoreDir);
  const metadataByLocale = new Map<string, StoreLocaleMetadata>();

  // Ensure every Wave 0 & Wave 1 locale has string files
  for (const entry of localesMap.locales.filter(l => l.wave <= 1)) {
    if (!stringLocales.includes(entry.appCode)) {
      pushIssue(
        issues,
        'error',
        'strings',
        entry.appCode,
        'directory',
        `Missing app-store/strings/${entry.appCode}/ directory for Wave ${entry.wave} locale.`,
      );
    }
  }

  for (const locale of stringLocales) {
    checkedLocales.push(locale);
    const config = localeMapByCode.get(locale);
    if (!config) {
      pushIssue(
        issues,
        'error',
        'strings',
        locale,
        'locales.map',
        `Locale "${locale}" exists in app-store/strings/ but is missing from locales.map.json.`,
      );
      continue;
    }

    const localeDir = path.join(appStoreDir, 'strings', locale);
    const metaPath = path.join(localeDir, 'metadata.json');
    const screensPath = path.join(localeDir, 'screenshots.json');
    const plistPath = path.join(localeDir, 'native-plist.json');
    // Wave 2 locales may ship native-plist.json (OS permissions + app name)
    // ahead of full App Store / Play listings and screenshots.
    const isNativePlistOnlyWave2 =
      config.wave > 1 &&
      !fs.existsSync(metaPath) &&
      !fs.existsSync(screensPath) &&
      fs.existsSync(plistPath);

    // 1. metadata.json
    if (!fs.existsSync(metaPath)) {
      if (!isNativePlistOnlyWave2) {
        pushIssue(
          issues,
          'error',
          'metadata',
          locale,
          'file',
          'Missing metadata.json.',
        );
      }
    } else {
      const metadata = loadLocaleMetadata(locale, appStoreDir);
      metadataByLocale.set(locale, metadata);
      issues.push(...validateLocaleMetadata(locale, metadata));
    }

    // 2. screenshots.json
    if (!fs.existsSync(screensPath)) {
      if (!isNativePlistOnlyWave2) {
        pushIssue(
          issues,
          'error',
          'screenshots',
          locale,
          'file',
          'Missing screenshots.json.',
        );
      }
    } else {
      const screenshots = loadLocaleScreenshots(locale, appStoreDir);
      issues.push(...validateLocaleScreenshots(locale, screenshots, config));
    }

    // 3. native-plist.json
    if (!fs.existsSync(plistPath)) {
      pushIssue(
        issues,
        'error',
        'native-plist',
        locale,
        'file',
        'Missing native-plist.json.',
      );
    } else {
      const plist = loadLocaleNativePlist(locale, appStoreDir);
      issues.push(...validateLocaleNativePlist(locale, plist));
    }
  }

  // Ensure ms is genuinely localized and not copied from id
  const idMeta = metadataByLocale.get('id');
  const msMeta = metadataByLocale.get('ms');
  if (idMeta && msMeta) {
    if (
      msMeta.short_desc === idMeta.short_desc ||
      msMeta.full_desc === idMeta.full_desc ||
      msMeta.promo_text === idMeta.promo_text
    ) {
      pushIssue(
        issues,
        'error',
        'metadata',
        'ms',
        'divergence',
        'Malay (ms) store copy must be authentically localized and never copied from Indonesian (id).',
      );
    }
  }

  // 4. aso/keywords.json
  let keywordsFile: StoreKeywordsFile | undefined;
  const keywordsPath = path.join(appStoreDir, 'aso', 'keywords.json');
  if (!fs.existsSync(keywordsPath)) {
    pushIssue(
      issues,
      'error',
      'keywords',
      'global',
      'file',
      'Missing app-store/aso/keywords.json.',
    );
  } else {
    keywordsFile = loadKeywordsFile(appStoreDir);

    // Every Wave 0/1 ASC locale (primary + extra) must exist in keywords.json.ios
    for (const entry of localesMap.locales.filter(l => l.wave <= 1)) {
      const ascLocales = [
        ...(entry.asc ? [entry.asc] : []),
        ...entry.ascExtraLocales,
      ];
      for (const ascLocale of ascLocales) {
        if (!keywordsFile.ios[ascLocale]) {
          pushIssue(
            issues,
            'error',
            'keywords',
            ascLocale,
            'ios',
            `Missing iOS keywords entry for ASC locale "${ascLocale}" (appCode "${entry.appCode}").`,
          );
        }
      }

      const playLocales = [
        ...(entry.play ? [entry.play] : []),
        ...entry.playExtraLocales,
      ];
      for (const playLocale of playLocales) {
        const playEntry = keywordsFile.play[playLocale];
        if (
          !playEntry ||
          !Array.isArray(playEntry.clusters) ||
          playEntry.clusters.length === 0
        ) {
          pushIssue(
            issues,
            'error',
            'keywords',
            playLocale,
            'play',
            `Missing Play target keyword clusters for "${playLocale}".`,
          );
        }
      }
    }

    // Validate every iOS keyword entry
    for (const [ascLocale, kwEntry] of Object.entries(keywordsFile.ios)) {
      checkedIosKeywordLocales.push(ascLocale);
      const baseMeta = metadataByLocale.get(kwEntry.appCode);
      if (!baseMeta) {
        pushIssue(
          issues,
          'error',
          'keywords',
          ascLocale,
          'appCode',
          `References unknown or missing strings locale "${kwEntry.appCode}".`,
        );
        continue;
      }
      issues.push(...validateIosKeywordsEntry(ascLocale, kwEntry, baseMeta));
    }
  }

  const errors = issues.filter(i => i.severity === 'error');
  const warnings = issues.filter(i => i.severity === 'warning');

  return {
    issues,
    errors,
    warnings,
    checkedLocales,
    checkedIosKeywordLocales,
    ok: errors.length === 0,
  };
}

function formatReport(report: ValidationReport, appStoreDir: string): string {
  const lines: string[] = [];
  lines.push(`Store Metadata Validation (${appStoreDir})`);
  lines.push(
    `  Locales checked: ${report.checkedLocales.join(', ')} (${report.checkedLocales.length})`,
  );
  lines.push(
    `  iOS keyword slots checked: ${report.checkedIosKeywordLocales.join(', ')} (${report.checkedIosKeywordLocales.length})`,
  );
  lines.push(
    `  Errors: ${report.errors.length} | Warnings: ${report.warnings.length}`,
  );

  if (report.issues.length > 0) {
    lines.push('');
    for (const issue of report.issues) {
      const tag = issue.severity === 'error' ? 'ERROR' : 'WARN ';
      lines.push(
        `  [${tag}] [${issue.scope}] (${issue.locale}) ${issue.field}: ${issue.message}`,
      );
    }
  }

  return lines.join('\n');
}

if (require.main === module) {
  const customDir = getArgValue(process.argv.slice(2), '--dir');
  const targetDir = customDir ? path.resolve(customDir) : getAppStoreDir();
  const report = validateAppStoreDirectory(targetDir);
  console.log(formatReport(report, targetDir));

  if (report.ok) {
    const keywords = loadKeywordsFile(targetDir);
    console.log('\niOS Keyword UTF-8 Byte Budget:');
    for (const [ascLocale, entry] of Object.entries(keywords.ios)) {
      const bytes = utf8ByteLength(entry.keywords);
      console.log(
        `  ${ascLocale.padEnd(6)} ${String(bytes).padStart(3)}/${STORE_LIMITS.IOS_KEYWORDS_MAX_UTF8_BYTES} bytes  (${charLength(entry.keywords)} chars)`,
      );
    }
    process.exit(0);
  } else {
    process.exit(1);
  }
}
