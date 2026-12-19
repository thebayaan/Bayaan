// @ai-generated
/**
 * Sends one action event to Quran Foundation, best effort: an analytics
 * failure never reaches the action. The facade is required on first use so
 * stores and services that send actions do not load the analytics client
 * at module load (and test suites that mock the facade get their mock).
 */
import type {QfEventName, QfEventProps} from './qfEventCatalog';

export function qfAction<N extends QfEventName>(
  name: N,
  props: QfEventProps[N],
): void {
  try {
    const {qfAnalytics} = require('./index') as typeof import('./index');
    qfAnalytics.track(name, props);
  } catch (error) {
    if (__DEV__) console.warn('[QfAnalytics] action failed', name, error);
  }
}

/**
 * A stored verse key as a Hafs `surah:ayah` key: a row's anchor can name a
 * part of a Hafs verse (`1:7:1`), which is that Hafs verse.
 */
export function qfAyahKey(key: string): string {
  return key.split(':').slice(0, 2).join(':');
}

/** A surah number 1 to 114 from a stored surah ID, else undefined. */
export function qfSurahNumber(surahId: string | undefined): number | undefined {
  const surah = Number(surahId);
  return Number.isInteger(surah) && surah >= 1 && surah <= 114
    ? surah
    : undefined;
}

/** A tafsir's Quran Foundation ID: Bayaan's identifier, when numeric. */
export function qfTafsirId(identifier: string): number | undefined {
  const id = Number(identifier);
  return Number.isInteger(id) && id > 0 ? id : undefined;
}

/** A tafsir action, only for a tafsir with a Quran Foundation ID. */
export function qfTafsirAction(
  name: 'tafsir_selected' | 'tafsir_downloaded' | 'tafsir_deleted',
  identifier: string,
): void {
  const id = qfTafsirId(identifier);
  if (id !== undefined) qfAction(name, {tafsir_resource_id: id});
}

/** A translation action: Bayaan's ID, and Quran Foundation's if any. */
export function qfTranslationAction(
  name:
    | 'translation_selected'
    | 'translation_downloaded'
    | 'translation_deleted',
  translationId: string,
): void {
  try {
    const {translationActionFields} =
      require('./qfReaderDependencies') as typeof import('./qfReaderDependencies');
    qfAction(name, translationActionFields(translationId));
  } catch (error) {
    if (__DEV__) console.warn('[QfAnalytics] action failed', name, error);
  }
}

/** Play All or Shuffle All on a list of recitations. */
export function qfPlayAll(
  source: 'reciter_page' | 'playlist' | 'loved' | 'downloads' | 'uploads',
  trackCount: number,
  shuffle: boolean,
): void {
  if (trackCount > 0)
    qfAction('play_all', {source, track_count: trackCount, shuffle});
}
