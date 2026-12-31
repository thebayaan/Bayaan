// @ai-generated
/**
 * Where a shared phrase is in the words of the mushaf. Quran Foundation counts
 * words as in its word by word data, which writes بَعْدَ مَا of 2:181, 8:6 and
 * 13:37 as one word where the mushaf has two: `dkPositionsForWbwWord` knows
 * them. Every rewayah's words keep the Hafs positions, so a phrase is found in
 * all of them.
 */
import type {WordRange} from '@/services/content/mutashabihatSnapshot';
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

/**
 * The verse's text, with the characters (first and last) each place of the
 * phrase takes in it.
 */
export function highlightedVerse(
  words: readonly VerseWord[],
  verseKey: string,
  ranges: readonly WordRange[],
): {text: string; highlights: {start: number; end: number}[]} {
  const {text, spans} = layoutWords(words);
  const highlights = ranges.flatMap(range => {
    const inRange = isIn(verseKey, range);
    const found = spans.filter(span => inRange(span.item));
    if (!found.length) return []; // not read in this rewayah
    return [{start: found[0].start, end: found[found.length - 1].wordEnd}];
  });
  return {text, highlights};
}
