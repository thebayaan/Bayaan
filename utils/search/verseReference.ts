// @ai-generated
import {SURAHS} from '@/data/surahData';
import {normalizeSearchText} from '@/utils/search/normalize';

/** A surah and ayah typed as a reference, such as "2:255". */
export interface VerseReference {
  surah: number;
  ayah: number;
}

/**
 * A complete verse reference typed in a search field: "2:255", "2 255",
 * "2.255", with Arabic-Indic digits too. Only real ayat count, so "2:300"
 * and "115:1" are not references.
 */
export function parseVerseReference(query: string): VerseReference | null {
  const q = normalizeSearchText(query);
  const m = /^(\d{1,3})\s*[:.\s]\s*(\d{1,3})$/.exec(q);
  if (!m) return null;
  const surah = Number(m[1]);
  const ayah = Number(m[2]);
  const count = SURAHS[surah - 1]?.verses_count;
  if (!count || ayah < 1 || ayah > count) return null;
  return {surah, ayah};
}
