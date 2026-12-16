import {bundledChapter, type ChapterInfo} from '../chapterInfo';
import {
  chapterInfoInstaller as installer,
  installedChapter,
  onChapterChange,
  storedChapterKeys,
} from '../chapterInfoInstaller';
import type {ContentEnvelope} from '@/types/content';

const mockRows = new Map<string, ChapterInfo>();
const mockDb = {
  execAsync: jest.fn(),
  async getAllAsync() {
    return [...new Set([...mockRows.keys()].map(id => id.split('/')[0]))].map(
      resource_key => ({resource_key}),
    );
  },
  async getFirstAsync(_: string, [key, chapter]: [string, number]) {
    return mockRows.get(`${key}/${chapter}`) ?? null;
  },
  async runAsync(
    sql: string,
    [key, chapter, text, source, direction]: [
      string,
      number,
      string,
      string,
      'ltr' | 'rtl',
    ],
  ) {
    if (sql.startsWith('DELETE')) {
      for (const id of mockRows.keys())
        if (id.startsWith(`${key}/`)) mockRows.delete(id);
    } else mockRows.set(`${key}/${chapter}`, {text, source, direction});
  },
};
jest.mock('expo-sqlite', () => ({openDatabaseAsync: async () => mockDb}));
jest.mock('@/services/sync/qfSyncTransaction', () => ({
  withQfSyncTransaction: async (
    db: unknown,
    task: (db: unknown) => Promise<void>,
  ) => task(db),
}));

function edition(id: number): ContentEnvelope {
  return {
    key: `qf:chapter_infos:${id}`,
    version: 1,
    envelope: 1,
    source: 'qf',
    fetched_at: 'x',
    snapshot: {
      resource_group: 'chapter_infos',
      resource_id: id,
      resource_content_id: id,
      schema_version: 1,
      records: Array.from({length: 114}, (_, i) => ({
        chapter_id: i + 1,
        text: `${id}/${i + 1}`,
        source: id === 155 ? 'Piccardo' : null,
      })).filter(row => id !== 155 || ![29, 114].includes(row.chapter_id)),
    },
  };
}

beforeEach(() => {
  mockRows.clear();
});

it('credits the installed English edition for both Italian gaps and refreshes on withdrawal', async () => {
  const changed = jest.fn();
  const stop = onChapterChange(changed);
  const it = edition(155),
    en = edition(58);
  const keys = [it.key, en.key];
  await installer.install(it.key, it, {attribution: 'Italian credit'});
  await installer.install(en.key, en, {attribution: 'English credit'});
  expect(mockDb.execAsync).toHaveBeenCalledWith(
    expect.stringContaining('PRAGMA user_version = 1'),
  );
  expect((await installedChapter(28, keys))?.source).toBe('Italian credit');
  for (const chapter of [29, 114]) {
    const row = await installedChapter(chapter, keys);
    expect(row?.text).toBe(`58/${chapter}`);
    expect(row?.source).toBe('English credit');
    expect(row?.source).not.toContain('Piccardo');
  }
  await installer.remove(it.key);
  await installer.onWithdrawn(it.key);
  expect((await installedChapter(28, keys))?.text).toBe('58/28');
  await installer.remove(en.key);
  expect(await installedChapter(29, keys)).toBeNull();
  expect(bundledChapter(29)?.source).toContain('Maududi');
  expect(mockRows.size).toBe(0);
  expect(changed).toHaveBeenCalledTimes(4);
  stop();
});

it('accepts a new gap and lists the pack before registry commit', async () => {
  const pack = edition(888);
  pack.snapshot.records.shift();
  await installer.install(pack.key, pack, {name: 'New edition'});
  expect(await storedChapterKeys()).toEqual([pack.key]);
  expect(await installedChapter(1, [pack.key])).toBeNull();
});

it('falls back to author, edition name, then Quran Foundation for credit', async () => {
  const pack = edition(888);
  await installer.install(pack.key, pack, {
    attribution: ' ',
    author: ' Scholar ',
    name: 'Edition',
  });
  expect((await installedChapter(1, [pack.key]))?.source).toBe(
    'Scholar, via Quran Foundation',
  );
  await installer.install(pack.key, pack, {author: ' ', name: 'Edition'});
  expect((await installedChapter(1, [pack.key]))?.source).toBe(
    'Edition, via Quran Foundation',
  );
  await installer.install(pack.key, pack, undefined);
  expect((await installedChapter(1, [pack.key]))?.source).toBe(
    'Quran Foundation',
  );
});

it('rejects a wrong edition or duplicate before deleting an installed copy', async () => {
  const ar = edition(1123);
  await installer.install(ar.key, ar, {direction: 'rtl', author: 'Scholar'});
  await expect(
    installer.install(ar.key, edition(58), undefined),
  ).rejects.toThrow('mismatch');
  ar.snapshot.records.push(ar.snapshot.records[0]);
  await expect(
    installer.install(ar.key, ar, {author: 'Scholar'}),
  ).rejects.toThrow('invalid');
  expect(await installedChapter(114, [ar.key])).toMatchObject({
    text: '1123/114',
    direction: 'rtl',
  });
});
