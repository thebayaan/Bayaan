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
import {createMMKV} from 'react-native-mmkv';
import {mushafSessionStore} from '../MushafSessionStore';

// One store for each id, as on a device (the mock in test-utils/setupI18n.ts
// gives a new, empty store at each call), so a test can write what an older
// build saved into the session store's MMKV. A getter reads only its type.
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

const saved = createMMKV({id: 'mushaf-session'});

beforeEach(() => saved.clearAll());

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
