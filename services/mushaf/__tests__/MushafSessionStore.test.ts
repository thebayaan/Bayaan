// @ai-generated
/**
 * Last-read is a page and the surah the reader's header named on it.
 * "Continue reading" names that surah; the page alone names the wrong one
 * for every surah that starts on a page shared with the surah before.
 *
 * A page number names a page of one edition (mushafLineLayout.ts), so the
 * last-read page, its surah and the widgets' opening line are saved with the
 * edition of their page. What an older build saved has no edition, and its
 * pages are Madani pages.
 */
jest.mock('react-native-mmkv', () => {
  const stores = new Map<string, Map<string, unknown>>();
  return {
    createMMKV: ({id}: {id: string}) => {
      if (!stores.has(id)) stores.set(id, new Map());
      const data = stores.get(id) as Map<string, unknown>;
      const read = (key: string, type: string) =>
        typeof data.get(key) === type ? data.get(key) : undefined;
      return {
        getString: (key: string) => read(key, 'string'),
        getNumber: (key: string) => read(key, 'number'),
        getBoolean: (key: string) => read(key, 'boolean'),
        set: (key: string, value: unknown) => data.set(key, value),
        clearAll: () => data.clear(),
      };
    },
  };
});

jest.mock('@/services/sync/qfReadingSessionService', () => ({
  qfReadingSessionService: {
    recordPageIntent: jest.fn(),
    recordVisibleVerse: jest.fn(),
  },
}));

jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: (page: number) => {
      if (page === 77) throw new Error('verse map unavailable');
      return page === 42 ? ['2:255'] : ['18:10'];
    },
  },
}));

import {createMMKV} from 'react-native-mmkv';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {MushafSyncedReadingService} from '@/services/mushaf/MushafSyncedReadingService';
import {useQfSyncStore} from '@/store/qfSyncStore';

const saved = createMMKV({id: 'mushaf-session'});

const mockRecordVisibleVerse = jest.mocked(
  require('@/services/sync/qfReadingSessionService').qfReadingSessionService
    .recordVisibleVerse,
);
const mockRecordPageIntent = jest.mocked(
  require('@/services/sync/qfReadingSessionService').qfReadingSessionService
    .recordPageIntent,
);

beforeEach(() => {
  saved.clearAll();
  mockRecordVisibleVerse.mockClear();
  mockRecordPageIntent.mockClear();
  useQfSyncStore.getState().resetForTesting();
});

it('prevents logout and account switches from leaking another scope while preserving the legacy guest page', () => {
  mushafSessionStore.setLastReadPage(7);

  useQfSyncStore.setState({activeAccountId: 'account-a'});
  mushafSessionStore.setLastReadPageFromSync('account-a', 42);

  useQfSyncStore.setState({activeAccountId: 'account-b'});
  expect(mushafSessionStore.getLastReadPage()).toBeNull();
  mushafSessionStore.setLastReadPageFromSync('account-b', 99);

  useQfSyncStore.setState({activeAccountId: 'account-a'});
  expect(mushafSessionStore.getLastReadPage()).toBe(42);
  useQfSyncStore.setState({activeAccountId: null});
  expect(mushafSessionStore.getLastReadPage()).toBe(7);
  useQfSyncStore.setState({activeAccountId: 'account-b'});
  expect(mushafSessionStore.getLastReadPage()).toBe(99);
});

it('prevents synced progress from recording a reading session or requesting an upload', () => {
  useQfSyncStore.setState({activeAccountId: 'account-a'});
  const syncRequestId = useQfSyncStore.getState().syncRequestId;

  mushafSessionStore.setLastReadPageFromSync('account-a', 42);

  expect(mushafSessionStore.getLastReadPage()).toBe(42);
  expect(mockRecordVisibleVerse).not.toHaveBeenCalled();
  expect(useQfSyncStore.getState().syncRequestId).toBe(syncRequestId);
});

it('keeps local page events immediate and enqueues only for the active authenticated account', () => {
  mushafSessionStore.setLastReadPage(7);
  expect(mockRecordPageIntent).not.toHaveBeenCalled();

  useQfSyncStore.setState({activeAccountId: 'account-a'});
  mushafSessionStore.setLastReadPage(42);

  expect(mushafSessionStore.getLastReadPage()).toBe(42);
  expect(mockRecordPageIntent).toHaveBeenCalledTimes(1);
  expect(mockRecordPageIntent).toHaveBeenCalledWith(
    '2:255',
    expect.any(Number),
  );
});

it('keeps a cache-only local page through a later stale sync after in-memory intent state is reconstructed', async () => {
  let localIntentRevision = 0;
  mockRecordPageIntent.mockImplementation(() => {
    localIntentRevision += 1;
  });
  useQfSyncStore.setState({activeAccountId: 'account-a'});
  mushafSessionStore.setLastReadPageFromSync('account-a', 42);
  mushafSessionStore.setLastReadPage(77);

  // A cold process loses the in-memory revision, while MMKV persists.
  localIntentRevision = 0;
  const reconstructedService = new MushafSyncedReadingService({
    database: {
      getLatestReadingLocation: async () => ({
        id: 'older-canonical-reading',
        ownerScope: 'qf:account-a',
        verseKey: '2:255',
        surahNumber: 2,
        ayahNumber: 255,
        lastReadAt: 1_000,
        createdAt: 1_000,
        updatedAt: 1_000,
      }),
    },
    resolveVersePage: async () => 42,
    getLocalIntentRevision: () => localIntentRevision,
  });

  await reconstructedService.applyCanonicalForAccount('account-a', 0);

  expect(mushafSessionStore.getLastReadPage()).toBe(77);
});

it('persists canonical last-read time through the default sync cache boundary', async () => {
  useQfSyncStore.setState({activeAccountId: 'account-a'});
  const service = new MushafSyncedReadingService({
    database: {
      getLatestReadingLocation: async () => ({
        id: 'newer-canonical-reading',
        ownerScope: 'qf:account-a',
        verseKey: '18:10',
        surahNumber: 18,
        ayahNumber: 10,
        lastReadAt: 5_000,
        createdAt: 5_000,
        updatedAt: 5_000,
      }),
    },
    resolveVersePage: async () => 293,
    getLocalIntentRevision: () => 0,
  });

  await service.applyCanonicalForAccount('account-a', 0);

  expect(mushafSessionStore.getLastReadPage()).toBe(293);
  expect(mushafSessionStore.getLastReadPageUpdatedAt('account-a')).toBe(5_000);
});
describe('mushafSessionStore last-read', () => {
  it('has no surah for a page saved alone (installs from before it was saved)', () => {
    mushafSessionStore.setLastReadPage(440);
    expect(mushafSessionStore.getLastReadPage()).toBe(440);
    expect(mushafSessionStore.getLastReadSurahId()).toBeNull();
  });

  it('returns the surah saved with the page', () => {
    mushafSessionStore.setLastRead(440, 36);
    expect(mushafSessionStore.getLastReadPage()).toBe(440);
    expect(mushafSessionStore.getLastReadSurahId()).toBe(36);
  });

  it('follows the latest save', () => {
    mushafSessionStore.setLastRead(440, 36);
    mushafSessionStore.setLastRead(604, 112);
    expect(mushafSessionStore.getLastReadPage()).toBe(604);
    expect(mushafSessionStore.getLastReadSurahId()).toBe(112);
  });

  it('never pairs a page saved alone with an earlier page surah', () => {
    mushafSessionStore.setLastRead(440, 36);
    mushafSessionStore.setLastReadPage(30);
    expect(mushafSessionStore.getLastReadPage()).toBe(30);
    expect(mushafSessionStore.getLastReadSurahId()).toBeNull();
  });

  it('never pairs a page from another device with this device surah', () => {
    useQfSyncStore.setState({activeAccountId: 'account-a'});
    mushafSessionStore.setLastRead(440, 36);
    mushafSessionStore.setLastReadPageFromSync('account-a', 30);
    expect(mushafSessionStore.getLastReadPage()).toBe(30);
    expect(mushafSessionStore.getLastReadSurahId()).toBeNull();
  });

  it('keeps each account surah apart from the signed-out one', () => {
    mushafSessionStore.setLastRead(440, 36);
    useQfSyncStore.setState({activeAccountId: 'account-a'});
    mushafSessionStore.setLastRead(604, 112);
    expect(mushafSessionStore.getLastReadSurahId()).toBe(112);
    useQfSyncStore.setState({activeAccountId: null});
    expect(mushafSessionStore.getLastReadPage()).toBe(440);
    expect(mushafSessionStore.getLastReadSurahId()).toBe(36);
  });
});

describe('mushafSessionStore page editions', () => {
  it('reads what an older build saved, with no edition, as a Madani page', () => {
    saved.set('lastReadPage', 440);
    saved.set('lastReadSurahId', 36);
    saved.set('lastReadSurahPage', 440);
    saved.set('lastOpeningPage', 440);
    saved.set('lastOpeningText', 'x');
    expect(mushafSessionStore.getLastReadPage()).toBe(440);
    expect(mushafSessionStore.getLastReadEdition()).toBe('madani');
    expect(mushafSessionStore.getLastReadSurahId()).toBe(36);
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBeNull();
    expect(mushafSessionStore.getLastOpeningText(440)).toBe('x');
    expect(mushafSessionStore.getLastOpeningText(440, 'indopak')).toBe('');
    expect(mushafSessionStore.getLastOpeningEdition()).toBe('madani');
  });

  it('reads an edition it does not know as Madani', () => {
    // Only 'indopak' names IndoPak. Any other string reads as Madani, as a
    // missing edition does.
    saved.set('lastReadPage', 30);
    saved.set('lastReadEdition', 'IndoPak');
    saved.set('lastReadSurahId', 2);
    saved.set('lastReadSurahPage', 30);
    saved.set('lastReadSurahEdition', 'IndoPak');
    saved.set('lastOpeningPage', 30);
    saved.set('lastOpeningEdition', 'IndoPak');
    saved.set('lastOpeningText', 'x');
    expect(mushafSessionStore.getLastReadEdition()).toBe('madani');
    expect(mushafSessionStore.getLastReadSurahId()).toBe(2);
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBeNull();
    expect(mushafSessionStore.getLastOpeningText(30)).toBe('x');
    expect(mushafSessionStore.getLastOpeningText(30, 'indopak')).toBe('');
    expect(mushafSessionStore.getLastOpeningEdition()).toBe('madani');
  });

  it('never pairs a surah with the same page number in the other edition', () => {
    mushafSessionStore.setLastRead(23, 2, 'madani');
    mushafSessionStore.setLastReadPage(23, 'indopak');
    expect(mushafSessionStore.getLastReadPage()).toBe(23);
    expect(mushafSessionStore.getLastReadEdition()).toBe('indopak');
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBeNull();
    expect(mushafSessionStore.getLastReadSurahId('madani')).toBeNull();
  });

  it("never pairs an older build's surah with an IndoPak page of the same number", () => {
    // Ya-Sin on Madani page 440, as an older build saved it: no edition.
    saved.set('lastReadPage', 440);
    saved.set('lastReadSurahId', 36);
    saved.set('lastReadSurahPage', 440);
    // Then IndoPak page 440, saved alone (the reader saves a page alone
    // until it knows the page's surah).
    mushafSessionStore.setLastReadPage(440, 'indopak');
    expect(mushafSessionStore.getLastReadEdition()).toBe('indopak');
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBeNull();
    expect(mushafSessionStore.getLastReadSurahId('madani')).toBeNull();
  });

  it('returns the surah of an IndoPak page for IndoPak only', () => {
    mushafSessionStore.setLastRead(609, 112, 'indopak');
    expect(mushafSessionStore.getLastReadPage()).toBe(609);
    expect(mushafSessionStore.getLastReadEdition()).toBe('indopak');
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBe(112);
    expect(mushafSessionStore.getLastReadSurahId()).toBeNull();
  });

  it('saves the edition with every page, so a Madani page is never read as IndoPak', () => {
    mushafSessionStore.setLastRead(609, 112, 'indopak');
    mushafSessionStore.setLastReadPage(30);
    expect(mushafSessionStore.getLastReadEdition()).toBe('madani');
    mushafSessionStore.setLastRead(609, 112, 'indopak');
    mushafSessionStore.setLastRead(440, 36);
    expect(mushafSessionStore.getLastReadEdition()).toBe('madani');
    expect(mushafSessionStore.getLastReadSurahId()).toBe(36);
    expect(mushafSessionStore.getLastReadSurahId('indopak')).toBeNull();
  });

  it('returns the opening line only for the page and edition it was saved for', () => {
    mushafSessionStore.setLastOpeningText(609, 'x', 'indopak');
    expect(mushafSessionStore.getLastOpeningText(609, 'indopak')).toBe('x');
    expect(mushafSessionStore.getLastOpeningText(609)).toBe('');
    expect(mushafSessionStore.getLastOpeningText(609, 'madani')).toBe('');
    mushafSessionStore.setLastOpeningText(609, 'y');
    expect(mushafSessionStore.getLastOpeningText(609)).toBe('y');
    expect(mushafSessionStore.getLastOpeningText(609, 'indopak')).toBe('');
  });

  it('names the edition of the page the kept line was shown on', () => {
    // No line kept yet: no edition to name.
    expect(mushafSessionStore.getLastOpeningEdition()).toBeNull();
    mushafSessionStore.setLastOpeningText(609, 'x', 'indopak');
    expect(mushafSessionStore.getLastOpeningEdition()).toBe('indopak');
    mushafSessionStore.setLastOpeningText(603, 'y');
    expect(mushafSessionStore.getLastOpeningEdition()).toBe('madani');
  });
});
