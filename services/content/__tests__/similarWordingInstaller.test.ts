// @ai-generated
/**
 * Verses with almost the same wording, on the device: the backend's envelope
 * (contracts/content/v1/envelope-similar-wording.json, real records) installed
 * into SQLite, and read back for a verse.
 */
import fs from 'fs';
import path from 'path';
import {openDatabaseAsync, resetDatabases} from '@/test-utils/mockExpoSqlite';
import type {ContentEnvelope, Manifest} from '@/types/content';

const KEY = 'qf:similar_wording:1';
const META = {
  name: 'Similar wording (mutashabihat)',
  language: 'arabic',
  attribution: 'Quran Foundation',
};

function envelope(): ContentEnvelope {
  return JSON.parse(
    fs.readFileSync(
      path.join(
        __dirname,
        '../../../contracts/content/v1/envelope-similar-wording.json',
      ),
      'utf8',
    ),
  );
}

function load(): typeof import('../similarWordingInstaller') {
  return require('../similarWordingInstaller');
}

function registryModule(): typeof import('../contentRegistry') {
  return require('../contentRegistry');
}

async function install(pack = envelope(), meta = META) {
  const {similarWordingInstaller} = load();
  const {createSqliteContentRegistry, emptyRow} = registryModule();
  await similarWordingInstaller.install(KEY, pack, meta);
  await createSqliteContentRegistry().upsert({
    ...emptyRow(KEY, 'similar_wording'),
    version: pack.version,
    installed_at: 1,
  });
  similarWordingInstaller.onInstalled?.();
}

type Member = {verse_key: string; phrase_ranges: object[]};
type Side = {verse_key: string; positions: unknown};
type Difference = {kind: string; words: Side[]};
/** The pair of 7:122 and 20:70. */
function pair(pack: ContentEnvelope) {
  const row = pack.snapshot.records.find(({members}) =>
    (members as Member[]).some(({verse_key}) => verse_key === '7:122'),
  );
  if (!row) throw new Error('no pair for 7:122');
  return {
    row,
    members: row.members as Member[],
    differences: row.differences as Difference[],
  };
}

beforeEach(() => {
  jest.resetModules();
  jest.doMock('expo-sqlite', () => ({openDatabaseAsync}));
});
afterEach(resetDatabases);

it('gives the other verse of each pair, its similar part and the words that differ', async () => {
  await install();
  const {getSimilarWording} = load();
  // "Moses and Aaron" against "Aaron and Moses".
  expect(await getSimilarWording('7:122')).toEqual({
    pairs: [
      {
        key: expect.stringMatching(/^qf:similar_wording:1:\d+$/),
        verseKey: '20:70',
        ranges: [{from: 6, to: 8}],
        differences: [
          {kind: 'prefix', positions: [6]},
          {kind: 'order', positions: [8]},
          {kind: 'prefix', positions: [7]},
        ],
        askedDifferences: [
          {kind: 'prefix', positions: [1]},
          {kind: 'order', positions: [2]},
          {kind: 'prefix', positions: [3]},
        ],
      },
    ],
    sources: ['Quran Foundation'],
  });
  const {pairs} = await getSimilarWording('20:70');
  expect(pairs.map(({verseKey}) => verseKey)).toEqual(['7:122', '26:48']);
  expect(pairs[0].ranges).toEqual([{from: 1, to: 3}]);
  expect(pairs[0].differences.map(({positions}) => positions)).toEqual([
    [1],
    [2],
    [3],
  ]);
});

it('has no positions in a verse that only lacks a word the other has', async () => {
  await install();
  const {getSimilarWording} = load();
  expect((await getSimilarWording('16:119')).pairs).toMatchObject([
    {verseKey: '2:160', differences: [{positions: []}]},
  ]);
  expect((await getSimilarWording('2:160')).pairs).toMatchObject([
    {verseKey: '16:119', differences: [{positions: [10, 11, 12]}]},
  ]);
});

it('knows which verses are in a pair', async () => {
  const {hasSimilarWording} = load();
  expect(await hasSimilarWording('7:122')).toBe(false);
  await install();
  for (const verse of ['7:122', '20:70', '3:52', '5:111', '2:181'])
    expect(await hasSimilarWording(verse)).toBe(true);
  for (const verse of ['1:1', '7:123', 'not a verse'])
    expect(await hasSimilarWording(verse)).toBe(false);
  expect(await load().getSimilarWording('1:1')).toEqual({
    pairs: [],
    sources: [],
  });
});

it('survives a restart, and an update replaces every row', async () => {
  await install();
  jest.resetModules();
  expect(await load().hasSimilarWording('7:122')).toBe(true);
  const next = envelope();
  next.version = 2;
  const {row} = pair(next);
  next.snapshot.records = next.snapshot.records.filter(one => one !== row);
  const changed = jest.fn();
  const stop = load().onSimilarWordingChange(changed);
  await install(next);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await load().hasSimilarWording('7:122')).toBe(false);
  expect(await load().hasSimilarWording('3:52')).toBe(true);
  stop();
});

it('shows nothing once removed, and nothing whose install never completed', async () => {
  const {similarWordingInstaller, hasSimilarWording, onSimilarWordingChange} =
    load();
  await similarWordingInstaller.install(KEY, envelope(), META);
  // Rows without a registry entry: the install was cut off.
  expect(await hasSimilarWording('7:122')).toBe(false);
  await install();
  expect(await hasSimilarWording('7:122')).toBe(true);
  const changed = jest.fn();
  onSimilarWordingChange(changed);
  await similarWordingInstaller.remove(KEY);
  expect(changed).toHaveBeenCalledTimes(1);
  expect(await hasSimilarWording('7:122')).toBe(false);
});

it('takes a kind of difference it does not know', async () => {
  const pack = envelope();
  for (const difference of pair(pack).differences) difference.kind = 'later';
  await install(pack);
  expect((await load().getSimilarWording('7:122')).pairs).toMatchObject([
    {differences: [{kind: 'later'}, {kind: 'later'}, {kind: 'later'}]},
  ]);
});

it.each<[string, (pack: ContentEnvelope) => void]>([
  ['another group', p => (p.snapshot.resource_group = 'mutashabihat')],
  ['another resource', p => (p.snapshot.resource_id = 2)],
  ['no records', p => (p.snapshot.records = [])],
  ['a text id', p => (pair(p).row.id = '12')],
  ['an id given twice', p => p.snapshot.records.push(pair(p).row)],
  ['one verse', p => pair(p).members.splice(1)],
  [
    'three verses',
    p => pair(p).members.push({...pair(p).members[0], verse_key: '1:1'}),
  ],
  ['a verse that does not exist', p => (pair(p).members[0].verse_key = '7:0')],
  ['a verse without a place', p => (pair(p).members[0].phrase_ranges = [])],
  ['no differences', p => (pair(p).row.differences = [])],
  ['differences that are no list', p => (pair(p).row.differences = null)],
  ['a difference without words', p => (pair(p).row.differences = [{}])],
  ['a difference without a kind', p => (pair(p).differences[0].kind = '')],
  ['a difference in one verse', p => pair(p).differences[0].words.splice(1)],
  [
    'a difference with the verses the other way round',
    p => pair(p).differences[0].words.reverse(),
  ],
  [
    'a difference that marks nothing',
    p => pair(p).differences[0].words.forEach(side => (side.positions = [])),
  ],
  [
    'a position in text',
    p => (pair(p).differences[0].words[0].positions = ['1']),
  ],
  [
    'a position outside the similar part',
    p => (pair(p).differences[0].words[0].positions = [4]),
  ],
])('refuses %s, and keeps the installed copy', async (_what, breakIt) => {
  await install();
  const pack = envelope();
  breakIt(pack);
  await expect(
    load().similarWordingInstaller.install(KEY, pack, META),
  ).rejects.toThrow(/similar_wording|invalid_mutashabihat/);
  expect((await load().getSimilarWording('20:70')).pairs).toHaveLength(2);
});

it('refuses content without a credit to show', async () => {
  await expect(
    load().similarWordingInstaller.install(KEY, envelope(), {name: 'x'}),
  ).rejects.toThrow('invalid_similar_wording_metadata');
});

it('skips record types and kinds of likeness it does not know', async () => {
  const pack = envelope();
  pack.snapshot.records.push(
    {record_type: 'mutashabihat_note', id: 1, text: 'later'},
    {
      record_type: 'mutashabihat_group',
      id: 2,
      kind: 'same_meaning',
      members: [{verse_key: '1:1'}, {verse_key: '1:2'}],
    },
  );
  await install(pack);
  expect(await load().hasSimilarWording('1:1')).toBe(false);
  expect(await load().hasSimilarWording('7:122')).toBe(true);
});

it('keeps the copy only when the server does not know similar wording', async () => {
  const {similarWordingInstaller} = load();
  const keeps = (kinds?: Manifest['kinds']) =>
    similarWordingInstaller.retainIfAbsent?.(KEY, {
      format: 1,
      generated_at: 'x',
      paused: false,
      resources: [],
      kinds,
    });
  expect(await keeps(undefined)).toBe(true);
  expect(await keeps(['tafsir', 'mutashabihat'])).toBe(true);
  expect(await keeps(['mutashabihat', 'similar_wording'])).toBe(false);
  expect(similarWordingInstaller.supportsSchemaVersion(1)).toBe(true);
  expect(similarWordingInstaller.supportsSchemaVersion(2)).toBe(false);
});
