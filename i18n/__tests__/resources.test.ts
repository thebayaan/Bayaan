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

  it('returns empty namespace shells for unbundled inProgress languages without throwing', () => {
    expect(hasBundledLocale('bn')).toBe(false);
    const loaded = loadLanguageResources('bn');
    expect(Object.keys(loaded).sort()).toEqual([...namespaces].sort());
    for (const ns of namespaces) {
      expect(loaded[ns]).toEqual({});
    }
    const initial = loadInitialResources('bn');
    expect(Object.keys(initial)).toEqual(['en']);
  });

  it('supports async remote/on-demand locale loaders for future downloadable packs', async () => {
    const remoteLoader = jest.fn(async (lang: string) =>
      lang === 'bn' ? {common: {appName: 'বয়ান'}} : null,
    );
    registerRemoteLocaleLoader(remoteLoader);

    const loaded = await loadRemoteLanguageResources('bn');
    expect(remoteLoader).toHaveBeenCalledWith('bn');
    expect(loaded?.common).toEqual({appName: 'বয়ান'});
    expect(loaded?.home).toEqual({});
    // Cached for synchronous access afterwards.
    expect(loadLanguageResources('bn').common).toEqual({appName: 'বয়ান'});
  });

  it('includes bundled shipped locales in BUNDLED_LOCALE_LANGUAGES', () => {
    expect(BUNDLED_LOCALE_LANGUAGES).toContain('en');
    expect(BUNDLED_LOCALE_LANGUAGES).toContain('ar');
  });
});
