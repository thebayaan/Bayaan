// @ai-generated
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {
  crosswalkTranslationId,
  isQfTranslationId,
} from '@/services/translation/translationRemap';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {getEffectiveTranslationId} from '@/utils/translationLookup';
import {fullPlayerOpen, sheetStackIds} from './qfFront';
import type {QfReaderSettings, QfReadingTimerDeps} from './qfReadingTimer';

export const readerDependencies: Omit<QfReadingTimerDeps, 'track'> = {
  isCovered: () => sheetStackIds().length > 0 || fullPlayerOpen(),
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
      screen: 'mushaf',
    };
    if (!list || !settings.showTranslation) return props;
    return {...props, ...translationFields(settings.selectedTranslationId)};
  },
};

interface QfTranslationFields {
  bayaan_translation_id: string;
  translations?: number[];
}

/**
 * The translation shown: Bayaan's ID always, and its Quran Foundation ID
 * when the crosswalk has one (or the ID already is one).
 */
export function translationFields(
  selectedTranslationId: string,
): QfTranslationFields {
  return translationActionFields(
    getEffectiveTranslationId(selectedTranslationId),
  );
}

// @ai-start
/**
 * The translation an action names (selected, downloaded, deleted), as is:
 * not the edition shown, which is the default one until a download's text
 * has loaded.
 */
export function translationActionFields(id: string): QfTranslationFields {
  const mapped = isQfTranslationId(id) ? id : crosswalkTranslationId(id);
  return {
    bayaan_translation_id: id,
    ...(mapped ? {translations: [Number(mapped)]} : {}),
  };
}
// @ai-end
