// @ai-generated
/**
 * Synced word-by-word editions laid over the bundled wbw-en.db: the chosen
 * meanings edition and the transliteration replace the bundled text by
 * (verse, position); anything they do not cover keeps the bundled English.
 */
import path from 'path';
import {
  expoSqliteModule,
  registerAssetFile,
  resetDatabases,
} from '@/test-utils/mockExpoSqlite';
import {wbwContentDbService} from '../WbwContentDbService';
import {wbwDataService} from '../WBWDataService';
import {
  getWbwDataVersion,
  reloadInstalledWordByWord,
  resetWbwEditionControllerForTesting,
  startWbwEditionController,
  subscribeWbwData,
} from '../wbwEditionController';

jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);

jest.setTimeout(60_000);

const WBW_DB = path.join(__dirname, '../../../data/wbw/wbw-en.db');
const ENGLISH = 'qf:word_by_word_translations:59';
const URDU = 'qf:word_by_word_translations:104';
const TRANSLITERATION = 'qf:word_by_word_transliterations:60';

const meanings = async (verseKey: string) =>
  (await wbwDataService.getVerseWords(verseKey)).map(word => word.translation);

const lazyOpen = jest.fn();

beforeAll(async () => {
  registerAssetFile(require('../../../data/wbw/wbw-en.db'), WBW_DB);
  // A lazy open (Word Study) with a listener registered, then the controller
  // takes the signal over.
  wbwDataService.setInvalidationListener(lazyOpen);
  await wbwDataService.initialize();
  await startWbwEditionController();
});

afterAll(async () => {
  resetWbwEditionControllerForTesting();
  await resetDatabases();
});

describe('WBWDataService with synced editions', () => {
  it('signals the views on every open, reload and edition change, whoever calls it', async () => {
    expect(lazyOpen).toHaveBeenCalled();
    const listener = jest.fn();
    const unsubscribe = subscribeWbwData(listener);
    await wbwDataService.reloadSynced();
    expect(listener).toHaveBeenCalledTimes(1);
    wbwDataService.setTranslationEdition('104');
    wbwDataService.setTranslationEdition('59');
    expect(listener).toHaveBeenCalledTimes(3);
    unsubscribe();
  });

  it('shows the bundled English before anything is synced', async () => {
    expect(await meanings('1:1')).toEqual([
      'In (the) name',
      '(of) Allah',
      'the Most Gracious',
      'the Most Merciful',
    ]);
  });

  it('lays the synced English over the bundled rows by position', async () => {
    await wbwContentDbService.saveEdition(
      {key: ENGLISH, name: 'English', language: 'English', direction: 'ltr'},
      [
        {verseKey: '1:1', position: 2, text: 'of Allah (synced)'},
        {verseKey: '1:1', position: 1, text: 'In the name (synced)'},
      ],
    );
    const version = getWbwDataVersion();
    await reloadInstalledWordByWord();
    expect(getWbwDataVersion()).toBeGreaterThan(version);
    expect(await meanings('1:1')).toEqual([
      'In the name (synced)',
      'of Allah (synced)',
      '',
      '',
    ]);
    // A verse the edition has no words for keeps the bundled English.
    expect((await meanings('103:1'))[0]).toBe('By the time');
  });

  it('versions wbw-content.db with PRAGMA user_version', async () => {
    const db = await expoSqliteModule.openDatabaseAsync('wbw-content.db');
    expect(await db.getFirstAsync('PRAGMA user_version')).toEqual({
      user_version: 1,
    });
  });

  it('a chosen edition not on the device shows the bundled English', async () => {
    wbwDataService.setTranslationEdition('104');
    expect(await meanings('1:1')).toEqual([
      'In (the) name',
      '(of) Allah',
      'the Most Gracious',
      'the Most Merciful',
    ]);
  });

  it('shows the chosen edition once installed, and tells the views', async () => {
    const listener = jest.fn();
    const unsubscribe = subscribeWbwData(listener);
    await wbwContentDbService.saveEdition(
      {key: URDU, name: 'Urdu', language: 'Urdu', direction: 'rtl'},
      [
        {verseKey: '103:1', position: 1, text: 'قسم ہے زمانے کی'},
        {verseKey: '1:1', position: 1, text: 'شروع'},
      ],
    );
    await reloadInstalledWordByWord();
    expect(listener).toHaveBeenCalled();
    unsubscribe();
    expect(wbwDataService.getVerseWordsCached('103:1')).toBeNull();
    expect(await meanings('103:1')).toEqual(['قسم ہے زمانے کی']);
    expect(wbwDataService.getVerseWordsCached('103:1')?.[0].translation).toBe(
      'قسم ہے زمانے کی',
    );
    expect((await meanings('1:1'))[0]).toBe('شروع');
    // Not in the edition: the whole verse stays English, no mixed verse.
    expect((await meanings('103:2'))[0]).toBe('Indeed');
  });

  it('the synced transliteration replaces the bundled one where it has a word', async () => {
    await wbwContentDbService.saveEdition(
      {
        key: TRANSLITERATION,
        name: 'English wbw transliteration',
        language: 'English',
        direction: 'ltr',
      },
      [{verseKey: '2:57', position: 10, text: 'ṭayyibāti (synced)'}],
    );
    await wbwDataService.reloadSynced();
    const words = await wbwDataService.getVerseWords('2:57');
    expect(words[9].transliteration).toBe('ṭayyibāti (synced)');
    expect(words[0].transliteration).toBe('waẓallalnā');
  });

  it('a failed read of a synced edition is shown bundled but not cached', async () => {
    wbwDataService.setTranslationEdition('104');
    await wbwDataService.reloadSynced();
    const read = jest
      .spyOn(wbwContentDbService, 'getVerseTexts')
      .mockRejectedValueOnce(new Error('busy'));
    expect((await meanings('1:1'))[0]).toBe('In (the) name');
    expect(wbwDataService.getVerseWordsCached('1:1')).toBeNull();
    read.mockRestore();
    expect((await meanings('1:1'))[0]).toBe('شروع');
    expect(wbwDataService.getVerseWordsCached('1:1')).not.toBeNull();
  });

  it('switching back to English and removing editions restores the bundled words', async () => {
    wbwDataService.setTranslationEdition('59');
    await wbwContentDbService.deleteEdition(ENGLISH);
    await wbwContentDbService.deleteEdition(TRANSLITERATION);
    await wbwDataService.reloadSynced();
    expect((await meanings('1:1'))[0]).toBe('In (the) name');
    expect(
      (await wbwDataService.getVerseWords('2:57'))[9].transliteration,
    ).toBe('ṭayyibāti');
  });
});
