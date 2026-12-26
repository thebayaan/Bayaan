// @ai-generated
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';

export function surahName(surah: number): string {
  const data = SURAHS[surah - 1];
  return data ? getSurahDisplayName(data) : localizeDigits(surah);
}

/** "Al-Mulk 1" style reference for a verse key. */
export function verseLabel(verseKey: string): string {
  const [surah, ayah] = verseKey.split(':').map(Number);
  return `${surahName(surah)} ${localizeDigits(ayah)}`;
}
