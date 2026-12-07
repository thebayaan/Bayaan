import {createMMKV} from 'react-native-mmkv';
import {mushafVerseMapService} from './MushafVerseMapService';
import {qfReadingSessionService} from '@/services/sync/qfReadingSessionService';
import {useQfSyncStore} from '@/store/qfSyncStore';

const mmkv = createMMKV({id: 'mushaf-session'});

function lastReadPageKey(accountId: string | null): string {
  return accountId ? `lastReadPage:qf:${accountId}` : 'lastReadPage';
}

// Signed out, the surah keeps the keys develop's builds wrote, so an upgrade
// keeps it. Signed in, it sits beside that account's page.
function lastReadSurahKeys(accountId: string | null): {
  surahId: string;
  surahPage: string;
} {
  return accountId
    ? {
        surahId: `${lastReadPageKey(accountId)}:surahId`,
        surahPage: `${lastReadPageKey(accountId)}:surahPage`,
      }
    : {surahId: 'lastReadSurahId', surahPage: 'lastReadSurahPage'};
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
  setLastReadPage: (p: number): void => {
    const accountId = useQfSyncStore.getState().activeAccountId;
    mmkv.set(lastReadPageKey(accountId), p);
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
  getLastReadPageUpdatedAt: (accountId: string): number | null =>
    mmkv.getNumber(lastReadPageUpdatedAtKey(accountId)) ?? null,
  setLastReadPageFromSync: (
    accountId: string,
    p: number,
    updatedAt?: number,
  ): void => {
    if (useQfSyncStore.getState().activeAccountId !== accountId) return;
    mmkv.set(lastReadPageKey(accountId), p);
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
   */
  getLastReadSurahId: (): number | null => {
    const accountId = useQfSyncStore.getState().activeAccountId;
    const keys = lastReadSurahKeys(accountId);
    return mmkv.getNumber(keys.surahPage) ===
      mmkv.getNumber(lastReadPageKey(accountId))
      ? (mmkv.getNumber(keys.surahId) ?? null)
      : null;
  },
  /**
   * Saves the last-read page with the surah the reader shows for it. The
   * surah is kept beside the page under the same per-account key, so a page
   * that arrives from another device (`setLastReadPageFromSync`) is never
   * paired with this device's surah.
   */
  setLastRead: (page: number, surahId: number): void => {
    mushafSessionStore.setLastReadPage(page);
    const keys = lastReadSurahKeys(useQfSyncStore.getState().activeAccountId);
    mmkv.set(keys.surahId, surahId);
    mmkv.set(keys.surahPage, page);
  },
  // @ai-end
  // @ai-start
  // The Continue Reading line the widgets last showed for a page. A snapshot
  // taken before the Mushaf data loads reads it back.
  getLastOpeningText: (page: number): string =>
    mmkv.getNumber('lastOpeningPage') === page
      ? (mmkv.getString('lastOpeningText') ?? '')
      : '',
  setLastOpeningText: (page: number, text: string): void => {
    mmkv.set('lastOpeningPage', page);
    mmkv.set('lastOpeningText', text);
  },
  // @ai-end
};
