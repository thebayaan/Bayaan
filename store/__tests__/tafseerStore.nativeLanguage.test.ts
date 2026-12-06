// @ai-generated
import {resetDatabases} from '@/test-utils/mockExpoSqlite';
import type {AppLanguage} from '@/i18n/languages';

jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);

const mockFetchFullTafseer = jest.fn();
jest.mock('@/services/tafseer/TafseerApiService', () => ({
  tafseerApiService: {
    fetchFullTafseer: (...args: unknown[]) => mockFetchFullTafseer(...args),
  },
}));

type StoreModule = typeof import('../tafseerStore');
type DbModule = typeof import('@/services/tafseer/TafseerDbService');

async function loadForLanguage(language: AppLanguage) {
  jest.doMock('@/i18n/language', () => ({currentLanguage: language}));
  let useTafseerStore!: StoreModule['useTafseerStore'];
  let shouldAutoSelectDownloadedTafseer!: StoreModule['shouldAutoSelectDownloadedTafseer'];
  let tafseerDbService!: DbModule['tafseerDbService'];

  jest.isolateModules(() => {
    const storeMod = require('../tafseerStore') as StoreModule;
    useTafseerStore = storeMod.useTafseerStore;
    shouldAutoSelectDownloadedTafseer =
      storeMod.shouldAutoSelectDownloadedTafseer;
    tafseerDbService = (
      require('@/services/tafseer/TafseerDbService') as DbModule
    ).tafseerDbService;
  });

  await tafseerDbService.initialize();
  return {useTafseerStore, shouldAutoSelectDownloadedTafseer, tafseerDbService};
}

function makeEditionResult(
  identifier: string,
  language: string,
  direction: 'ltr' | 'rtl' = 'rtl',
) {
  return {
    edition: {
      identifier,
      name: `Tafseer ${identifier}`,
      englishName: `Tafseer ${identifier}`,
      language,
      direction,
    },
    verses: [{surahNumber: 1, ayahNumber: 1, verseKey: '1:1', text: 'text'}],
  };
}

beforeEach(async () => {
  await resetDatabases();
  mockFetchFullTafseer.mockReset();
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
});

afterEach(() => {
  jest.restoreAllMocks();
  mockFetchFullTafseer.mockReset();
});

describe('tafseerStore native-language auto-switching', () => {
  it.each([
    ['ar', '16', 'Arabic', 'rtl'],
    ['ur', '160', 'Urdu', 'rtl'],
    ['bn', '164', 'Bengali', 'ltr'],
    ['ru', '170', 'Russian', 'ltr'],
  ] as const)(
    'switches %s reader from bundled English 169 to freshly downloaded native tafseer %s',
    async (lang, editionId, editionLanguage, direction) => {
      const {useTafseerStore} = await loadForLanguage(lang);
      // Bundled English Ibn Kathir remains the offline startup default.
      expect(useTafseerStore.getState().selectedTafseerId).toBe('169');

      mockFetchFullTafseer.mockResolvedValue(
        makeEditionResult(editionId, editionLanguage, direction),
      );
      await useTafseerStore.getState().downloadTafseer(editionId);

      expect(useTafseerStore.getState().selectedTafseerId).toBe(editionId);
    },
  );

  it('keeps an existing non-default native selection when downloading a second native tafseer', async () => {
    const {useTafseerStore} = await loadForLanguage('ar');
    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('16', 'Arabic', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('16');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('16');

    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('14', 'Arabic', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('14');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('16');
  });

  it('does not auto-switch when a non-English reader downloads a tafseer in a different language', async () => {
    const {useTafseerStore} = await loadForLanguage('ar');
    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('160', 'Urdu', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('160');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('169');
  });

  it('preserves English bundled 169 default when downloading another English or foreign tafseer', async () => {
    const {useTafseerStore} = await loadForLanguage('en');
    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('168', 'English', 'ltr'),
    );
    await useTafseerStore.getState().downloadTafseer('168');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('169');

    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('16', 'Arabic', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('16');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('169');
  });

  it('prefers another downloaded native tafseer over bundled English 169 when deleting the active one', async () => {
    const {useTafseerStore, tafseerDbService} = await loadForLanguage('ar');
    await tafseerDbService.saveTafseer(
      '169',
      'Ibn Kathir (Abridged)',
      'Ibn Kathir (Abridged)',
      'English',
      'ltr',
      [{surahNumber: 1, ayahNumber: 1, verseKey: '1:1', text: 'en'}],
    );
    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('14', 'Arabic', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('14');
    mockFetchFullTafseer.mockResolvedValueOnce(
      makeEditionResult('16', 'Arabic', 'rtl'),
    );
    await useTafseerStore.getState().downloadTafseer('16');
    useTafseerStore.getState().setSelectedTafseerId('16');

    await useTafseerStore.getState().deleteTafseer('16');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('14');

    // Deleting the last native tafseer falls back cleanly to bundled 169.
    await useTafseerStore.getState().deleteTafseer('14');
    expect(useTafseerStore.getState().selectedTafseerId).toBe('169');
  });

  it('guards shouldAutoSelectDownloadedTafseer safely when language is missing', async () => {
    const {shouldAutoSelectDownloadedTafseer} = await loadForLanguage('en');
    expect(
      shouldAutoSelectDownloadedTafseer('169', 'Arabic', undefined as never),
    ).toBe(false);
    expect(
      shouldAutoSelectDownloadedTafseer(null, 'Arabic', undefined as never),
    ).toBe(true);
  });
});
