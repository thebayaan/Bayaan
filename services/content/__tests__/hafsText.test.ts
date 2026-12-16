// @ai-generated
import type {ContentEnvelope} from '@/types/content';
import type {QuranData} from '@/types/quran';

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

it('defers validation and accepts ten changes but not eleven on install or read', async () => {
  const {hafsInstaller} = load();
  expect(mockRead).not.toHaveBeenCalled();
  const edition = (count: number) =>
    rows.map((row, i) =>
      i < count ? {...row, text_qpc_hafs: 'ن ' + row.text_qpc_hafs} : row,
    );
  await hafsInstaller.install(key, envelope(edition(10)), undefined);
  const saved = mockCache;
  expect(load().hasInstalledHafs()).toBe(true);
  await expect(
    hafsInstaller.install(key, envelope(edition(11)), undefined),
  ).rejects.toThrow('invalid_hafs_snapshot');
  expect(mockCache).toBe(saved);
  mockCache = JSON.stringify(edition(11));
  expect(load().hasInstalledHafs()).toBe(false);
});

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
  expect(load().hasInstalledHafs()).toBe(false);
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
  expect(load().hasInstalledHafs()).toBe(false);
  for (const copy of [
    '{',
    JSON.stringify(rows.slice(1)),
    JSON.stringify([...rows.slice(1), {...rows[0], verse_key: '1:8'}]),
  ]) {
    mockCache = copy;
    expect(load().hafsText('1:1')).toBe(Object.values(bundled)[0].text);
  }
});
