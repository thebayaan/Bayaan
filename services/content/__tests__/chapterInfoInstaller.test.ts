import {bundledChapter} from '../chapterInfo';
import {openDatabaseAsync, resetDatabases} from '@/test-utils/mockExpoSqlite';
import type {ContentEnvelope, Manifest} from '@/types/content';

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

const italian = {language: 'italian', attribution: 'Italian credit'};
const english = {language: 'english', attribution: 'English credit'};
const arabic = {
  language: 'ar',
  attribution: 'Arabic credit',
  direction: 'rtl',
} as const;

function load(): typeof import('../chapterInfoInstaller') {
  return require('../chapterInfoInstaller');
}

function registry() {
  const {
    createSqliteContentRegistry,
  }: typeof import('../contentRegistry') = require('../contentRegistry');
  return createSqliteContentRegistry();
}

async function register(key: string) {
  const {
    emptyRow,
  }: typeof import('../contentRegistry') = require('../contentRegistry');
  await registry().upsert({
    ...emptyRow(key, 'chapter_info'),
    version: 1,
    installed_at: 1,
  });
  load().chapterInfoInstaller.onInstalled?.();
}

beforeEach(() => {
  jest.resetModules();
  jest.doMock('expo-sqlite', () => ({openDatabaseAsync}));
});
afterEach(resetDatabases);

async function legacyDatabase(version: number) {
  const db = await openDatabaseAsync('chapter-info.db');
  await db.execAsync(`CREATE TABLE chapter_infos (
    resource_key TEXT NOT NULL, chapter_id INTEGER NOT NULL,
    text TEXT NOT NULL, source TEXT NOT NULL, direction TEXT NOT NULL,
    PRIMARY KEY (resource_key, chapter_id));
    INSERT INTO chapter_infos VALUES ('qf:chapter_infos:155', 1, 'v1', 'Original credit', 'ltr');
    PRAGMA user_version = ${version};`);
  await register(edition(155).key);
  return db;
}

it('retains a legacy edition until its language is known', async () => {
  await legacyDatabase(1);
  const {chapterInfoInstaller} = load();
  const manifest: Manifest = {
    format: 1,
    generated_at: 'x',
    paused: false,
    kinds: ['chapter_info'],
    resources: [],
  };
  expect(
    await chapterInfoInstaller.retainIfAbsent?.(edition(155).key, manifest),
  ).toBe(true);
});

it('recovers a v1 fallback after its key disappeared from the registry catalog', async () => {
  await legacyDatabase(1);
  const manifest = {
    format: 1 as const,
    generated_at: 'x',
    paused: false,
    resources: [],
    chapterFallbacks: [{key: edition(155).key, meta: italian}],
  };
  await registry().setState({manifest});
  await load().backfillChapterLanguages(null);
  expect((await load().installedChapter(1, ['it']))?.text).toBe('v1');
});

it.each([0, 1])(
  'upgrades v%i without guessing languages and retains the backfill across restarts',
  async version => {
    const db = await legacyDatabase(version);
    const manifest: Manifest = {
      format: 1,
      generated_at: 'x',
      paused: false,
      resources: [
        {
          key: edition(155).key,
          kind: 'chapter_info',
          source: 'qf',
          version: 1,
          status: 'active',
          meta: italian,
          bytes: 42,
          sha256: 's',
        },
      ],
    };
    const {backfillChapterLanguages, installedChapter} = load();
    await backfillChapterLanguages({...manifest, resources: []});
    expect(await installedChapter(1, ['it'])).toBeNull();
    expect(await db.getFirstAsync('PRAGMA user_version')).toEqual({
      user_version: 2,
    });
    await registry().setState({manifest});
    await backfillChapterLanguages({...manifest, resources: []});
    jest.resetModules();
    expect(await load().installedChapter(1, ['it'])).toEqual({
      text: 'v1',
      source: 'Original credit',
      direction: 'ltr',
    });
    expect(await load().installedChapter(1, ['en'])).toBeNull();
  },
);

it('credits the installed English edition for both Italian gaps and refreshes on withdrawal', async () => {
  const {
    chapterInfoInstaller: installer,
    installedChapter,
    onChapterChange,
  } = load();
  const changed = jest.fn();
  const stop = onChapterChange(changed);
  const it = edition(155),
    en = edition(58);
  const preferences = ['fr', 'it'];
  await installer.install(it.key, it, italian);
  await installer.install(en.key, en, english);
  await register(it.key);
  await register(en.key);
  const db = await openDatabaseAsync('chapter-info.db');
  expect(await db.getFirstAsync('PRAGMA user_version')).toEqual({
    user_version: 2,
  });
  expect((await installedChapter(28, preferences))?.source).toBe(
    'Italian credit',
  );
  for (const chapter of [29, 114]) {
    const row = await installedChapter(chapter, preferences);
    expect(row?.text).toBe(`58/${chapter}`);
    expect(row?.source).toBe('English credit');
    expect(row?.source).not.toContain('Piccardo');
  }
  await installer.remove(it.key);
  await installer.onWithdrawn(it.key);
  expect((await installedChapter(28, preferences))?.text).toBe('58/28');
  await installer.remove(en.key);
  expect(await installedChapter(29, preferences)).toBeNull();
  expect(bundledChapter(29)?.source).toContain('Maududi');
  expect(changed).toHaveBeenCalledTimes(4);
  stop();
});

it('uses the newest installed copy of a language, then older copies for gaps', async () => {
  const {
    chapterInfoInstaller: installer,
    installedChapter,
    storedChapterKeys,
  } = load();
  const older = edition(888),
    newer = edition(155),
    ar = edition(1123);
  await installer.install(older.key, older, italian);
  await installer.install(newer.key, newer, {...italian, language: 'it'});
  await installer.install(ar.key, ar, arabic);
  for (const pack of [older, newer, ar]) await register(pack.key);
  expect(await storedChapterKeys()).toContain(newer.key);
  expect((await installedChapter(28, ['it', 'ar']))?.text).toBe('155/28');
  expect((await installedChapter(29, ['it', 'ar']))?.text).toBe('888/29');
  expect((await installedChapter(29, ['Arabic', 'it']))?.text).toBe('1123/29');
  expect(await installedChapter(1, ['fr'])).toBeNull();
});

it('accepts a new gap and lists the pack before registry commit', async () => {
  const {
    chapterInfoInstaller: installer,
    installedChapter,
    storedChapterKeys,
  } = load();
  const pack = edition(888);
  pack.snapshot.records.shift();
  await installer.install(pack.key, pack, english);
  expect(await storedChapterKeys()).toEqual([pack.key]);
  expect(await installedChapter(2, ['en'])).toBeNull();
  await register(pack.key);
  expect(await installedChapter(1, ['en'])).toBeNull();
  expect((await installedChapter(2, ['en']))?.text).toBe('888/2');
});

it('skips removed, failed and withdrawn copies even if their payload is newer', async () => {
  const {chapterInfoInstaller: installer, installedChapter} = load();
  const older = edition(888),
    newer = edition(155);
  await installer.install(older.key, older, italian);
  await register(older.key);
  await installer.install(newer.key, newer, italian);
  await register(newer.key);
  const db = registry();
  const row = await db.get(newer.key);
  if (!row) throw new Error('missing install');
  for (const patch of [
    {user_removed: true},
    {version: 0, installed_at: null},
  ]) {
    await db.upsert({...row, ...patch});
    expect((await installedChapter(1, ['it']))?.text).toBe('888/1');
  }
  await db.upsert(row);
  await db.setState({
    manifest: {
      format: 1,
      generated_at: 'x',
      paused: false,
      resources: [
        {
          key: newer.key,
          kind: 'chapter_info',
          status: 'withdrawn',
          version: 1,
          source: 'qf',
        },
      ],
    },
  });
  expect((await installedChapter(1, ['it']))?.text).toBe('888/1');
});

it('rejects invalid metadata, a wrong edition or duplicates before deleting an installed copy', async () => {
  const {chapterInfoInstaller: installer, installedChapter} = load();
  const ar = edition(1123);
  await installer.install(ar.key, ar, arabic);
  await register(ar.key);
  await expect(
    installer.install(ar.key, ar, {
      ...arabic,
      attribution: ' ',
      author: 'Scholar',
    }),
  ).rejects.toThrow('invalid_chapter_metadata');
  await expect(
    installer.install(ar.key, ar, {...arabic, language: ''}),
  ).rejects.toThrow('invalid_chapter_metadata');
  await expect(
    installer.install(ar.key, edition(58), undefined),
  ).rejects.toThrow('mismatch');
  ar.snapshot.records.push(ar.snapshot.records[0]);
  await expect(installer.install(ar.key, ar, arabic)).rejects.toThrow(
    'invalid_chapter_info',
  );
  ar.snapshot.records = [];
  await expect(installer.install(ar.key, ar, arabic)).rejects.toThrow(
    'invalid_chapter_info',
  );
  expect(await installedChapter(114, ['ar'])).toMatchObject({
    text: '1123/114',
    direction: 'rtl',
    source: 'Arabic credit',
  });
});
