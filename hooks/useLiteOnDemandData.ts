// @ai Qariah (Lite mode, step 1) — heavy data loads when a screen needs it.
//
// In Lite mode the boot loads neither the Mushaf data (about 7 s of JS work
// on a Samsung A10s) nor the tajweed data (3.4 s). This hook starts each load
// when it is needed: the Mushaf data when a screen that reads it opens, the
// tajweed data when the reader turns tajweed on. Outside Lite mode it does
// nothing; the boot loads both (services/qariahBoot.ts, app/_layout.tsx).
// The full player starts the Mushaf load from its "Show text" button
// (components/lite/LitePlayerTextCard.tsx).
import {useEffect} from 'react';
import {useSegments} from 'expo-router';
import {isLiteMode} from '@/services/lite/liteMode';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {startMushafDataLoad} from '@/services/lite/startMushafDataLoad';

// Required when the load starts, not at import (an 8.7 MB JSON).
function startTajweedLoad(): void {
  const {preloadTajweedData} =
    require('@/utils/tajweedLoader') as typeof import('@/utils/tajweedLoader');
  preloadTajweedData();
}

/** Route segments whose screens read the Mushaf data. */
const MUSHAF_SEGMENTS: ReadonlySet<string> = new Set([
  '(b.surahs)', // the Mushaf tab
  'mushaf', // the reader
  'quran', // quran/[surah] links
  'bookmarks', // opens the reader at a saved page
  'mushaf-settings',
  'reading-theme',
]);

export function needsMushafData(segments: readonly string[]): boolean {
  return segments.some(segment => MUSHAF_SEGMENTS.has(segment));
}

export function useLiteOnDemandData(): void {
  const lite = isLiteMode();
  const segments = useSegments();
  const wantsMushaf = lite && needsMushafData(segments);
  useEffect(() => {
    if (wantsMushaf) startMushafDataLoad();
  }, [wantsMushaf]);

  const showTajweed = useMushafSettingsStore(s => s.showTajweed);
  useEffect(() => {
    if (!lite || !showTajweed) return;
    const {indexedTajweedData, isLoading} = useTajweedStore.getState();
    if (indexedTajweedData || isLoading) return;
    // A timer, not runAfterInteractions: React Native 0.86 runs that at once.
    const timer = setTimeout(startTajweedLoad, 0);
    return () => clearTimeout(timer);
  }, [lite, showTajweed]);
}
