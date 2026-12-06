import * as fs from 'fs';
import * as path from 'path';

export type TextDirection = 'ltr' | 'rtl';

export type ScriptCode =
  | 'Latn'
  | 'Arab'
  | 'Beng'
  | 'Cyrl'
  | 'Mlym'
  | 'Taml'
  | 'Deva';

export interface ScreenshotMaxChars {
  headline: number;
  subheadline: number;
  badge: number;
}

export interface LocaleMapEntry {
  appCode: string;
  englishName: string;
  endonym: string;
  wave: 0 | 1 | 2;
  crowdin: string;
  iosBundle: string;
  asc: string | null;
  ascExtraLocales: string[];
  play: string | null;
  playExtraLocales: string[];
  androidRes: string;
  dir: TextDirection;
  script: ScriptCode;
  ascRequiresMar2026Expansion?: boolean;
  screenshotMaxChars: ScreenshotMaxChars;
  notes?: string;
}

export interface StoreAppInfo {
  name: string;
  iosAppId: string;
  bundleId: string;
  androidPackage: string;
  defaultLocale: string;
  privacyPolicyUrl: string;
  supportUrl: string;
  marketingUrl: string;
}

export interface LocalesMapFile {
  schemaVersion: number;
  app: StoreAppInfo;
  locales: LocaleMapEntry[];
}

export interface StoreLocaleMetadata {
  title: string;
  subtitle: string;
  short_desc: string;
  promo_text: string;
  full_desc: string;
  whats_new_ios: string;
  whats_new_play: string;
  support_url?: string;
  marketing_url?: string;
  privacy_policy_url?: string;
}

export type SlideTheme =
  | 'emerald'
  | 'sapphire'
  | 'gold'
  | 'violet'
  | 'teal'
  | 'slate';

export type MockupScreenType =
  | 'mushaf'
  | 'reciters'
  | 'rewayat'
  | 'translation'
  | 'adhkar'
  | 'recitation';

export interface ScreenshotMockup {
  screen: MockupScreenType;
  title: string;
  subtitle: string;
  highlight: string;
  meta: string;
  reciterImage?: string;
}

export interface ScreenshotSlide {
  id: string;
  rawName: string;
  theme: SlideTheme;
  badge: string;
  headline: string;
  subheadline: string;
  mockup: ScreenshotMockup;
}

export interface FeatureGraphicCopy {
  badge: string;
  headline: string;
  subheadline: string;
}

export interface StoreLocaleScreenshots {
  locale: string;
  featureGraphic: FeatureGraphicCopy;
  slides: ScreenshotSlide[];
}

export interface StoreLocaleNativePlist {
  ios: {
    CFBundleDisplayName: string;
    NSMicrophoneUsageDescription: string;
    NSAppleMusicUsageDescription: string;
    NSCameraUsageDescription: string;
    [key: string]: string;
  };
  android: {
    app_name: string;
    [key: string]: string;
  };
}

export interface IosKeywordEntry {
  appCode: string;
  titleOverride?: string;
  subtitleOverride?: string;
  keywords: string;
  notes?: string;
}

export interface PlayKeywordEntry {
  appCode: string;
  clusters: string[];
  romanizedClusters?: string[];
}

export interface StoreKeywordsFile {
  schemaVersion: number;
  ios: Record<string, IosKeywordEntry>;
  play: Record<string, PlayKeywordEntry>;
}

export const STORE_LIMITS = {
  TITLE_MAX_CHARS: 30,
  SUBTITLE_MAX_CHARS: 30,
  SHORT_DESC_MAX_CHARS: 80,
  PROMO_TEXT_MAX_CHARS: 170,
  FULL_DESC_MAX_CHARS: 4000,
  WHATS_NEW_IOS_MAX_CHARS: 4000,
  WHATS_NEW_PLAY_MAX_CHARS: 500,
  IOS_KEYWORDS_MAX_UTF8_BYTES: 100,
  EXPECTED_SLIDE_COUNT: 6,
} as const;

export const REQUIRED_IOS_PLIST_KEYS = [
  'CFBundleDisplayName',
  'NSMicrophoneUsageDescription',
  'NSAppleMusicUsageDescription',
  'NSCameraUsageDescription',
] as const;

export function getRepoRoot(): string {
  return path.resolve(__dirname, '../..');
}

export function getAppStoreDir(repoRoot = getRepoRoot()): string {
  return path.join(repoRoot, 'app-store');
}

export function readJsonFile<T>(filePath: string): T {
  const raw = fs.readFileSync(filePath, 'utf8');
  return JSON.parse(raw) as T;
}

export function loadLocalesMap(appStoreDir = getAppStoreDir()): LocalesMapFile {
  return readJsonFile<LocalesMapFile>(
    path.join(appStoreDir, 'locales.map.json'),
  );
}

export function loadKeywordsFile(
  appStoreDir = getAppStoreDir(),
): StoreKeywordsFile {
  return readJsonFile<StoreKeywordsFile>(
    path.join(appStoreDir, 'aso', 'keywords.json'),
  );
}

export function listStringLocales(appStoreDir = getAppStoreDir()): string[] {
  const stringsDir = path.join(appStoreDir, 'strings');
  if (!fs.existsSync(stringsDir)) {
    return [];
  }
  return fs
    .readdirSync(stringsDir, {withFileTypes: true})
    .filter(entry => entry.isDirectory())
    .map(entry => entry.name)
    .sort();
}

export function loadLocaleMetadata(
  locale: string,
  appStoreDir = getAppStoreDir(),
): StoreLocaleMetadata {
  return readJsonFile<StoreLocaleMetadata>(
    path.join(appStoreDir, 'strings', locale, 'metadata.json'),
  );
}

export function loadLocaleScreenshots(
  locale: string,
  appStoreDir = getAppStoreDir(),
): StoreLocaleScreenshots {
  return readJsonFile<StoreLocaleScreenshots>(
    path.join(appStoreDir, 'strings', locale, 'screenshots.json'),
  );
}

export function loadLocaleNativePlist(
  locale: string,
  appStoreDir = getAppStoreDir(),
): StoreLocaleNativePlist {
  return readJsonFile<StoreLocaleNativePlist>(
    path.join(appStoreDir, 'strings', locale, 'native-plist.json'),
  );
}

export function utf8ByteLength(value: string): number {
  return Buffer.byteLength(value, 'utf8');
}

/**
 * Unicode-aware character length (code points / grapheme-safe basic count).
 * App Store Connect and Google Play count UTF-16 code units / characters for
 * title/subtitle/description limits, while ASC keywords strictly count UTF-8 bytes.
 */
export function charLength(value: string): number {
  return [...value].length;
}

/**
 * Extract normalized Unicode word tokens for overlap checks (Latin, Arabic,
 * Urdu, Bengali, Turkish, French, etc.).
 */
export function extractNormalizedWords(text: string): string[] {
  const matches = text.normalize('NFC').match(/[\p{L}\p{M}\p{N}]+/gu);
  if (!matches) {
    return [];
  }
  return matches.map(token => token.toLocaleLowerCase('en-US'));
}

export function parseCsvArg(
  argv: string[],
  flag: string,
): string[] | undefined {
  const value = getArgValue(argv, flag);
  if (!value) {
    return undefined;
  }
  return value
    .split(',')
    .map(part => part.trim())
    .filter(Boolean);
}

export function getArgValue(argv: string[], flag: string): string | undefined {
  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (arg === flag && i + 1 < argv.length) {
      return argv[i + 1];
    }
    if (arg.startsWith(`${flag}=`)) {
      return arg.slice(flag.length + 1);
    }
  }
  return undefined;
}
