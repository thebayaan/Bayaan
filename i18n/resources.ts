// @ai-generated
// Lazy locale resource loader.
//
// Metro bundles static `require()` calls, while Hermes only executes and parses
// a JSON module when its loader function runs. `i18n/index.ts` calls
// `loadInitialResources(currentLanguage)` so only `currentLanguage` and `'en'`
// (source fallback) ever occupy Hermes heap — even once 40+ locales are
// bundled. An extensible async loader hook is exposed so a future onboarding
// download-on-demand cache can supply non-bundled locales cleanly.
import type enCommon from './locales/en/common.json';
import type enHome from './locales/en/home.json';
import type enCollection from './locales/en/collection.json';
import type enSettings from './locales/en/settings.json';
import type enSheets from './locales/en/sheets.json';
import type enPlayer from './locales/en/player.json';
import type enContent from './locales/en/content.json';
import type enReader from './locales/en/reader.json';
import {SOURCE_LANGUAGE, type AppLanguage} from './languages';

export const defaultNS = 'common' as const;

export const namespaces = [
  'common',
  'home',
  'collection',
  'settings',
  'sheets',
  'player',
  'content',
  'reader',
] as const;

export type Namespace = (typeof namespaces)[number];

export type SourceResources = {
  common: typeof enCommon;
  home: typeof enHome;
  collection: typeof enCollection;
  settings: typeof enSettings;
  sheets: typeof enSheets;
  player: typeof enPlayer;
  content: typeof enContent;
  reader: typeof enReader;
};

export type NamespaceResources = Record<Namespace, Record<string, unknown>>;

/** Synchronous loader returning all 8 namespaces for a single language. */
export type LocaleLoader = () => NamespaceResources;

/**
 * Optional async loader hook for future download-on-demand locale packs
 * (e.g. onboarding cache stored on disk or fetched from CDN).
 */
export type RemoteLocaleLoader = (
  language: AppLanguage,
) => Promise<Partial<NamespaceResources> | null>;

function createEmptyNamespaces(): NamespaceResources {
  return {
    common: {},
    home: {},
    collection: {},
    settings: {},
    sheets: {},
    player: {},
    content: {},
    reader: {},
  };
}

/**
 * Bundled static-require loaders. Add each newly merged locale here (static
 * string literals required by Metro's bundler) so it loads lazily on demand.
 */
const BUNDLED_LOCALE_LOADERS: Partial<Record<AppLanguage, LocaleLoader>> = {
  en: () => ({
    common: require('./locales/en/common.json'),
    home: require('./locales/en/home.json'),
    collection: require('./locales/en/collection.json'),
    settings: require('./locales/en/settings.json'),
    sheets: require('./locales/en/sheets.json'),
    player: require('./locales/en/player.json'),
    content: require('./locales/en/content.json'),
    reader: require('./locales/en/reader.json'),
  }),
  ar: () => ({
    common: require('./locales/ar/common.json'),
    home: require('./locales/ar/home.json'),
    collection: require('./locales/ar/collection.json'),
    settings: require('./locales/ar/settings.json'),
    sheets: require('./locales/ar/sheets.json'),
    player: require('./locales/ar/player.json'),
    content: require('./locales/ar/content.json'),
    reader: require('./locales/ar/reader.json'),
  }),
  id: () => ({
    common: require('./locales/id/common.json'),
    home: require('./locales/id/home.json'),
    collection: require('./locales/id/collection.json'),
    settings: require('./locales/id/settings.json'),
    sheets: require('./locales/id/sheets.json'),
    player: require('./locales/id/player.json'),
    content: require('./locales/id/content.json'),
    reader: require('./locales/id/reader.json'),
  }),
  ur: () => ({
    common: require('./locales/ur/common.json'),
    home: require('./locales/ur/home.json'),
    collection: require('./locales/ur/collection.json'),
    settings: require('./locales/ur/settings.json'),
    sheets: require('./locales/ur/sheets.json'),
    player: require('./locales/ur/player.json'),
    content: require('./locales/ur/content.json'),
    reader: require('./locales/ur/reader.json'),
  }),
  tr: () => ({
    common: require('./locales/tr/common.json'),
    home: require('./locales/tr/home.json'),
    collection: require('./locales/tr/collection.json'),
    settings: require('./locales/tr/settings.json'),
    sheets: require('./locales/tr/sheets.json'),
    player: require('./locales/tr/player.json'),
    content: require('./locales/tr/content.json'),
    reader: require('./locales/tr/reader.json'),
  }),
  fr: () => ({
    common: require('./locales/fr/common.json'),
    home: require('./locales/fr/home.json'),
    collection: require('./locales/fr/collection.json'),
    settings: require('./locales/fr/settings.json'),
    sheets: require('./locales/fr/sheets.json'),
    player: require('./locales/fr/player.json'),
    content: require('./locales/fr/content.json'),
    reader: require('./locales/fr/reader.json'),
  }),
  bn: () => ({
    common: require('./locales/bn/common.json'),
    home: require('./locales/bn/home.json'),
    collection: require('./locales/bn/collection.json'),
    settings: require('./locales/bn/settings.json'),
    sheets: require('./locales/bn/sheets.json'),
    player: require('./locales/bn/player.json'),
    content: require('./locales/bn/content.json'),
    reader: require('./locales/bn/reader.json'),
  }),
  ms: () => ({
    common: require('./locales/ms/common.json'),
    home: require('./locales/ms/home.json'),
    collection: require('./locales/ms/collection.json'),
    settings: require('./locales/ms/settings.json'),
    sheets: require('./locales/ms/sheets.json'),
    player: require('./locales/ms/player.json'),
    content: require('./locales/ms/content.json'),
    reader: require('./locales/ms/reader.json'),
  }),
  fa: () => ({
    common: require('./locales/fa/common.json'),
    home: require('./locales/fa/home.json'),
    collection: require('./locales/fa/collection.json'),
    settings: require('./locales/fa/settings.json'),
    sheets: require('./locales/fa/sheets.json'),
    player: require('./locales/fa/player.json'),
    content: require('./locales/fa/content.json'),
    reader: require('./locales/fa/reader.json'),
  }),
  es: () => ({
    common: require('./locales/es/common.json'),
    home: require('./locales/es/home.json'),
    collection: require('./locales/es/collection.json'),
    settings: require('./locales/es/settings.json'),
    sheets: require('./locales/es/sheets.json'),
    player: require('./locales/es/player.json'),
    content: require('./locales/es/content.json'),
    reader: require('./locales/es/reader.json'),
  }),
  de: () => ({
    common: require('./locales/de/common.json'),
    home: require('./locales/de/home.json'),
    collection: require('./locales/de/collection.json'),
    settings: require('./locales/de/settings.json'),
    sheets: require('./locales/de/sheets.json'),
    player: require('./locales/de/player.json'),
    content: require('./locales/de/content.json'),
    reader: require('./locales/de/reader.json'),
  }),
  ru: () => ({
    common: require('./locales/ru/common.json'),
    home: require('./locales/ru/home.json'),
    collection: require('./locales/ru/collection.json'),
    settings: require('./locales/ru/settings.json'),
    sheets: require('./locales/ru/sheets.json'),
    player: require('./locales/ru/player.json'),
    content: require('./locales/ru/content.json'),
    reader: require('./locales/ru/reader.json'),
  }),
  hi: () => ({
    common: require('./locales/hi/common.json'),
    home: require('./locales/hi/home.json'),
    collection: require('./locales/hi/collection.json'),
    settings: require('./locales/hi/settings.json'),
    sheets: require('./locales/hi/sheets.json'),
    player: require('./locales/hi/player.json'),
    content: require('./locales/hi/content.json'),
    reader: require('./locales/hi/reader.json'),
  }),
  sw: () => ({
    common: require('./locales/sw/common.json'),
    home: require('./locales/sw/home.json'),
    collection: require('./locales/sw/collection.json'),
    settings: require('./locales/sw/settings.json'),
    sheets: require('./locales/sw/sheets.json'),
    player: require('./locales/sw/player.json'),
    content: require('./locales/sw/content.json'),
    reader: require('./locales/sw/reader.json'),
  }),
  ha: () => ({
    common: require('./locales/ha/common.json'),
    home: require('./locales/ha/home.json'),
    collection: require('./locales/ha/collection.json'),
    settings: require('./locales/ha/settings.json'),
    sheets: require('./locales/ha/sheets.json'),
    player: require('./locales/ha/player.json'),
    content: require('./locales/ha/content.json'),
    reader: require('./locales/ha/reader.json'),
  }),
  uz: () => ({
    common: require('./locales/uz/common.json'),
    home: require('./locales/uz/home.json'),
    collection: require('./locales/uz/collection.json'),
    settings: require('./locales/uz/settings.json'),
    sheets: require('./locales/uz/sheets.json'),
    player: require('./locales/uz/player.json'),
    content: require('./locales/uz/content.json'),
    reader: require('./locales/uz/reader.json'),
  }),
  bs: () => ({
    common: require('./locales/bs/common.json'),
    home: require('./locales/bs/home.json'),
    collection: require('./locales/bs/collection.json'),
    settings: require('./locales/bs/settings.json'),
    sheets: require('./locales/bs/sheets.json'),
    player: require('./locales/bs/player.json'),
    content: require('./locales/bs/content.json'),
    reader: require('./locales/bs/reader.json'),
  }),
  nl: () => ({
    common: require('./locales/nl/common.json'),
    home: require('./locales/nl/home.json'),
    collection: require('./locales/nl/collection.json'),
    settings: require('./locales/nl/settings.json'),
    sheets: require('./locales/nl/sheets.json'),
    player: require('./locales/nl/player.json'),
    content: require('./locales/nl/content.json'),
    reader: require('./locales/nl/reader.json'),
  }),
  ml: () => ({
    common: require('./locales/ml/common.json'),
    home: require('./locales/ml/home.json'),
    collection: require('./locales/ml/collection.json'),
    settings: require('./locales/ml/settings.json'),
    sheets: require('./locales/ml/sheets.json'),
    player: require('./locales/ml/player.json'),
    content: require('./locales/ml/content.json'),
    reader: require('./locales/ml/reader.json'),
  }),
  ta: () => ({
    common: require('./locales/ta/common.json'),
    home: require('./locales/ta/home.json'),
    collection: require('./locales/ta/collection.json'),
    settings: require('./locales/ta/settings.json'),
    sheets: require('./locales/ta/sheets.json'),
    player: require('./locales/ta/player.json'),
    content: require('./locales/ta/content.json'),
    reader: require('./locales/ta/reader.json'),
  }),
};

/** Languages whose locale JSON files are bundled in this build. */
export const BUNDLED_LOCALE_LANGUAGES: readonly AppLanguage[] = Object.keys(
  BUNDLED_LOCALE_LOADERS,
) as AppLanguage[];

const customLoaders = new Map<AppLanguage, LocaleLoader>();
const loadedCache = new Map<AppLanguage, NamespaceResources>();
let remoteLocaleLoader: RemoteLocaleLoader | null = null;

/** Registers a synchronous locale loader (e.g. on-disk cached pack or test fixture). */
export function registerLocaleLoader(
  language: AppLanguage,
  loader: LocaleLoader,
): () => void {
  customLoaders.set(language, loader);
  loadedCache.delete(language);
  return () => {
    if (customLoaders.get(language) === loader) {
      customLoaders.delete(language);
      loadedCache.delete(language);
    }
  };
}

/** Registers an async on-demand locale loader for future downloadable language packs. */
export function registerRemoteLocaleLoader(
  loader: RemoteLocaleLoader | null,
): void {
  remoteLocaleLoader = loader;
}

/** Clears the in-memory parsed namespace cache (primarily for tests). */
export function clearLoadedResourcesCache(): void {
  loadedCache.clear();
}

/** True when `language` has a bundled or registered synchronous locale loader. */
export function hasBundledLocale(language: AppLanguage): boolean {
  return (
    customLoaders.has(language) ||
    Object.prototype.hasOwnProperty.call(BUNDLED_LOCALE_LOADERS, language)
  );
}

/**
 * Lazily loads and caches a single language's 8 namespaces.
 * In-progress languages without bundled JSONs yet return empty namespaces so
 * i18next falls back cleanly to `'en'`.
 */
export function loadLanguageResources(
  language: AppLanguage,
): NamespaceResources {
  const cached = loadedCache.get(language);
  if (cached) {
    return cached;
  }
  const loader =
    customLoaders.get(language) ?? BUNDLED_LOCALE_LOADERS[language];
  if (!loader) {
    return createEmptyNamespaces();
  }
  const loaded = loader();
  loadedCache.set(language, loaded);
  return loaded;
}

/**
 * Loads ONLY `'en'` (source fallback) and `language` (when distinct and
 * available). Used by `i18n/index.ts` at app startup so 40+ locales never sit
 * parsed in Hermes memory at once.
 */
export function loadInitialResources(
  language: AppLanguage,
): Record<string, NamespaceResources> {
  const initial: Record<string, NamespaceResources> = {
    [SOURCE_LANGUAGE]: loadLanguageResources(SOURCE_LANGUAGE),
  };
  if (language !== SOURCE_LANGUAGE && hasBundledLocale(language)) {
    initial[language] = loadLanguageResources(language);
  }
  return initial;
}

/**
 * Async hook for loading a non-bundled language on demand (e.g. from an
 * onboarding download cache) and merging it into the in-memory cache.
 */
export async function loadRemoteLanguageResources(
  language: AppLanguage,
): Promise<NamespaceResources | null> {
  if (hasBundledLocale(language)) {
    return loadLanguageResources(language);
  }
  if (!remoteLocaleLoader) {
    return null;
  }
  const partial = await remoteLocaleLoader(language);
  if (!partial) {
    return null;
  }
  const merged: NamespaceResources = {
    ...createEmptyNamespaces(),
    ...partial,
  };
  loadedCache.set(language, merged);
  return merged;
}

export type ResourcesMap = {
  readonly en: SourceResources;
  readonly [language: string]: NamespaceResources;
};

/**
 * Lazy getter-backed view of bundled locales, preserved for TypeScript
 * `types/i18next.d.ts` and test setups that initialize i18next across bundled
 * languages. Production app startup uses `loadInitialResources(currentLanguage)`
 * so unrequested locales are never parsed.
 */
const lazyResources = {} as ResourcesMap;
for (const lang of BUNDLED_LOCALE_LANGUAGES) {
  Object.defineProperty(lazyResources, lang, {
    enumerable: true,
    configurable: true,
    get: () => loadLanguageResources(lang),
  });
}

export const resources: ResourcesMap = lazyResources;
