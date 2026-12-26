// @ai-generated
import {keyFor} from '@/services/content/contentKeys';

/**
 * The word-by-word meanings edition the bundled wbw-en.db carries: QF's
 * English (word_by_word_translations 59), word for word the same text. The
 * default selection, and the fallback when a synced edition is withdrawn.
 */
export const DEFAULT_WBW_TRANSLATION_ID = '59';

// The one transliteration QF offers (word_by_word_transliterations 60).
export const WBW_TRANSLITERATION_ID = '60';

export const WBW_TRANSLITERATION_KEY = keyFor(
  'wbw_transliteration',
  WBW_TRANSLITERATION_ID,
);

// A QF resource id as settings store it: digits only.
export function isWbwTranslationId(value: unknown): value is string {
  return typeof value === 'string' && /^[1-9]\d{0,8}$/.test(value);
}
