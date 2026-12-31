import {createMMKV} from 'react-native-mmkv';
import {mushafVerseMapService} from './MushafVerseMapService';
import {qfReadingSessionService} from '@/services/sync/qfReadingSessionService';
import {useQfSyncStore} from '@/store/qfSyncStore';
import type {PageEdition} from './mushafLineLayout'; // @ai

const mmkv = createMMKV({id: 'mushaf-session'});

// @ai-start
// A saved page's edition (mushafLineLayout.ts): 'indopak', or 'madani' for
// anything else. Builds from before page editions saved none, and their
// pages are Madani pages.
const editionAt = (key: string): PageEdition =>
  mmkv.getString(key) === 'indopak' ? 'indopak' : 'madani';
// @ai-end

function lastReadPageKey(accountId: string | null): string {
  return accountId ? `lastReadPage:qf:${accountId}` : 'lastReadPage';
}

function lastReadEditionKey(accountId: string | null): string {
  return accountId ? `${lastReadPageKey(accountId)}:edition` : 'lastReadEdition';
}

// Signed out, the surah keeps the keys develop's builds wrote, so an upgrade
// keeps it. Signed in, it sits beside that account's page.
function lastReadSurahKeys(accountId: string | null): {
  surahId: string;
  surahPage: string;
  surahEdition: string;
} {
  return accountId
    ? {
        surahId: `${lastReadPageKey(accountId)}:surahId`,
        surahPage: `${lastReadPageKey(accountId)}:surahPage`,
        surahEdition: `${lastReadPageKey(accountId)}:surahEdition`,
      }
    : {
        surahId: 'lastReadSurahId',
        surahPage: 'lastReadSurahPage',
        surahEdition: 'lastReadSurahEdition',
      };
}

function lastReadPageUpdatedAtKey(accountId: string): string {
  return `${lastReadPageKey(accountId)}:updatedAt`;
}

export const mushafSessionStore = {
  getLastScreenWasMushaf: (): boolean =>
    mmkv.getBoolean('lastScreenWasMushaf') ?? false,
  setLastScreenWasMushaf: (v: boolean): void =>
    mmkv.set('lastScreenWasMushaf', v),
  getLastReadPage: (): number | null =>
    mmkv.getNumber(
      lastReadPageKey(useQfSyncStore.getState().activeAccountId),
    ) ?? null,
  // @ai-start
  /** The edition of the last-read page: an IndoPak page and a Madani page
   *  can have the same number. */
  getLastReadEdition: (): PageEdition =>
    editionAt(lastReadEditionKey(useQfSyncStore.getState().activeAccountId)),
  /** Saves the last-read page and its edition. The edition is always written,
   *  so a Madani page never keeps an IndoPak page's edition. */
  setLastReadPage: (p: number, edition: PageEdition = 'madani'): void => {
    const accountId = useQfSyncStore.getState().activeAccountId;
    mmkv.set(lastReadPageKey(accountId), p);
    mmkv.set(lastReadEditionKey(accountId), edition);
    if (!accountId) return;
    const updatedAt = Math.max(
      Date.now(),
      (mmkv.getNumber(lastReadPageUpdatedAtKey(accountId)) ?? 0) + 1,
    );
    mmkv.set(lastReadPageUpdatedAtKey(accountId), updatedAt);
    let firstVisibleVerse: string | undefined;
    try {
      firstVisibleVerse =
        mushafVerseMapService.getOrderedVerseKeysForPage(p)[0];
    } catch {
      // The synchronous MMKV resume cache remains available while data loads.
    }
    qfReadingSessionService.recordPageIntent(firstVisibleVerse, updatedAt);
  },
  // @ai-end
  getLastReadPageUpdatedAt: (accountId: string): number | null =>
    mmkv.getNumber(lastReadPageUpdatedAtKey(accountId)) ?? null,
  setLastReadPageFromSync: (
    accountId: string,
    p: number,
    updatedAt?: number,
    edition: PageEdition = 'madani',
  ): void => {
    if (useQfSyncStore.getState().activeAccountId !== accountId) return;
    mmkv.set(lastReadPageKey(accountId), p);
    mmkv.set(lastReadEditionKey(accountId), edition);
    if (updatedAt !== undefined) {
      mmkv.set(lastReadPageUpdatedAtKey(accountId), updatedAt);
    }
  },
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
  getLastReadSurahId: (edition: PageEdition = 'madani'): number | null => {
    const accountId = useQfSyncStore.getState().activeAccountId;
    const keys = lastReadSurahKeys(accountId);
    const pageEditionKey = lastReadEditionKey(accountId);
    return mmkv.getNumber(keys.surahPage) ===
      mmkv.getNumber(lastReadPageKey(accountId)) &&
      editionAt(keys.surahEdition) === editionAt(pageEditionKey) &&
      editionAt(pageEditionKey) === edition
      ? (mmkv.getNumber(keys.surahId) ?? null)
      : null;
  },
  /**
   * Saves the last-read page and its edition with the surah the reader shows
   * for it. The surah is kept beside the page under the same per-account key,
   * so a page that arrives from another device (`setLastReadPageFromSync`) is
   * never paired with this device's surah.
   */
  setLastRead: (
    page: number,
    surahId: number,
    edition: PageEdition = 'madani',
  ): void => {
    mushafSessionStore.setLastReadPage(page, edition);
    const keys = lastReadSurahKeys(useQfSyncStore.getState().activeAccountId);
    mmkv.set(keys.surahId, surahId);
    mmkv.set(keys.surahPage, page);
    mmkv.set(keys.surahEdition, edition);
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
