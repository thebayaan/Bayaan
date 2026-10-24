// @ai-generated
// Qariah (Sprint 20): the per-surah metadata of a partial recitation
// (`surah_metadata`, Qariah's catalog schema). Upstream Bayaan's catalog has
// no partial recitations, so these helpers live outside services/dataService.ts.
import {RECITERS, SurahMetadata} from '@/data/reciterData';
import i18n from '@/i18n';

/**
 * The `surah_metadata` entry of one surah for a reciter and rewayah, or
 * `undefined`. A sync read of the in-memory RECITERS array (populated after
 * the first catalog load). With no `rewayatId`, it reads the first rewayah.
 */
export function getSurahMetadataSync(
  reciterId: string,
  rewayatId: string | undefined,
  surahId: number,
): SurahMetadata | undefined {
  const reciter = RECITERS.find(r => r.id === reciterId);
  if (!reciter) return undefined;
  const rewayat = rewayatId
    ? reciter.rewayat.find(rw => rw.id === rewayatId)
    : reciter.rewayat[0];
  return rewayat?.surah_metadata?.find(sm => sm.surah === surahId);
}

/**
 * The ayah range of a partial recitation ("ayah 5", "ayahs 1–7"), translated
 * when it is called, never at module load.
 */
export function formatAyahRange(metadata: SurahMetadata): string | undefined {
  if (metadata.is_full || !metadata.range) return undefined;
  const {from, to} = metadata.range;
  return from === to
    ? i18n.t('qariah:ayahRange.single', {from})
    : i18n.t('qariah:ayahRange.range', {from, to});
}
