// @ai-generated
/**
 * Related verses on the device: the backend's envelope
 * (contracts/content/v1/envelope-related-verses.json) installed into SQLite,
 * and read back for a verse by topic and heading.
 */
import fs from 'fs';
import path from 'path';
import {
  databaseDir,
  deleteDatabaseAsync,
  openDatabaseAsync,
  resetDatabases,
} from '@/test-utils/mockExpoSqlite';
import type {ContentEnvelope, Manifest} from '@/types/content';

const KEY = 'qf:related_verses:1';
const META = {
  name: 'Related verses by topic',
  language: 'arabic',
  attribution: 'Al-Mu’jam al-Mufahras, via Quran Foundation',
};

function envelope(): ContentEnvelope {
  return JSON.parse(
    fs.readFileSync(
      path.join(
        __dirname,
        '../../../contracts/content/v1/envelope-related-verses.json',
      ),
      'utf8',
    ),
  );
}

function load(): typeof import('../relatedVersesInstaller') {
  return require('../relatedVersesInstaller');
}

function registryModule(): typeof import('../contentRegistry') {
  return require('../contentRegistry');
}

async function install(pack = envelope(), meta = META) {
  const {relatedVersesInstaller} = load();
  const {createSqliteContentRegistry, emptyRow} = registryModule();
  await relatedVersesInstaller.install(KEY, pack, meta);
  await createSqliteContentRegistry().upsert({
    ...emptyRow(KEY, 'related_verses'),
    version: pack.version,
    installed_at: 1,
  });
  relatedVersesInstaller.onInstalled?.();
}

type Read = [topic: string, sections: [string | null, string[]][]][];

/** `[topic, [[heading, ['3:2', '26:100-103']]]]`, null for no heading. */
async function read(verseKey: string, language = 'en'): Promise<Read> {
  const {topics} = await load().getRelatedVerses(verseKey, language);
  return topics.map(topic => [
    topic.name,
    topic.sections.map(({heading, spans}) => [
      heading,
      spans.map(({surah, from, to}) =>
        from === to ? `${surah}:${from}` : `${surah}:${from}-${to}`,
      ),
    ]),
  ]);
}

beforeEach(() => {
  jest.resetModules();
  jest.doMock('expo-sqlite', () => ({
    openDatabaseAsync,
    deleteDatabaseAsync,
  }));
});
afterEach(resetDatabases);

it('lists the related verses of a verse by topic and heading, without the verse', async () => {
  await install();
  expect(await read('2:255')).toEqual([
    [
      'Allah',
      [
        ['The Ever-Living', ['3:2', '20:111', '25:58', '40:65']],
        ['The Sustainer', ['3:2', '20:111']],
      ],
    ],
    // The heading repeats the topic's name: shown once.
    ['Intercession', [[null, ['2:48', '2:123', '26:100-103', '53:26']]]],
    // No English name: Arabic. No heading at all.
    ['النوم', [[null, ['18:18-19', '39:42']]]],
  ]);
  expect((await load().getRelatedVerses('2:255', 'en')).sources).toEqual([
    META.attribution,
  ]);
});

it('names topics in the app language, else English, else Arabic', async () => {
  await install();
  const names = async (language: string) =>
    (await read('2:255', language)).map(([name]) => name);
  expect(await names('ar')).toEqual(['الله', 'الشفاعة', 'النوم']);
  expect(await names('fr')).toEqual(['Allah', 'Intercession', 'النوم']);
});

it('cuts the verse out of a range it is in', async () => {
  await install();
  expect(await read('26:101')).toEqual([
    [
      'Intercession',
      [[null, ['2:48', '2:123', '2:255', '26:100', '26:102-103', '53:26']]],
    ],
  ]);
  expect(await read('18:18')).toEqual([
    ['النوم', [[null, ['2:255', '18:19', '39:42']]]],
  ]);
});

it('knows which verses have related verses', async () => {
  const {hasRelatedVerses} = load();
  expect(await hasRelatedVerses('2:255')).toBe(false);
  await install();
  for (const verse of ['2:255', '26:100', '26:102', '26:103', '39:42'])
    expect(await hasRelatedVerses(verse)).toBe(true);
  for (const verse of ['26:99', '26:104', '1:1', 'not a verse'])
    expect(await hasRelatedVerses(verse)).toBe(false);
  expect(await load().getRelatedVerses('1:1', 'en')).toEqual({
    topics: [],
    sources: [],
  });
});

it('puts verses right under the topic before those under its headings', async () => {
  const pack = envelope();
  pack.snapshot.records.push({
    record_type: 'related_verse_group',
    id: 900,
    relation_id: 17,
    sub_relation_id: null,
    verses: [
      {verse_key_from: '2:255', verse_key_to: '2:255'},
      {verse_key_from: '112:1', verse_key_to: '112:4'},
    ],
  });
  await install(pack);
  const [[, sections]] = await read('2:255');
  expect(sections[0]).toEqual([null, ['112:1-4']]);
  expect(sections.map(([heading]) => heading)).toEqual([
    null,
    'The Ever-Living',
    'The Sustainer',
  ]);
});

it('survives a restart, and an update replaces every row', async () => {
  await install();
  jest.resetModules();
  expect(await load().hasRelatedVerses('39:42')).toBe(true);
  const next = envelope();
  next.version = 2;
  next.snapshot.records = next.snapshot.records.filter(row => row.id !== 612);
  const changed = jest.fn();
  const stop = load().onRelatedVersesChange(changed);
  await install(next);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await load().hasRelatedVerses('39:42')).toBe(false);
  expect(await load().hasRelatedVerses('2:255')).toBe(true);
  stop();
});

it('shows nothing once removed, and nothing whose install never completed', async () => {
  const {relatedVersesInstaller, hasRelatedVerses, onRelatedVersesChange} =
    load();
  const pack = envelope();
  await relatedVersesInstaller.install(KEY, pack, META);
  // Rows without a registry entry: the install was cut off.
  expect(await hasRelatedVerses('2:255')).toBe(false);
  await install(pack);
  expect(await hasRelatedVerses('2:255')).toBe(true);
  const changed = jest.fn();
  onRelatedVersesChange(changed);
  await relatedVersesInstaller.remove(KEY);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await hasRelatedVerses('2:255')).toBe(false);
});

it.each<[string, (pack: ContentEnvelope) => void]>([
  ['another group', p => (p.snapshot.resource_group = 'chapter_infos')],
  ['another resource', p => (p.snapshot.resource_id = 2)],
  ['no records', p => (p.snapshot.records = [])],
  ['a topic without names', p => (p.snapshot.records[0].names = {})],
  [
    'a topic without an Arabic name',
    p => (p.snapshot.records[0].names = {en: 'Allah'}),
  ],
  ['a group of an unknown topic', p => p.snapshot.records.shift()],
  [
    'a group of an unknown heading',
    p =>
      (p.snapshot.records = p.snapshot.records.filter(
        row => row.record_type !== 'sub_relation' || row.id !== 98,
      )),
  ],
  [
    'a verse that does not exist',
    p =>
      (p.snapshot.records[6].verses = [
        {verse_key_from: '2:255', verse_key_to: '2:287'},
      ]),
  ],
  [
    'a range over two surahs',
    p =>
      (p.snapshot.records[6].verses = [
        {verse_key_from: '2:255', verse_key_to: '3:2'},
      ]),
  ],
  [
    'a range that runs backwards',
    p =>
      (p.snapshot.records[6].verses = [
        {verse_key_from: '2:255', verse_key_to: '2:254'},
      ]),
  ],
])('refuses %s, and keeps the installed copy', async (_what, breakIt) => {
  await install();
  const pack = envelope();
  breakIt(pack);
  await expect(
    load().relatedVersesInstaller.install(KEY, pack, META),
  ).rejects.toThrow('related_verses');
  expect((await read('2:255')).length).toBe(3);
});

it('refuses content without a credit to show', async () => {
  await expect(
    load().relatedVersesInstaller.install(KEY, envelope(), {name: 'x'}),
  ).rejects.toThrow('invalid_related_verses_metadata');
});

it('skips record types it does not know, and groups of one verse', async () => {
  const pack = envelope();
  pack.snapshot.records.push(
    {record_type: 'relation_note', id: 1, text: 'later'},
    {
      record_type: 'related_verse_group',
      id: 901,
      relation_id: 245,
      sub_relation_id: null,
      verses: [{verse_key_from: '1:1', verse_key_to: '1:1'}],
    },
  );
  await install(pack);
  expect(await load().hasRelatedVerses('1:1')).toBe(false);
  expect(await load().hasRelatedVerses('2:255')).toBe(true);
});

it('keeps the copy only when the server does not know related verses', async () => {
  const {relatedVersesInstaller} = load();
  const manifest = (kinds?: Manifest['kinds']): Manifest => ({
    format: 1,
    generated_at: 'x',
    paused: false,
    resources: [],
    kinds,
  });
  const keeps = (kinds?: Manifest['kinds']) =>
    relatedVersesInstaller.retainIfAbsent?.(KEY, manifest(kinds));
  expect(await keeps(undefined)).toBe(true);
  expect(await keeps(['tafsir'])).toBe(true);
  expect(await keeps(['tafsir', 'related_verses'])).toBe(false);
  expect(relatedVersesInstaller.supportsSchemaVersion(1)).toBe(true);
  expect(relatedVersesInstaller.supportsSchemaVersion(2)).toBe(false);
});

describe('the databases of older app versions', () => {
  const OLD = ['qul_similar.db', 'qul_themes.db', 'qul_mutashabihat.db'];
  const files = () =>
    fs.readdirSync(databaseDir()).filter(name => name.startsWith('qul_'));
  const put = (...names: string[]) =>
    names.forEach(name =>
      fs.writeFileSync(path.join(databaseDir(), name), 'old'),
    );
  const settled = () => new Promise(resolve => setTimeout(resolve, 0));

  it('are deleted once the related verses are installed, and nothing else is', async () => {
    put(...OLD, 'qul_other.db');
    const {relatedVersesInstaller} = load();
    await expect(
      relatedVersesInstaller.install(KEY, envelope(), {name: 'x'}),
    ).rejects.toThrow();
    // Installed, but the registry does not confirm it yet.
    await relatedVersesInstaller.install(KEY, envelope(), META);
    await settled();
    expect(files()).toHaveLength(4);
    await install();
    await settled();
    expect(files()).toEqual(['qul_other.db']);
    expect(await load().hasRelatedVerses('2:255')).toBe(true);
  });

  it('may be missing or refuse to go', async () => {
    put('qul_themes.db');
    // Still open, which refuses the deletion.
    await openDatabaseAsync('qul_similar.db');
    await install();
    await settled();
    expect(files()).toEqual(['qul_similar.db']);
    expect(await load().hasRelatedVerses('2:255')).toBe(true);
  });
});
