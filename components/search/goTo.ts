// @ai-generated
import type {TFunction} from 'i18next';
import {localizeDigits} from '@/i18n/format';
import type {QuranReference} from '@/utils/search/references';

/** A typed reference the Search tab offers to open in the Mushaf. */
export type GoToRef = Exclude<
  QuranReference,
  {kind: 'surah'} | {kind: 'juz-list'}
>;

export interface GoToItem {
  key: string;
  ref: GoToRef;
}

/** "2:255", "2:255–257", "Page 42", "Juz 'Amma". */
export function goToRefLabel(
  ref: GoToRef,
  t: TFunction<['home', 'common', 'reader']>,
): string {
  switch (ref.kind) {
    case 'verse':
      return `${localizeDigits(ref.surah)}:${localizeDigits(ref.ayah)}`;
    case 'range': {
      const end =
        ref.startSurah === ref.endSurah
          ? localizeDigits(ref.endAyah)
          : `${localizeDigits(ref.endSurah)}:${localizeDigits(ref.endAyah)}`;
      return `${localizeDigits(ref.startSurah)}:${localizeDigits(
        ref.startAyah,
      )}–${end}`;
    }
    case 'page':
      return t('common:labels.pageNumber', {number: ref.page});
    case 'juz':
      if (ref.juz === 30) return t('reader:search.juzAmma');
      if (ref.juz === 29) return t('reader:search.juzTabarak');
      return t('common:labels.juzNumber', {number: ref.juz});
  }
}
