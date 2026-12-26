// @ai-generated
import type {QfSnapshot} from '@/types/content';
import {isRecord, parseVerseKey} from './qfSnapshot';

// One word's meaning or transliteration, placed by the row's own keys.
export interface WbwWordText {
  verseKey: string;
  position: number;
  text: string;
}

// The Hafs text's longest ayah (2:282) has 128 words.
const MAX_POSITION = 200;

/**
 * Reads a word_by_word_translations or word_by_word_transliterations
 * snapshot. Each row is placed by its verse_key and position, never by
 * word_id. Rows with all three keys null (the word_id matches no Quran word)
 * and rows of any char type but "word" (ayah numbers, pause and sajdah
 * marks) are dropped, as the bundled data has only words; so are words with
 * no text. A word slot given twice, or anything else malformed, rejects the
 * whole envelope before any write, as the backend's validation does.
 */
export function parseWbwSnapshot(snapshot: QfSnapshot): WbwWordText[] {
  const words: WbwWordText[] = [];
  const seen = new Set<string>();
  for (const record of snapshot.records) {
    if (!isRecord(record)) throw new Error('wbw_bad_row');
    const {verse_key: key, position, char_type_name: type, text} = record;
    if (key === null && position === null && type === null) continue;
    if (typeof type !== 'string') throw new Error('wbw_bad_word_key');
    if (type !== 'word') continue;
    const verse = parseVerseKey(key);
    if (
      !verse ||
      typeof position !== 'number' ||
      !Number.isInteger(position) ||
      position < 1 ||
      position > MAX_POSITION
    )
      throw new Error('wbw_bad_word_key');
    const verseKey = `${verse.surah}:${verse.ayah}`;
    const slot = `${verseKey}:${position}`;
    if (seen.has(slot)) throw new Error('wbw_duplicate_word');
    seen.add(slot);
    if (text !== null && text !== undefined && typeof text !== 'string')
      throw new Error('wbw_bad_text');
    const value = typeof text === 'string' ? text.trim() : '';
    if (value !== '') words.push({verseKey, position, text: value});
  }
  if (words.length === 0) throw new Error('wbw_empty');
  return words;
}
