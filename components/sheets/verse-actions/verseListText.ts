// @ai-generated
/**
 * The verse text of the verse sheet's lists of verses: when it can be drawn,
 * and where a verse opens when it cannot.
 */
import {useMemo, useSyncExternalStore} from 'react';
import {isRewayahTextLoaded} from '@/components/share/rewayahVerseText';
import {useRewayahVerseTexts} from '@/components/share/useRewayahVerseTexts';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {buildMushafLayout} from '@/services/mushaf/mushafLayout';
import type {RewayahId} from '@/store/mushafSettingsStore';

export interface VerseListText {
  status: 'ready' | 'loading' | 'failed';
  /** Loads the text again after it failed. */
  retry: () => void;
}

/**
 * Loads the words of `rewayah` for a list that `verseKey` was asked for, and
 * is ready only with those words. `useRewayahVerseTexts` is ready without them
 * too, with the bundled Hafs text, when the words of Hafs could not be loaded.
 * The mushaf fonts these lists draw with have no glyph for some signs of that
 * text (the open tanween), so a list must show no text then.
 */
export function useVerseListText(
  verseKey: string,
  rewayah: RewayahId,
): VerseListText {
  // Words load per rewayah, so one verse is enough to track them.
  const keys = useMemo(() => [verseKey], [verseKey]);
  const {status, retry} = useRewayahVerseTexts(keys, rewayah);
  const loaded = useSyncExternalStore(
    digitalKhattDataService.subscribeCacheChanges,
    () => isRewayahTextLoaded(rewayah),
  );
  if (loaded) return {status: 'ready', retry};
  return {status: status === 'loading' ? 'loading' : 'failed', retry};
}

/**
 * The page a verse (a Hafs key) opens on. The data service knows no page while
 * the mushaf's own words are not loaded, but a verse without its text must
 * still open: the layout is the same without them, and the reader then shows
 * its own error, with a retry, over that page.
 */
export function pageOfVerse(verseKey: string): number | undefined {
  return (
    digitalKhattDataService.getPageForVerse(verseKey) ??
    buildMushafLayout().verseToPage.get(verseKey)
  );
}
