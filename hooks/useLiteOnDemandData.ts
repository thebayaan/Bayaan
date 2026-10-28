// @ai Qariah (Lite mode, step 1) — the Mushaf data loads when a screen needs it.
//
// In Lite mode the boot does not load the Mushaf data (about 7 s of JS work on
// a Samsung A10s). This hook starts the load when a screen that reads it
// opens. Outside Lite mode it does nothing; the boot loads the data after the
// splash (services/qariahBoot.ts). Tajweed loads on demand on every phone
// (hooks/useTajweedOnDemand.ts).
// The full player starts the Mushaf load from its "Show text" button
// (components/lite/LitePlayerTextCard.tsx).
import {useEffect} from 'react';
import {useSegments} from 'expo-router';
import {isLiteMode} from '@/services/lite/liteMode';
import {startMushafDataLoad} from '@/services/lite/startMushafDataLoad';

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
}
