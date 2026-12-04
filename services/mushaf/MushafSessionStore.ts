import {createMMKV} from 'react-native-mmkv';
import type {PageEdition} from './mushafLineLayout'; // @ai

const mmkv = createMMKV({id: 'mushaf-session'});

// @ai-start
// A saved page's edition (mushafLineLayout.ts): 'indopak', or 'madani' for
// anything else. Builds from before page editions saved none, and their
// pages are Madani pages.
const editionAt = (key: string): PageEdition =>
  mmkv.getString(key) === 'indopak' ? 'indopak' : 'madani';
// @ai-end

export const mushafSessionStore = {
  getLastScreenWasMushaf: (): boolean =>
    mmkv.getBoolean('lastScreenWasMushaf') ?? false,
  setLastScreenWasMushaf: (v: boolean): void =>
    mmkv.set('lastScreenWasMushaf', v),
  getLastReadPage: (): number | null => mmkv.getNumber('lastReadPage') ?? null,
  // @ai-start
  /** The edition of the last-read page: an IndoPak page and a Madani page
   *  can have the same number. */
  getLastReadEdition: (): PageEdition => editionAt('lastReadEdition'),
  /** Saves the last-read page and its edition. The edition is always written,
   *  so a Madani page never keeps an IndoPak page's edition. */
  setLastReadPage: (p: number, edition: PageEdition = 'madani'): void => {
    mmkv.set('lastReadPage', p);
    mmkv.set('lastReadEdition', edition);
  },
  // @ai-end
  // @ai-start
  /**
   * The surah the reader's header named on the last-read page, or null.
   *
   * A page alone cannot name it: 58 surahs start on a page that also ends
   * the surah before, and a few pages start three. "Continue reading" used
   * to guess from the page and named the previous surah (open Ya-Sin, go
   * back: "Continue reading: Fatir").
   *
   * The surah is saved with the page it was shown on and returned only for
   * that page, so a page saved alone (an install from before this was
   * saved, or `setLastReadPage`) is never paired with another page's surah.
   * The page's edition is saved with it too, and the surah is returned only
   * when the last-read page is of that edition and so is `edition`: the same
   * number names another page in the other edition.
   */
  getLastReadSurahId: (edition: PageEdition = 'madani'): number | null =>
    mmkv.getNumber('lastReadSurahPage') === mmkv.getNumber('lastReadPage') &&
    editionAt('lastReadSurahEdition') === editionAt('lastReadEdition') &&
    editionAt('lastReadEdition') === edition
      ? (mmkv.getNumber('lastReadSurahId') ?? null)
      : null,
  /** Saves the last-read page and its edition with the surah the reader
   *  shows for it. */
  setLastRead: (
    page: number,
    surahId: number,
    edition: PageEdition = 'madani',
  ): void => {
    mmkv.set('lastReadPage', page);
    mmkv.set('lastReadEdition', edition);
    mmkv.set('lastReadSurahId', surahId);
    mmkv.set('lastReadSurahPage', page);
    mmkv.set('lastReadSurahEdition', edition);
  },
  // @ai-end
  // @ai-start
  // The Continue Reading line the widgets last showed for a page of an
  // edition. A snapshot taken before the Mushaf data loads reads it back.
  getLastOpeningText: (
    page: number,
    edition: PageEdition = 'madani',
  ): string =>
    mmkv.getNumber('lastOpeningPage') === page &&
    editionAt('lastOpeningEdition') === edition
      ? (mmkv.getString('lastOpeningText') ?? '')
      : '',
  setLastOpeningText: (
    page: number,
    text: string,
    edition: PageEdition = 'madani',
  ): void => {
    mmkv.set('lastOpeningPage', page);
    mmkv.set('lastOpeningEdition', edition);
    mmkv.set('lastOpeningText', text);
  },
  // @ai-end
  // @ai-start
  /** The edition of the page the kept line was shown on, or null when no
   *  line is kept. A line an older build kept has no edition: Madani. */
  getLastOpeningEdition: (): PageEdition | null =>
    mmkv.getNumber('lastOpeningPage') === undefined
      ? null
      : editionAt('lastOpeningEdition'),
  // @ai-end
};
