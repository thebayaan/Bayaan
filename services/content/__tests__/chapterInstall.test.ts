import {installChapterInfos} from '../autoInstall';
import {chapterKeys} from '../chapterInfo';
import {createMemoryContentRegistry, emptyRow} from '../contentRegistry';
import type {EngineDeps} from '../contentEngine';
import type {ContentInstaller, Manifest} from '@/types/content';

jest.mock('../chapterInfoInstaller', () => ({
  backfillChapterLanguages: async () => undefined,
  storedChapterKeys: async () => ['qf:chapter_infos:777'],
}));
const key = (id: number) => `qf:chapter_infos:${id}`;

function manifest(ids: number[], paused = false): Manifest {
  return {
    format: 1,
    generated_at: 'x',
    paused,
    kinds: ['chapter_info'],
    resources: ids.map(id => ({
      key: key(id),
      kind: 'chapter_info' as const,
      source: 'qf',
      version: 1,
      status: 'active' as const,
      upstream_schema_version: 1,
      bytes: 1000,
      sha256: 's',
      meta: {
        language: id === 58 ? 'english' : id === 155 ? 'italian' : 'arabic',
      },
    })),
  };
}

test('selects by language regardless of edition ids', () => {
  const offers = ['arabic', 'english', 'Arabic', 'italian'].map(
    (language, i) => ({
      key: key(i + 700),
      meta: {language},
    }),
  );
  expect(chapterKeys(['fr', 'ar', 'it'], offers)).toEqual([key(700), key(701)]);
  expect(chapterKeys(['it', 'ar'], offers)).toEqual([key(703), key(701)]);
  expect(chapterKeys(['en', 'ar'], offers)).toEqual([key(701)]);
  expect(chapterKeys(['fr'], offers)).toEqual([key(701)]);
  expect(chapterKeys(['ar'], [])).toEqual([]);
});

test('drops editions of an earlier language, keeping the wanted ones and other kinds', async () => {
  const registry = createMemoryContentRegistry();
  for (const id of [155, 58, 1123, 1028]) {
    await registry.upsert({...emptyRow(key(id), 'chapter_info'), version: 1});
  }
  await registry.upsert({...emptyRow('qf:tafsirs:169', 'tafsir'), version: 1});
  const installer = {
    kind: 'chapter_info',
    remove: jest.fn().mockResolvedValue(undefined),
  } as unknown as jest.Mocked<ContentInstaller>;
  const deps = {
    registry,
    installers: {chapter_info: installer},
    isOnWifi: jest.fn().mockResolvedValue(true),
  } as unknown as EngineDeps;

  await installChapterInfos(deps, ['ar'], manifest([1028, 1123, 155, 58]));
  // Arabic wants 1028 and 58 (both installed already): staging's 1123 and the
  // earlier Italian 155 go.
  expect(installer.remove.mock.calls.map(call => call[0])).toEqual([
    key(777), // interrupted install, absent from the registry
    key(155),
    key(1123),
  ]);
  expect(await registry.get(key(155))).toBeNull();
  expect(await registry.get(key(58))).not.toBeNull();
  expect(await registry.get('qf:tafsirs:169')).not.toBeNull();
});

test.each(['installed', 'removed'])(
  'only retires alternate copies after installation: first choice %s',
  async outcome => {
    const registry = createMemoryContentRegistry();
    const wanted = emptyRow(key(1028), 'chapter_info');
    await registry.upsert({...wanted, next_retry_at: 100});
    for (const id of [155, 58, 1123]) {
      await registry.upsert({...emptyRow(key(id), 'chapter_info'), version: 1});
    }
    const deps = {
      registry,
      now: () => 1,
      installers: {chapter_info: {remove: jest.fn()}},
    } as unknown as EngineDeps;
    const reconcile = () =>
      installChapterInfos(deps, ['ar', 'it'], manifest([1028, 1123, 155, 58]));
    await reconcile();
    expect(deps.installers.chapter_info?.remove).not.toHaveBeenCalled();
    expect(await registry.get(key(155))).not.toBeNull();
    expect(await registry.get(key(1123))).not.toBeNull();
    await registry.upsert({
      ...wanted,
      version: outcome === 'installed' ? 1 : 0,
      user_removed: outcome === 'removed',
    });
    await reconcile();
    for (const id of [155, 1123]) {
      const copy = await registry.get(key(id));
      if (outcome === 'removed') expect(copy?.version).toBe(1);
      else expect(copy).toBeNull();
    }
    expect(await registry.get(key(1028))).not.toBeNull();
  },
);

test('honors explicit withdrawal of an interrupted install while a replacement is pending', async () => {
  const registry = createMemoryContentRegistry();
  await registry.upsert({
    ...emptyRow(key(1028), 'chapter_info'),
    next_retry_at: 100,
  });
  await registry.upsert({...emptyRow(key(155), 'chapter_info'), version: 1});
  const remove = jest.fn();
  const deps = {
    registry,
    now: () => 1,
    installers: {chapter_info: {remove}},
  } as unknown as EngineDeps;
  const catalog = manifest([777, 1028]);
  catalog.resources[0].status = 'withdrawn';
  await installChapterInfos(deps, ['ar'], catalog);
  expect(remove.mock.calls).toEqual([[key(777)]]);
  expect((await registry.get(key(155)))?.version).toBe(1);
});

test('installs before cleanup and continues past a failed deletion', async () => {
  const registry = createMemoryContentRegistry();
  await registry.upsert({...emptyRow(key(155), 'chapter_info'), version: 1});
  const events: string[] = [];
  const deps: EngineDeps = {
    registry,
    installers: {
      chapter_info: {
        kind: 'chapter_info',
        supportsSchemaVersion: () => true,
        async install(id) {
          events.push(`installed:${id}`);
          return undefined;
        },
        async remove(id) {
          events.push(`removed:${id}`);
          if (id === key(777)) throw new Error('locked');
        },
        onWithdrawn: jest.fn(),
      },
    },
    api: {
      fetchManifest: jest.fn(),
      getDownloadTicket: async url => ({
        url,
        version: 1,
        bytes: 1,
        sha256: 's',
        expires_at: 'x',
      }),
      fetchText: async url =>
        JSON.stringify({
          key: url,
          envelope: 1,
          version: 1,
          snapshot: {schema_version: 1},
        }),
    },
    now: () => 1,
    sha256: async () => 's',
    isOnWifi: async () => true,
    track: jest.fn(),
    notify: jest.fn(),
  };
  await expect(
    installChapterInfos(deps, ['ar'], manifest([1028, 58])),
  ).rejects.toThrow('locked');
  expect(events).toEqual([
    `installed:${key(1028)}`,
    `installed:${key(58)}`,
    `removed:${key(777)}`,
    `removed:${key(155)}`,
  ]);
  expect(await registry.get(key(155))).toBeNull();
});

test('changes nothing while the manifest is paused', async () => {
  const registry = createMemoryContentRegistry();
  await registry.upsert({...emptyRow(key(155), 'chapter_info'), version: 1});
  const installer = {remove: jest.fn()} as unknown as ContentInstaller;
  const deps = {
    registry,
    installers: {chapter_info: installer},
  } as unknown as EngineDeps;
  await installChapterInfos(deps, ['ar'], manifest([1028, 58], true));
  expect(installer.remove).not.toHaveBeenCalled();
});
