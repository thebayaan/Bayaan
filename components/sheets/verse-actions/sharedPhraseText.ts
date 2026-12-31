// @ai-generated
/**
 * Where a shared phrase, or the similar part of a verse and the words in it
 * that differ, is in the words of the mushaf. Quran Foundation counts
 * words as in its word by word data, which writes بَعْدَ مَا of 2:181, 8:6 and
 * 13:37 as one word where the mushaf has two: `dkPositionsForWbwWord` knows
 * them. Every rewayah's words keep the Hafs positions, so a phrase is found in
 * all of them.
 */
import type {WordRange} from '@/services/content/mutashabihatSnapshot';
import type {SimilarVerse} from '@/services/content/similarWordingInstaller';
import {quotableWord} from '@/services/irab/irabFormat';
import {joinWholeWords, layoutWords} from '@/services/mushaf/lineWordSpans';
import {dkPositionsForWbwWord} from '@/services/mushaf/wordReadingsFormat';

/** A word of a verse, as DigitalKhattDataService.getVerseWords gives it. */
interface VerseWord {
  text: string;
  wordPositionInVerse: number;
}

function isIn(verseKey: string, {from, to}: WordRange) {
  const first = dkPositionsForWbwWord(verseKey, from)[0];
  const last = dkPositionsForWbwWord(verseKey, to).at(-1) ?? to;
  return ({wordPositionInVerse}: VerseWord) =>
    wordPositionInVerse >= first && wordPositionInVerse <= last;
}

/** The words of a phrase, as the verse writes them. */
export function phraseWords(
  words: readonly VerseWord[],
  verseKey: string,
  range: WordRange,
): string {
  return joinWholeWords(words.filter(isIn(verseKey, range)));
}

// Kinds of difference where the words themselves are not the same. Not "order"
// (the same words, elsewhere), and not a kind this version does not know.
const OTHER_WORDS = ['replaced', 'form_or_vowel', 'prefix'];
// The same tanween is written open or not, by the word that follows.
const TANWEEN: Record<string, string> = {
  '\u08f0': '\u064b',
  '\u08f1': '\u064c',
  '\u08f2': '\u064d',
};

/**
 * Positions of the words to mark in a similar verse: those that differ from
 * the verse that was asked for. The data compares the verses in Hafs, and a
 * few words that differ there are the same in another rewayah (Warsh reads
 * تُرْجَعُونَ in both 2:28 and 3:83): those are not marked in it.
 */
export function differingWords(
  {verseKey, differences, askedDifferences}: SimilarVerse,
  words: readonly VerseWord[],
  askedKey: string,
  askedWords: readonly VerseWord[],
): number[] {
  const read = (verse: readonly VerseWord[], key: string, at: number[]) =>
    quotableWord(
      at.map(word => phraseWords(verse, key, {from: word, to: word})).join(' '),
    ).replace(/[\u08f0-\u08f2]/g, sign => TANWEEN[sign]);
  return differences.flatMap(({kind, positions}, index) =>
    OTHER_WORDS.includes(kind) &&
    read(words, verseKey, positions) ===
      read(askedWords, askedKey, askedDifferences[index].positions)
      ? []
      : positions,
  );
}

interface CharRange {
  start: number;
  end: number;
}

/**
 * The verse's text, with the characters (first and last) each place of the
 * phrase takes in it, and each of the words at `marks`.
 */
export function highlightedVerse(
  words: readonly VerseWord[],
  verseKey: string,
  ranges: readonly WordRange[],
  marks?: readonly number[],
): {text: string; highlights: CharRange[]; marked?: CharRange[]} {
  const {text, spans} = layoutWords(words);
  const charsOf = (range: WordRange): CharRange[] => {
    const inRange = isIn(verseKey, range);
    const found = spans.filter(span => inRange(span.item));
    if (!found.length) return []; // not read in this rewayah
    return [{start: found[0].start, end: found[found.length - 1].wordEnd}];
  };
  return {
    text,
    highlights: ranges.flatMap(charsOf),
    marked: marks?.flatMap(mark => charsOf({from: mark, to: mark})),
  };
}
