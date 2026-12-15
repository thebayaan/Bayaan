import {bundledChapter, type ChapterInfo} from '../chapterInfo';
import {
  chapterInfoInstaller as installer,
  installedChapter,
  onChapterChange,
  purgeUnlistedChapters,
} from '../chapterInfoInstaller';
import type {ContentEnvelope} from '@/types/content';

let mockRows = new Map<string, ChapterInfo>();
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
  await installer.install(it.key, it, {author: 'Piccardo'});
  await installer.install(en.key, en, {author: 'Maududi'});
  expect((await installedChapter(28, 'it'))?.source).toContain('Piccardo');
  for (const chapter of [29, 114]) {
    const row = await installedChapter(chapter, 'it');
    expect(row?.text).toBe(`58/${chapter}`);
    expect(row?.source).toContain('English, Maududi 58');
    expect(row?.source).not.toContain('Piccardo');
  }
  await installer.remove(it.key);
  await installer.onWithdrawn(it.key);
  expect((await installedChapter(28, 'it'))?.text).toBe('58/28');
  await installer.remove(en.key);
  expect(await installedChapter(29, 'it')).toBeNull();
  expect(bundledChapter(29)?.source).toContain('Maududi');
  expect(mockRows.size).toBe(0);
  expect(changed).toHaveBeenCalledTimes(4);
  stop();
});

it('removes an unregistered copy on withdrawal, not while paused', async () => {
  const en = edition(58);
  await installer.install(en.key, en, undefined);
  const manifest = {
    format: 1 as const,
    generated_at: 'x',
    paused: true,
    resources: [],
  };
  await purgeUnlistedChapters(manifest);
  expect(mockRows.size).toBe(114);
  await purgeUnlistedChapters({...manifest, paused: false});
  expect(mockRows.size).toBe(0);
});

it('rejects a wrong edition, new gap or duplicate before deleting an installed copy', async () => {
  const ar = edition(1123);
  await installer.install(ar.key, ar, {direction: 'rtl'});
  await expect(
    installer.install(ar.key, edition(58), undefined),
  ).rejects.toThrow('mismatch');
  ar.snapshot.records.pop();
  await expect(installer.install(ar.key, ar, undefined)).rejects.toThrow(
    'incomplete',
  );
  ar.snapshot.records.push(ar.snapshot.records[0]);
  await expect(installer.install(ar.key, ar, undefined)).rejects.toThrow(
    'invalid',
  );
  expect(await installedChapter(114, 'ar')).toMatchObject({
    text: '1123/114',
    direction: 'rtl',
  });
});
