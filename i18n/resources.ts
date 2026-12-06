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
