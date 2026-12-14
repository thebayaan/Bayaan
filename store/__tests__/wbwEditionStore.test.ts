// @ai-generated
/**
 * Reads of the installed editions can finish out of order: only the newest
 * one is kept, so an older, slower read never hides an edition just
 * installed for the picker.
 */
const mockInstallContent = jest.fn<Promise<void>, [string]>();
const mockOffered: {current: unknown[] | null} = {current: null};
jest.mock('@/services/content/contentSync', () => ({
  getOfferedContent: jest.fn(async () => mockOffered.current),
  installContent: (key: string) => mockInstallContent(key),
  isEngineManagingWordByWord: () => true,
}));
type Edition = {key: string; name: string; language: string};
const mockReads: Array<(editions: Edition[]) => void> = [];
jest.mock('@/services/wbw/WbwContentDbService', () => ({
  wbwContentDbService: {
    getEditions: () =>
      new Promise<Edition[]>(resolve => {
        mockReads.push(resolve);
      }),
  },
}));

import {useWbwEditionStore} from '../wbwEditionStore';
import {notifyManifestLoaded} from '@/services/content/manifestEvents';

const ALBANIAN: Edition = {
  key: 'qf:word_by_word_translations:1011',
  name: 'albanian wbw translation',
  language: 'Albanian',
};

async function flush(): Promise<void> {
  for (let i = 0; i < 5; i++) await Promise.resolve();
}

beforeEach(() => {
  mockReads.length = 0;
  mockOffered.current = null;
  mockInstallContent.mockReset().mockResolvedValue(undefined);
  useWbwEditionStore.setState({installed: [], installingId: null});
});

it('keeps the newest of two loads when the older finishes last', async () => {
  const store = useWbwEditionStore.getState();
  const older = store.load();
  const newer = store.load();
  await flush();
  expect(mockReads).toHaveLength(2);
  mockReads[1]([ALBANIAN]);
  await newer;
  mockReads[0]([]);
  await older;
  expect(useWbwEditionStore.getState().installed.map(e => e.id)).toEqual([
    '1011',
  ]);
});

it('a load started before a pick does not undo the picked install', async () => {
  const store = useWbwEditionStore.getState();
  const stale = store.load();
  await flush();
  const choosing = store.choose('1011');
  await flush();
  expect(mockInstallContent).toHaveBeenCalledWith(ALBANIAN.key);
  expect(mockReads).toHaveLength(2);
  mockReads[1]([ALBANIAN]);
  await choosing;
  mockReads[0]([]);
  await stale;
  expect(useWbwEditionStore.getState().installed.map(e => e.id)).toEqual([
    '1011',
  ]);
});

it('relists the offered languages after each manifest check', async () => {
  useWbwEditionStore.setState({offered: null});
  mockOffered.current = [
    {
      key: ALBANIAN.key,
      id: '1011',
      meta: {name: ALBANIAN.name, language: 'albanian'},
      bytes: 72_772,
    },
  ];
  notifyManifestLoaded();
  await flush();
  expect(mockReads).toHaveLength(1);
  mockReads[0]([]);
  await flush();
  expect(useWbwEditionStore.getState().offered).toEqual(mockOffered.current);
});
