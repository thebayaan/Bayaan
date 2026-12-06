// @ai-generated
import {
  BUNDLED_LOCALE_LANGUAGES,
  clearLoadedResourcesCache,
  hasBundledLocale,
  loadInitialResources,
  loadLanguageResources,
  loadRemoteLanguageResources,
  namespaces,
  registerLocaleLoader,
  registerRemoteLocaleLoader,
  type NamespaceResources,
} from '../resources';
import {SHIPPED_LANGUAGES, type AppLanguage} from '../languages';

function makeStubNamespaces(label: string): NamespaceResources {
  return {
    common: {stub: label},
    home: {},
    collection: {},
    settings: {},
    sheets: {},
    player: {},
    content: {},
    reader: {},
  };
}

afterEach(() => {
  clearLoadedResourcesCache();
  registerRemoteLocaleLoader(null);
});

describe('lazy locale resource loader', () => {
  it('loads ONLY "en" when currentLanguage is "en" without parsing other locales', () => {
    const mockFrLoader = jest.fn(() => makeStubNamespaces('fr'));
    const unregister = registerLocaleLoader('fr', mockFrLoader);
    try {
      const initial = loadInitialResources('en');
      expect(Object.keys(initial)).toEqual(['en']);
      expect(mockFrLoader).not.toHaveBeenCalled();
    } finally {
      unregister();
    }
  });

  it('loads ONLY "en" + currentLanguage when currentLanguage is non-English', () => {
    const mockFrLoader = jest.fn(() => makeStubNamespaces('fr'));
    const mockTrLoader = jest.fn(() => makeStubNamespaces('tr'));
    const unregisterFr = registerLocaleLoader('fr', mockFrLoader);
    const unregisterTr = registerLocaleLoader('tr', mockTrLoader);
    try {
      const initial = loadInitialResources('fr');
      expect(Object.keys(initial).sort()).toEqual(['en', 'fr']);
      expect(mockFrLoader).toHaveBeenCalledTimes(1);
      expect(mockTrLoader).not.toHaveBeenCalled();
      expect(initial.fr?.common).toEqual({stub: 'fr'});
    } finally {
      unregisterFr();
      unregisterTr();
    }
  });

  it('caches parsed namespaces so subsequent lookups do not re-invoke the loader', () => {
    const mockBnLoader = jest.fn(() => makeStubNamespaces('bn'));
    const unregister = registerLocaleLoader('bn', mockBnLoader);
    try {
      const first = loadLanguageResources('bn');
      const second = loadLanguageResources('bn');
      expect(first).toBe(second);
      expect(mockBnLoader).toHaveBeenCalledTimes(1);
    } finally {
      unregister();
    }
  });

  it('returns empty namespace shells for unbundled languages without throwing', () => {
    const unbundled = 'so' as AppLanguage;
    expect(hasBundledLocale(unbundled)).toBe(false);
    const loaded = loadLanguageResources(unbundled);
    expect(Object.keys(loaded).sort()).toEqual([...namespaces].sort());
    for (const ns of namespaces) {
      expect(loaded[ns]).toEqual({});
    }
    const initial = loadInitialResources(unbundled);
    expect(Object.keys(initial)).toEqual(['en']);
  });

  it('supports async remote/on-demand locale loaders for future downloadable packs', async () => {
    const unbundled = 'so' as AppLanguage;
    const remoteLoader = jest.fn(async (lang: string) =>
      lang === unbundled ? {common: {appName: 'Bayaan'}} : null,
    );
    registerRemoteLocaleLoader(remoteLoader);

    const loaded = await loadRemoteLanguageResources(unbundled);
    expect(remoteLoader).toHaveBeenCalledWith(unbundled);
    expect(loaded?.common).toEqual({appName: 'Bayaan'});
    expect(loaded?.home).toEqual({});
    // Cached for synchronous access afterwards.
    expect(loadLanguageResources(unbundled).common).toEqual({
      appName: 'Bayaan',
    });
  });

  it('includes every shipped locale in BUNDLED_LOCALE_LANGUAGES', () => {
    expect(BUNDLED_LOCALE_LANGUAGES).toHaveLength(SHIPPED_LANGUAGES.length);
    for (const lang of SHIPPED_LANGUAGES) {
      expect(BUNDLED_LOCALE_LANGUAGES).toContain(lang);
    }
  });
});
