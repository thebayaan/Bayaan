// @ai-generated
/**
 * Shared phrases on the device: the backend's envelope
 * (contracts/content/v1/envelope-mutashabihat.json, real records) installed
 * into SQLite, and read back for a verse.
 */
import fs from 'fs';
import path from 'path';
import {openDatabaseAsync, resetDatabases} from '@/test-utils/mockExpoSqlite';
import type {ContentEnvelope, Manifest} from '@/types/content';

const KEY = 'qf:mutashabihat:1';
const META = {
  name: 'Shared phrases (mutashabihat)',
  language: 'arabic',
  attribution: 'Quran Foundation',
};

function envelope(): ContentEnvelope {
  return JSON.parse(
    fs.readFileSync(
      path.join(
        __dirname,
        '../../../contracts/content/v1/envelope-mutashabihat.json',
      ),
      'utf8',
    ),
  );
}

function load(): typeof import('../mutashabihatInstaller') {
  return require('../mutashabihatInstaller');
}

function registryModule(): typeof import('../contentRegistry') {
  return require('../contentRegistry');
}

async function install(pack = envelope(), meta = META) {
  const {mutashabihatInstaller} = load();
  const {createSqliteContentRegistry, emptyRow} = registryModule();
  await mutashabihatInstaller.install(KEY, pack, meta);
  await createSqliteContentRegistry().upsert({
    ...emptyRow(KEY, 'mutashabihat'),
    version: pack.version,
    installed_at: 1,
  });
  mutashabihatInstaller.onInstalled?.();
}

type Member = {verse_key: string; phrase_ranges: object[]};
const members = (pack: ContentEnvelope, index = 0) =>
  pack.snapshot.records[index].members as Member[];

beforeEach(() => {
  jest.resetModules();
  jest.doMock('expo-sqlite', () => ({openDatabaseAsync}));
});
afterEach(resetDatabases);

it('lists the phrases of a verse, the rarest first, with the other verses in order', async () => {
  await install();
  const {phrases, sources} = await load().getSharedPhrases('2:3');
  expect(
    phrases.map(({ranges, verseCount, verses}) => [
      verseCount,
      ranges.map(({from, to}) => `${from}-${to}`).join(),
      verses.map(verse => verse.verseKey).join(' '),
    ]),
  ).toEqual([
    [2, '4-8', '8:3'],
    [3, '5-8', '8:3 22:35'],
    [6, '6-8', '8:3 22:35 28:54 32:16 42:38'],
    [6, '4-5', '5:55 8:3 9:71 27:3 31:4'],
  ]);
  expect(phrases[0].verses).toEqual([
    {verseKey: '8:3', ranges: [{from: 2, to: 6}]},
  ]);
  expect(sources).toEqual(['Quran Foundation']);
});

it('gives every place of a phrase that a verse has twice', async () => {
  await install();
  const {phrases} = await load().getSharedPhrases('2:173');
  expect(phrases[0].verses.at(-1)).toEqual({
    verseKey: '2:203',
    ranges: [
      {from: 10, to: 12},
      {from: 15, to: 17},
    ],
  });
  expect((await load().getSharedPhrases('2:203')).phrases[0].ranges).toEqual([
    {from: 10, to: 12},
    {from: 15, to: 17},
  ]);
});

it('leaves out the most common phrases, and verses with only those', async () => {
  await install();
  // 3:185 is only in a level 3 phrase of the envelope.
  expect(await load().hasSharedPhrases('3:185')).toBe(false);
  expect(await load().getSharedPhrases('3:185')).toEqual({
    phrases: [],
    sources: [],
  });
});

it('knows which verses have a phrase', async () => {
  const {hasSharedPhrases} = load();
  expect(await hasSharedPhrases('2:3')).toBe(false);
  await install();
  for (const verse of ['2:3', '2:181', '8:6', '13:37', '37:130'])
    expect(await hasSharedPhrases(verse)).toBe(true);
  for (const verse of ['1:1', '2:4', 'not a verse'])
    expect(await hasSharedPhrases(verse)).toBe(false);
});

it('survives a restart, and an update replaces every row', async () => {
  await install();
  jest.resetModules();
  expect(await load().hasSharedPhrases('2:182')).toBe(true);
  const next = envelope();
  next.version = 2;
  next.snapshot.records = next.snapshot.records.filter(
    row => !(row.members as Member[]).some(m => m.verse_key === '2:182'),
  );
  const changed = jest.fn();
  const stop = load().onMutashabihatChange(changed);
  await install(next);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await load().hasSharedPhrases('2:182')).toBe(false);
  expect(await load().hasSharedPhrases('2:3')).toBe(true);
  stop();
});

it('shows nothing once removed, and nothing whose install never completed', async () => {
  const {mutashabihatInstaller, hasSharedPhrases, onMutashabihatChange} =
    load();
  await mutashabihatInstaller.install(KEY, envelope(), META);
  // Rows without a registry entry: the install was cut off.
  expect(await hasSharedPhrases('2:3')).toBe(false);
  await install();
  expect(await hasSharedPhrases('2:3')).toBe(true);
  const changed = jest.fn();
  onMutashabihatChange(changed);
  await mutashabihatInstaller.remove(KEY);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await hasSharedPhrases('2:3')).toBe(false);
});

const range = (word_from: unknown, word_to: unknown) => ({word_from, word_to});

it.each<[string, (pack: ContentEnvelope) => void]>([
  ['another group', p => (p.snapshot.resource_group = 'related_verses')],
  ['another resource', p => (p.snapshot.resource_id = 2)],
  ['no records', p => (p.snapshot.records = [])],
  ['a text id', p => (p.snapshot.records[0].id = '12')],
  ['an id given twice', p => (p.snapshot.records[1].id = 12)],
  ['a phrase without a level', p => (p.snapshot.records[0].level = null)],
  ['a phrase of one verse', p => members(p).splice(1)],
  ['a phrase without verses', p => (p.snapshot.records[0].members = null)],
  ['a verse that does not exist', p => (members(p)[0].verse_key = '2:287')],
  ['the same verse twice', p => (members(p)[1].verse_key = '2:3')],
  ['a verse without a place', p => (members(p)[0].phrase_ranges = [])],
  [
    'a place before the words',
    p => (members(p)[0].phrase_ranges = [range(0, 2)]),
  ],
  [
    'a place that runs backwards',
    p => (members(p)[0].phrase_ranges = [range(3, 2)]),
  ],
  ['a place in text', p => (members(p)[0].phrase_ranges = [range('1', '2')])],
])('refuses %s, and keeps the installed copy', async (_what, breakIt) => {
  await install();
  const pack = envelope();
  breakIt(pack);
  await expect(
    load().mutashabihatInstaller.install(KEY, pack, META),
  ).rejects.toThrow('mutashabihat');
  expect((await load().getSharedPhrases('2:3')).phrases).toHaveLength(4);
});

it('refuses content without a credit to show', async () => {
  await expect(
    load().mutashabihatInstaller.install(KEY, envelope(), {name: 'x'}),
  ).rejects.toThrow('invalid_mutashabihat_metadata');
});

it('skips record types and kinds of likeness it does not know', async () => {
  const pack = envelope();
  pack.snapshot.records.push(
    {record_type: 'mutashabihat_note', id: 1, text: 'later'},
    {
      record_type: 'mutashabihat_group',
      id: 12,
      kind: 'similar_wording',
      level: 1,
      members: [{verse_key: '1:1'}, {verse_key: '1:2'}],
    },
  );
  await install(pack);
  expect(await load().hasSharedPhrases('1:1')).toBe(false);
  expect(await load().hasSharedPhrases('2:3')).toBe(true);
});

it('keeps the copy only when the server does not know shared phrases', async () => {
  const {mutashabihatInstaller} = load();
  const keeps = (kinds?: Manifest['kinds']) =>
    mutashabihatInstaller.retainIfAbsent?.(KEY, {
      format: 1,
      generated_at: 'x',
      paused: false,
      resources: [],
      kinds,
    });
  expect(await keeps(undefined)).toBe(true);
  expect(await keeps(['tafsir', 'related_verses'])).toBe(true);
  expect(await keeps(['tafsir', 'mutashabihat'])).toBe(false);
  expect(mutashabihatInstaller.supportsSchemaVersion(1)).toBe(true);
  expect(mutashabihatInstaller.supportsSchemaVersion(2)).toBe(false);
});
