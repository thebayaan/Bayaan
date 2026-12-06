// @ai-generated
// Checks the language registry against CLDR (Node's full ICU data) and keeps
// every other list of languages in step with it.
import {readFileSync} from 'fs';
import {join} from 'path';
import {
  DIGIT_ZERO,
  LANGUAGES,
  NO_LETTER_SPACING_SCRIPTS,
  SHIPPED_LANGUAGES,
  SOURCE_LANGUAGE,
  SUPPORTED_LANGUAGES,
  type Script,
  type UiFont,
} from '../languages';
import {BUNDLED_LOCALE_LANGUAGES, hasBundledLocale} from '../resources';

const ALL_SCRIPTS: Script[] = [
  'Latn',
  'Arab',
  'Beng',
  'Deva',
  'Taml',
  'Mlym',
  'Cyrl',
  'Ethi',
  'Hans',
  'Thai',
  'Thaa',
];

/** Scripts each UI font strategy covers. */
const FONT_SCRIPTS: Record<UiFont, Script[]> = {
  manrope: ['Latn', 'Cyrl'],
  plexSansArabic: ['Arab', 'Latn'],
  // System font fallback delegates to OS fonts covering the device script + Latin.
  system: ALL_SCRIPTS,
};

function cldrDirection(code: string): string | undefined {
  const locale: unknown = new Intl.Locale(code);
  if (
    typeof locale === 'object' &&
    locale !== null &&
    'getTextInfo' in locale &&
    typeof locale.getTextInfo === 'function'
  ) {
    const info: unknown = locale.getTextInfo();
    if (typeof info === 'object' && info !== null && 'direction' in info) {
      return String(info.direction);
    }
  }
  // Node < 22 exposes the older `textInfo` getter instead.
  if (
    typeof locale === 'object' &&
    locale !== null &&
    'textInfo' in locale &&
    typeof locale.textInfo === 'object' &&
    locale.textInfo !== null &&
    'direction' in locale.textInfo
  ) {
    return String(locale.textInfo.direction);
  }
  return undefined;
}

describe.each(SUPPORTED_LANGUAGES)('language "%s"', code => {
  const config = LANGUAGES[code];

  it('is keyed by its own code', () => {
    expect(config.code).toBe(code);
  });

  it('has the CLDR text direction', () => {
    expect(config.direction).toBe(cldrDirection(code));
  });

  it('has the CLDR script', () => {
    expect(config.script).toBe(new Intl.Locale(code).maximize().script);
  });

  it('is named in its own language and script', () => {
    // CLDR gives mid-sentence forms ("français") and omits "Bahasa" for
    // Indonesian/Malay ("Indonesia", "Melayu"); pickers show capitalized /
    // idiomatic forms ("Français", "Bahasa Indonesia", "Bahasa Melayu").
    const displayNames = new Intl.DisplayNames([code], {type: 'language'});
    const cldrName = displayNames.of(code)?.toLocaleLowerCase(code);
    const normalizedEndonym = config.endonym
      .toLocaleLowerCase(code)
      .replace(/^bahasa\s+/, '');
    expect(normalizedEndonym).toBe(cldrName);
  });

  it('has the CLDR separators for its digits', () => {
    const parts = new Intl.NumberFormat(
      `${code}-u-nu-${config.digits}`,
    ).formatToParts(12345.6);
    const part = (type: string) => parts.find(p => p.type === type)?.value;
    expect(config.groupSeparator).toBe(part('group'));
    expect(config.decimalSeparator).toBe(part('decimal'));
  });

  it('has the CLDR secondary grouping size', () => {
    const grouped = new Intl.NumberFormat(`${code}-u-nu-latn`, {
      useGrouping: true,
    }).format(12345678);
    const groups = grouped.split(/[^0-9]/).filter(Boolean);
    expect(config.secondaryGroupSize).toBe(groups[1]?.length ?? 3);
  });

  it('uses a UI font that covers its script', () => {
    expect(FONT_SCRIPTS[config.uiFont]).toContain(config.script);
  });

  it('matches fontStrategy to uiFont', () => {
    expect(config.fontStrategy).toBe(
      config.uiFont === 'system' ? 'systemFallback' : 'bundled',
    );
  });

  it('covers Latin too when it shows English content or Latin names', () => {
    if (config.bilingualContent === 'en' || config.scriptNameContent === 'en') {
      expect(FONT_SCRIPTS[config.uiFont]).toContain('Latn');
    }
  });

  it('turns letter spacing off for cursive and Indic scripts', () => {
    expect(config.allowsLetterSpacing).toBe(
      !NO_LETTER_SPACING_SCRIPTS.includes(config.script),
    );
  });

  if (config.status === 'shipped') {
    it('has bundled locale files (shipped languages must be bundled)', () => {
      expect(hasBundledLocale(code)).toBe(true);
    });
  }
});

it.each(Object.entries(DIGIT_ZERO))(
  'has the right zero for %s digits',
  (digits, zero) => {
    expect(String.fromCodePoint(zero)).toBe(
      new Intl.NumberFormat(`en-u-nu-${digits}`).format(0),
    );
  },
);

it('ships the source language', () => {
  expect(SHIPPED_LANGUAGES).toContain(SOURCE_LANGUAGE);
});

it('only bundles locale loaders for registered languages', () => {
  for (const lang of BUNDLED_LOCALE_LANGUAGES) {
    expect(SUPPORTED_LANGUAGES).toContain(lang);
  }
  for (const lang of SHIPPED_LANGUAGES) {
    expect(BUNDLED_LOCALE_LANGUAGES).toContain(lang);
  }
});

it.each(['ios', 'android'])(
  'declares every shipped language to %s in app.config.js',
  platform => {
    // Read as text: evaluating app.config.js runs the version script.
    const appConfig = readFileSync(
      join(__dirname, '../../app.config.js'),
      'utf8',
    );
    const match = new RegExp(
      `supportedLocales:\\s*{[^}]*\\b${platform}:\\s*\\[([^\\]]*)\\]`,
    ).exec(appConfig);
    expect(match).not.toBeNull();
    const declared = (match?.[1] ?? '')
      .split(',')
      .map(entry => entry.trim().replace(/^['"]|['"]$/g, ''))
      .filter(Boolean);
    expect([...declared].sort()).toEqual([...SHIPPED_LANGUAGES].sort());
  },
);

it('wires every shipped language native-plist.json in app.config.js locales', () => {
  const appConfig = readFileSync(
    join(__dirname, '../../app.config.js'),
    'utf8',
  );
  const match = /\blocales:\s*\{([^}]*)\}/.exec(appConfig);
  expect(match).not.toBeNull();
  const entries = Array.from(
    (match?.[1] ?? '').matchAll(/(\w+):\s*['"]([^'"]+)['"]/g),
    m => [m[1], m[2]] as const,
  );
  const declared = entries.map(([lang]) => lang);
  expect([...declared].sort()).toEqual([...SHIPPED_LANGUAGES].sort());
  for (const [lang, relPath] of entries) {
    expect(relPath).toBe(`./app-store/strings/${lang}/native-plist.json`);
    const parsed = JSON.parse(
      readFileSync(join(__dirname, '../..', relPath), 'utf8'),
    ) as {ios?: Record<string, string>; android?: Record<string, string>};
    expect(parsed.ios?.CFBundleDisplayName?.trim().length).toBeGreaterThan(0);
    expect(
      parsed.ios?.NSMicrophoneUsageDescription?.trim().length,
    ).toBeGreaterThan(0);
    expect(
      parsed.ios?.NSAppleMusicUsageDescription?.trim().length,
    ).toBeGreaterThan(0);
    expect(parsed.ios?.NSCameraUsageDescription?.trim().length).toBeGreaterThan(
      0,
    );
    expect(parsed.android?.app_name?.trim().length).toBeGreaterThan(0);
  }
});

it('restricts Android resourceConfigurations in build.gradle to shipped locales', () => {
  const buildGradle = readFileSync(
    join(__dirname, '../../android/app/build.gradle'),
    'utf8',
  );
  const match = /resourceConfigurations\s*\+=\s*\[([^\]]*)\]/.exec(buildGradle);
  expect(match).not.toBeNull();
  const rawEntries = (match?.[1] ?? '')
    .split(',')
    .map(entry => entry.trim().replace(/^['"]|['"]$/g, ''))
    .filter(Boolean);
  // Normalize BCP-47 qualifiers (`b+en` -> `en`, `b+in` -> `in`) so both
  // manual entries and `expo prebuild` output are accepted.
  const normalized = rawEntries.map(entry => entry.replace(/^b\+/, ''));

  const expected = new Set<string>(SHIPPED_LANGUAGES);
  if (SHIPPED_LANGUAGES.includes('id')) {
    // Android legacy Locale compatibility requires `in` alongside `id`.
    expected.add('in');
  }
  expect([...new Set(normalized)].sort()).toEqual([...expected].sort());
});

it('declares every shipped language in ios/Bayaan/Info.plist CFBundleLocalizations', () => {
  const infoPlist = readFileSync(
    join(__dirname, '../../ios/Bayaan/Info.plist'),
    'utf8',
  );
  const match =
    /<key>CFBundleLocalizations<\/key>\s*<array>([\s\S]*?)<\/array>/.exec(
      infoPlist,
    );
  expect(match).not.toBeNull();
  const declared = Array.from(
    (match?.[1] ?? '').matchAll(/<string>([^<]+)<\/string>/g),
    m => m[1].trim(),
  ).filter(Boolean);
  expect([...declared].sort()).toEqual([...SHIPPED_LANGUAGES].sort());
});
