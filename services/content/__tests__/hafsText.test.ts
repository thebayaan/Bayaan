// @ai-generated
import type {ContentEnvelope} from '@/types/content';
import type {QuranData} from '@/types/quran';
import type {EngineDeps} from '../contentEngine';
import {createMemoryContentRegistry, emptyRow} from '../contentRegistry';

let mockCache: string | undefined;
const mockRead = jest.fn(() => mockCache);
jest.mock('react-native-mmkv', () => ({
  createMMKV: () => ({
    getString: mockRead,
    set: (_key: string, value: string) => {
      mockCache = value;
    },
    remove: () => {
      mockCache = undefined;
    },
  }),
}));
const flag = process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED;
const bundled = require('@/data/quran.json') as QuranData;
const key = 'qf:quran_core:1';
const changed = 'نٓ\u00a0١';
const rows = Object.values(bundled).map(({verse_key, text}) => ({
  verse_key,
  text_qpc_hafs: verse_key === '1:1' ? changed : text,
}));
function load() {
  jest.resetModules();
  return {
    ...(require('../hafsText') as typeof import('../hafsText')),
    ...(require('@/services/quran/quranText') as typeof import('@/services/quran/quranText')),
  };
}
function envelope(
  records: ContentEnvelope['snapshot']['records'],
): ContentEnvelope {
  return {
    envelope: 1,
    key,
    version: 3,
    source: 'qf',
    fetched_at: 'x',
    snapshot: {
      resource_group: 'quran_core',
      resource_id: 1,
      schema_version: 1,
      records,
    },
  };
}
beforeEach(() => {
  mockRead.mockClear();
  mockCache = undefined;
  process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED = 'true';
});
afterEach(() => {
  if (flag === undefined) delete process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED;
  else process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED = flag;
});

const edition = (count: number) =>
  rows.map((row, i) =>
    i < count ? {...row, text_qpc_hafs: 'ن ' + row.text_qpc_hafs} : row,
  );

it('defers validation and accepts ten changes but not eleven on install or read', async () => {
  const {hafsInstaller} = load();
  expect(mockRead).not.toHaveBeenCalled();
  await hafsInstaller.install(key, envelope(edition(10)), undefined);
  const saved = mockCache;
  expect(load().hafsCacheStatus()).toBe('installed');
  await expect(
    hafsInstaller.install(key, envelope(edition(11)), undefined),
  ).rejects.toThrow('invalid_hafs_snapshot');
  expect(mockCache).toBe(saved);
  mockCache = JSON.stringify(edition(11));
  expect(load().hafsCacheStatus()).toBe('rejected');
});

it('ties the rejection fingerprint to the bundled verse keys and text', () => {
  const pairs = Object.values(bundled).map(verse => [
    verse.verse_key,
    verse.text,
  ]);
  expect(load().hafsInstaller.bundleFingerprint).toBe(
    require('crypto')
      .createHash('sha256')
      .update(JSON.stringify(pairs))
      .digest('hex') + ':10:1',
  );
});

it.each(['download', 'cache', 'cache without digest'])(
  'skips an over-limit %s only for the same version, digest and bundle',
  async source => {
    const cached = source !== 'download';
    const noDigest = source === 'cache without digest';
    mockCache = JSON.stringify(cached ? edition(11) : rows);
    const saved = mockCache;
    const registry = createMemoryContentRegistry();
    const previous = {
      ...emptyRow(key, 'hafs_text'),
      version: cached ? 3 : 2,
      sha256: noDigest ? null : cached ? 'sha3' : 'sha2',
      installed_at: 1,
      upstream_schema_version: 1,
    };
    await registry.upsert(previous);
    let version = 3;
    let sha256 = 'sha3';
    const getDownloadTicket = jest.fn(async () => ({
      url: 'u',
      version,
      sha256,
      bytes: 42,
      expires_at: 'x',
    }));
    const track = jest.fn();
    function launch(fingerprint = 'original') {
      const {hafsInstaller} = load();
      const {runContentCheck} =
        require('../contentEngine') as typeof import('../contentEngine');
      const deps: EngineDeps = {
        registry,
        installers: {
          hafs_text: {...hafsInstaller, bundleFingerprint: fingerprint},
        },
        api: {
          fetchManifest: jest.fn(async () => ({
            status: 'ok' as const,
            etag: `v${version}`,
            manifest: {
              format: 1 as const,
              generated_at: 'x',
              paused: false,
              resources: [
                {
                  key,
                  kind: 'hafs_text' as const,
                  source: 'qf',
                  status: 'active' as const,
                  version,
                  upstream_schema_version: 1,
                  sha256: noDigest ? undefined : sha256,
                },
              ],
            },
          })),
          getDownloadTicket,
          fetchText: async () =>
            JSON.stringify({
              ...envelope(edition(11)),
              version,
            }),
        },
        isOnWifi: async () => true,
        sha256: async () => sha256,
        now: () => 100,
        notify: jest.fn(),
        track,
      };
      return (force = false) =>
        runContentCheck(deps, {wanted: () => [key], force});
    }
    await launch()();
    expect(await registry.get(key)).toMatchObject({
      version: cached ? 0 : 2,
      sha256: cached ? null : 'sha2',
      rejected_version: 3,
      rejected_sha256: noDigest ? ':original' : 'sha3:original',
      failures: 0,
      next_retry_at: null,
    });
    expect(mockCache).toBe(saved);
    const check = launch();
    expect(await check()).toBe('skipped_recent');
    await check(true);
    expect(getDownloadTicket).toHaveBeenCalledTimes(cached ? 0 : 1);
    expect(track).toHaveBeenCalledTimes(cached ? 0 : 1);
    version = 4;
    await check(true);
    expect(getDownloadTicket).toHaveBeenCalledTimes(cached ? 1 : 2);
    expect((await registry.get(key))?.rejected_version).toBe(4);
    sha256 = 'replacement';
    await check(true);
    const attempts = noDigest ? 1 : cached ? 2 : 3;
    expect(getDownloadTicket).toHaveBeenCalledTimes(attempts);
    expect((await registry.get(key))?.rejected_sha256).toBe(
      noDigest ? ':original' : 'replacement:original',
    );

    // A revised bundle now agrees with one more verse of the refused edition.
    const revised = {...bundled};
    const first = Object.keys(revised)[0];
    revised[first] = {...revised[first], text: edition(11)[0].text_qpc_hafs};
    jest.doMock('@/data/quran.json', () => revised);
    try {
      const retry = launch('revised');
      await retry(true);
      expect(getDownloadTicket).toHaveBeenCalledTimes(attempts + 1);
      sha256 = 'stale';
      await retry(true);
      expect(getDownloadTicket).toHaveBeenCalledTimes(attempts + 1);
      expect(load().hafsText('1:2')).toBe(edition(11)[1].text_qpc_hafs);
    } finally {
      jest.dontMock('@/data/quran.json');
    }
    expect(await registry.get(key)).toMatchObject({
      version: 4,
      sha256: 'replacement',
      rejected_version: null,
      rejected_sha256: null,
    });
  },
);

it('ignores even a complete cache by default', () => {
  delete process.env.EXPO_PUBLIC_QPC_HAFS_ENABLED;
  mockCache = JSON.stringify(rows);
  expect(load().hafsText('1:1')).toBe(Object.values(bundled)[0].text);
  expect(mockRead).not.toHaveBeenCalled();
});

it('selects one exact edition per launch without replacing bundled metadata', async () => {
  const first = load();
  await first.hafsInstaller.install(
    key,
    envelope([...rows].reverse()),
    undefined,
  );
  expect(first.hafsText('1:1')).not.toBe(changed);
  const next = load();
  expect(next.hafsText('1:1')).toBe(changed);
  expect(next.hafsText('2:72')).toBe(rows[78].text_qpc_hafs);
  expect(next.hafsText('not-a-key')).toBeUndefined();
  expect(Object.values(next.quranData())[0]).toEqual({
    ...Object.values(bundled)[0],
    text: changed,
  });
  expect(Object.keys(next.quranData())).toEqual(Object.keys(bundled));
  await next.hafsInstaller.remove(key);
  expect(load().hafsCacheStatus()).toBe('missing');
});

it('keeps Second Look word numbers on the bundle when synced text differs', () => {
  mockCache = JSON.stringify(rows);
  expect(load().hafsText('1:1')).toBe(changed);
  const {ayahLetters, lettersOf} =
    require('@/services/recitation/secondLook/ayahLetters') as typeof import('@/services/recitation/secondLook/ayahLetters');
  expect(ayahLetters(1, 1)).toEqual(
    Object.values(bundled)[0].text.split(/\s+/).map(lettersOf).filter(Boolean),
  );
});

it('rejects incomplete or damaged downloads without replacing a good copy', async () => {
  const saved = JSON.stringify(rows);
  mockCache = saved;
  const {hafsInstaller} = load();
  for (const bad of [
    rows.slice(1),
    [rows[1], ...rows.slice(1)],
    [{verse_key: '1:1', text: 'not Hafs'}, ...rows.slice(1)],
    [{verse_key: '1:1', text_qpc_hafs: 'نٓ ٢'}, ...rows.slice(1)],
  ]) {
    await expect(
      hafsInstaller.install(key, envelope(bad), undefined),
    ).rejects.toThrow('invalid_hafs_snapshot');
  }
  expect(mockCache).toBe(saved);
});

it('falls back on unreadable storage, malformed JSON or missing keys', () => {
  mockRead.mockImplementationOnce(() => {
    throw new Error('offline');
  });
  expect(load().hafsCacheStatus()).toBe('missing');
  for (const copy of [
    '{',
    JSON.stringify(rows.slice(1)),
    JSON.stringify([...rows.slice(1), {...rows[0], verse_key: '1:8'}]),
  ]) {
    mockCache = copy;
    expect(load().hafsText('1:1')).toBe(Object.values(bundled)[0].text);
  }
});
