// @ai-generated
import type {QfSnapshot} from '@/types/content';
import {isRecord, parseVerseKey} from './qfSnapshot';

/**
 * The most common phrases (level 3, "and Allah is Forgiving, Merciful") are in
 * dozens to hundreds of verses: they tell a reader nothing about this verse.
 */
const LAST_SHOWN_LEVEL = 2;

/**
 * Words of a verse that follow each other, first and last, counted as in
 * Quran Foundation's word by word data. For the words of the mushaf see
 * `dkPositionsForWbwWord`.
 */
export interface WordRange {
  from: number;
  to: number;
}

/** A verse holding a phrase, and where: some verses hold it twice. */
export interface PhraseVerse {
  surah: number;
  ayah: number;
  ranges: WordRange[];
}

/** Words that are the same in several verses. */
export interface SharedPhrase {
  id: number;
  verses: PhraseVerse[];
}

export function isPosition(value: unknown): value is number {
  return typeof value === 'number' && Number.isSafeInteger(value) && value > 0;
}

function readRanges(value: unknown): WordRange[] {
  if (!Array.isArray(value) || value.length === 0)
    throw new Error('invalid_mutashabihat');
  return value.map(range => {
    if (
      !isRecord(range) ||
      !isPosition(range.word_from) ||
      !isPosition(range.word_to) ||
      range.word_from > range.word_to
    )
      throw new Error('invalid_mutashabihat');
    return {from: range.word_from, to: range.word_to};
  });
}

export function readVerses(value: unknown): PhraseVerse[] {
  if (!Array.isArray(value) || value.length < 2)
    throw new Error('invalid_mutashabihat');
  const seen = new Set<unknown>();
  return value.map(member => {
    const verse = isRecord(member) ? parseVerseKey(member.verse_key) : null;
    if (!isRecord(member) || !verse || seen.has(member.verse_key))
      throw new Error('invalid_mutashabihat');
    seen.add(member.verse_key);
    return {...verse, ranges: readRanges(member.phrase_ranges)};
  });
}

/**
 * The phrases of a `mutashabihat` snapshot that the app shows (verses with
 * the same wording; not the "mutashabihat" of 3:7, which is about meaning). A
 * broken row refuses the whole snapshot, so an installed copy is never
 * replaced by half of a new one. Record types and kinds of likeness this
 * version does not know are skipped.
 */
export function parseMutashabihat(snapshot: QfSnapshot): SharedPhrase[] {
  const phrases: SharedPhrase[] = [];
  const ids = new Set<number>();
  for (const row of snapshot.records) {
    if (row.record_type !== 'mutashabihat_group' || row.kind !== 'same_wording')
      continue;
    if (!isPosition(row.id) || ids.has(row.id) || !isPosition(row.level))
      throw new Error('invalid_mutashabihat');
    ids.add(row.id);
    const verses = readVerses(row.members);
    if (row.level <= LAST_SHOWN_LEVEL) phrases.push({id: row.id, verses});
  }
  if (!phrases.length) throw new Error('empty_mutashabihat');
  return phrases;
}
