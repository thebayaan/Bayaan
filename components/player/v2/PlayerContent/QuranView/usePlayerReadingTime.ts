// @ai-generated
import {useSyncExternalStore} from 'react';
import {usePlayerFront, useQfContentTime} from '@/hooks/useQfContentTime';
import type {RowVisibilityStore} from '@/components/mushaf/reflectionsVisibility';
import {translationFields} from '@/services/analytics/qf/qfReaderDependencies';
import {verseKeysToRanges} from '@/services/analytics/qf/qfReadingTimer';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import type {RewayahId} from '@/services/rewayah/RewayahIdentity';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import type {EnhancedVerse} from '@/utils/enhancedVerseData';
import type {VerseUnitRow} from './verseUnitRows';

/**
 * Reading time on the full player's verse view (`quran_reading_time` with
 * `screen: player`): the verses on screen while the player is open and no
 * sheet covers it, as the reader's list view counts them. A rewayah track's
 * rows name the Hafs verses they hold.
 */
export function usePlayerReadingTime(options: {
  rows: RowVisibilityStore;
  listData: readonly EnhancedVerse[];
  unitRows: boolean;
  rewayah: RewayahId;
  showTranslation: boolean;
  showTransliteration: boolean;
}): void {
  const {rows, listData, unitRows, rewayah} = options;
  const visible = useSyncExternalStore(rows.subscribe, rows.visibleRowsKey);
  const mushafRenderer = useMushafSettingsStore(s => s.mushafRenderer);
  const showWBW = useMushafSettingsStore(s => s.showWBW);
  const showReflections = useMushafSettingsStore(
    s => s.showCommunityReflections,
  );
  const translationId = useMushafSettingsStore(s => s.selectedTranslationId);

  const shown = new Set(visible ? visible.split(',') : []);
  const hafsKeys: string[] = [];
  for (const row of listData) {
    if (!shown.has(row.verse_key)) continue;
    if (unitRows) {
      for (const part of (row as VerseUnitRow).parts) {
        if (!hafsKeys.includes(part.hafsKey)) hafsKeys.push(part.hafsKey);
      }
    } else {
      hafsKeys.push(row.verse_key);
    }
  }
  let page: number | undefined;
  try {
    // Analytics never breaks the player: no page, nothing counts.
    if (hafsKeys.length > 0)
      page = digitalKhattDataService.getPageForVerse(hafsKeys[0]);
  } catch {
    page = undefined;
  }

  useQfContentTime(
    page
      ? {
          name: 'quran_reading_time',
          props: {
            page_number: page,
            surah_number: Number(hafsKeys[0].split(':')[0]),
            ranges: verseKeysToRanges(hafsKeys),
            reading_mode: 'verse-by-verse',
            rewayah_id: rewayah,
            mushaf_renderer: mushafRenderer,
            // The verse list numbers pages by the Digital Khatt page map,
            // drawn from Quran Foundation Mushaf 1, as the reader's list.
            mushaf_id: 1,
            word_by_word: showWBW,
            transliteration: rewayah === 'hafs' && options.showTransliteration,
            inline_reflections: showReflections,
            screen: 'player',
            ...(options.showTranslation
              ? translationFields(translationId)
              : {}),
          },
        }
      : null,
    usePlayerFront(),
  );
}
