import {installChapterInfos} from '../autoInstall';
import {chapterInstallKeys} from '../chapterInfo';
import {createMemoryContentRegistry, emptyRow} from '../contentRegistry';
import type {EngineDeps} from '../contentEngine';
import type {ContentInstaller, Manifest} from '@/types/content';

const key = (id: number) => `qf:chapter_infos:${id}`;

function manifest(ids: number[], paused = false): Manifest {
  return {
    format: 1,
    generated_at: 'x',
    paused,
    resources: ids.map(id => ({
      key: key(id),
      kind: 'chapter_info' as const,
      source: 'qf',
      version: 1,
      status: 'active' as const,
      upstream_schema_version: 1,
      bytes: 1000,
      sha256: 's',
      meta: {name: `#${id}`},
    })),
  };
}

test('installs only the first offered edition of the language, plus English 58', () => {
  const offered = (ids: number[]) => (k: string) => ids.map(key).includes(k);
  expect(chapterInstallKeys('ar', offered([1028, 1123, 58]))).toEqual([
    key(1028),
    key(58),
  ]);
  expect(chapterInstallKeys('ar', offered([1123, 58]))).toEqual([
    key(1123),
    key(58),
  ]);
  expect(chapterInstallKeys('en', offered([58]))).toEqual([key(58)]);
  expect(chapterInstallKeys('fr', offered([58]))).toEqual([key(58)]);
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

  await installChapterInfos(deps, 'ar', manifest([1028, 1123, 155, 58]));
  // Arabic wants 1028 and 58 (both installed already): staging's 1123 and the
  // earlier Italian 155 go.
  expect(installer.remove.mock.calls.map(call => call[0])).toEqual([
    key(155),
    key(1123),
  ]);
  expect(await registry.get(key(155))).toBeNull();
  expect(await registry.get(key(58))).not.toBeNull();
  expect(await registry.get('qf:tafsirs:169')).not.toBeNull();
});

test('changes nothing while the manifest is paused', async () => {
  const registry = createMemoryContentRegistry();
  await registry.upsert({...emptyRow(key(155), 'chapter_info'), version: 1});
  const installer = {remove: jest.fn()} as unknown as ContentInstaller;
  const deps = {
    registry,
    installers: {chapter_info: installer},
  } as unknown as EngineDeps;
  await installChapterInfos(deps, 'ar', manifest([1028, 58], true));
  expect(installer.remove).not.toHaveBeenCalled();
});
