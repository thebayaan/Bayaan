// @ai-generated
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {
  crosswalkTranslationId,
  isQfTranslationId,
} from '@/services/translation/translationRemap';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {getEffectiveTranslationId} from '@/utils/translationLookup';
import type {QfReaderSettings, QfReadingTimerDeps} from './qfReadingTimer';

// Required on first use, not imported at the top: react-native-actions-sheet
// loads react-native-reanimated and the worklets native runtime, which the
// analytics layer must not pull in at module load (Jest suites that import
// appDependencies have no worklets runtime). `require` is module-cached.
function sheetStackSize(): number {
  try {
    const {getSheetStack} =
      require('react-native-actions-sheet') as typeof import('react-native-actions-sheet');
    return getSheetStack().length;
  } catch {
    return 0;
  }
}

export const readerDependencies: Omit<QfReadingTimerDeps, 'track'> = {
  isCovered: () =>
    sheetStackSize() > 0 || usePlayerStore.getState().sheetMode === 'full',
  getVerseKeysForPage: page =>
    mushafVerseMapService.getOrderedVerseKeysForPage(page),
  getSettings() {
    const settings = useMushafSettingsStore.getState();
    const list = settings.viewMode === 'list';
    const rewayah = digitalKhattDataService.initialized
      ? digitalKhattDataService.rewayah
      : settings.rewayah;
    // Every Digital Khatt font (dk_v1, dk_v2, dk_indopak) and every rewayah
    // is drawn on the page lines of Quran Foundation Mushaf 1. Only Mushaf
    // 1440 with Hafs text draws the 1441H print of Mushaf 19 (useDrawsQCF).
    // The list view numbers pages by the Digital Khatt page map.
    const print =
      !list && settings.mushafRenderer === 'qcf_v2' && rewayah === 'hafs';
    const props: QfReaderSettings = {
      reading_mode: list ? 'verse-by-verse' : 'arabic',
      rewayah_id: rewayah,
      mushaf_renderer: settings.mushafRenderer,
      mushaf_id: print ? 19 : 1,
      word_by_word: list && settings.showWBW,
      transliteration:
        list && rewayah === 'hafs' && settings.showTransliteration,
      inline_reflections: list && settings.showCommunityReflections,
    };
    if (!list || !settings.showTranslation) return props;

    const id = getEffectiveTranslationId(settings.selectedTranslationId);
    const mapped = isQfTranslationId(id) ? id : crosswalkTranslationId(id);
    return {
      ...props,
      bayaan_translation_id: id,
      ...(mapped ? {translations: [Number(mapped)]} : {}),
    };
  },
};
