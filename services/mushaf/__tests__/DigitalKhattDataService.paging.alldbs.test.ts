// @ai Qariah (A10s plan F1) — the words table is read in rowid pages.
/**
 * LOCAL-ONLY (skipped unless BAYAAN_OVERLAY_DB_DIR is set; needs Node >= 22.13
 * for node:sqlite):
 *
 *   BAYAAN_OVERLAY_DB_DIR=bundled npx jest DigitalKhattDataService.paging.alldbs --watchAll=false
 *
 * The real DigitalKhattDataService loads the real Hafs words DB in pages of
 * WORDS_PAGE_ROWS rows. The paged read must give exactly the words of one
 * read of the whole table, and it must let a timer run between the pages: on
 * a Samsung A10s one read of all 83,668 rows held the shared Expo native
 * queue for about 7 s (planning/samsung-a10s-device-plan.md, F1).
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-sqlite', () =>
  jest
    .requireActual('@/services/mushaf/__fixtures__/bundledDkSqlite')
    .bundledDkSqliteModule(),
);
jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/user/0/app.test/files/',
  readDirectoryAsync: async () => [],
  getInfoAsync: async () => ({exists: false}),
}));

import {
  DigitalKhattDataService,
  WORDS_PAGE_ROWS,
} from '../DigitalKhattDataService';
import {
  bundledDkFile,
  hasNodeSqlite,
  type BundledDkSqliteFake,
} from '../__fixtures__/bundledDkSqlite';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

interface SqliteDb {
  prepare(sql: string): {all(): Record<string, unknown>[]};
  close(): void;
}

interface WordRow {
  id: number;
  text: string;
  location: string;
}

/** The Hafs words, read in one statement (not through the data service). */
function readAllWords(): WordRow[] {
  const {DatabaseSync} = require('node:sqlite') as {
    DatabaseSync: new (file: string, options?: object) => SqliteDb;
  };
  const db = new DatabaseSync(bundledDkFile('dk_words'), {readOnly: true});
  try {
    return db
      .prepare('SELECT id, text, location FROM words')
      .all()
      .map(r => ({
        id: Number(r.id),
        text: r.text as string,
        location: r.location as string,
      }));
  } finally {
    db.close();
  }
}

const fake = (): BundledDkSqliteFake =>
  (jest.requireMock('expo-sqlite') as {__fake: BundledDkSqliteFake}).__fake;

const wordsReads = (): number =>
  fake().reads.filter(base => base === 'dk_words').length;

const run =
  process.env.BAYAAN_OVERLAY_DB_DIR && hasNodeSqlite()
    ? describe
    : describe.skip;

run('the paged words read (local only)', () => {
  let spies: jest.SpyInstance[] = [];
  beforeAll(() => {
    spies = [
      jest.spyOn(console, 'log').mockImplementation(() => undefined),
      jest.spyOn(console, 'warn').mockImplementation(() => undefined),
    ];
    useMushafSettingsStore.setState({rewayah: 'hafs'});
  });
  afterAll(() => {
    for (const spy of spies) spy.mockRestore();
  });

  it('reads every word in pages, and a timer runs between the pages', async () => {
    const expected = readAllWords();
    const dk = new DigitalKhattDataService();
    let readsWhenTimerRan = -1;
    const init = dk.initialize();
    setTimeout(() => {
      readsWhenTimerRan = wordsReads();
    }, 0);
    await init;

    const pages = Math.ceil(expected.length / WORDS_PAGE_ROWS);
    expect(pages).toBeGreaterThan(1);
    expect(wordsReads()).toBe(pages);
    // The timer ran while the words were still being read.
    expect(readsWhenTimerRan).toBeGreaterThanOrEqual(1);
    expect(readsWhenTimerRan).toBeLessThan(pages);

    for (const row of expected) {
      expect(dk.getWordText(row.id)).toBe(row.text);
    }
    // Ayat al-Kursi: its words in order, as one read of the table gives them.
    const kursi = expected
      .filter(row => row.location.startsWith('2:255:'))
      .map(row => Number(row.location.split(':')[2]))
      .sort((a, b) => a - b);
    expect(
      dk.getVerseWords('2:255').map(word => word.wordPositionInVerse),
    ).toEqual(kursi);
  });
});
