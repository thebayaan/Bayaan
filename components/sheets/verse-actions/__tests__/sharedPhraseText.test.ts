// @ai-generated
import {
  differingWords,
  highlightedVerse,
  phraseWords,
} from '../sharedPhraseText';

/** Hafs words of the mushaf, with the verse's number after them. */
const verse = (text: string) =>
  text
    .split(' ')
    .map((word, index) => ({text: word, wordPositionInVerse: index + 1}));

// 8:6, where the mushaf has two words (4 and 5) for one of the data (4).
const WORDS_8_6 = verse(
  'يُجَٰدِلُونَكَ فِي ٱلْحَقِّ بَعْدَ مَا تَبَيَّنَ كَأَنَّمَا يُسَاقُونَ إِلَى ٱلْمَوْتِ وَهُمْ يَنظُرُونَ ۝٦',
);

const highlighted = (...args: Parameters<typeof highlightedVerse>) => {
  const {text, highlights} = highlightedVerse(...args);
  return highlights.map(({start, end}) => text.slice(start, end + 1));
};

it('finds a phrase that starts at a word the mushaf writes as two', () => {
  const range = {from: 4, to: 5};
  expect(phraseWords(WORDS_8_6, '8:6', range)).toBe('بَعْدَ مَا تَبَيَّنَ');
  expect(highlighted(WORDS_8_6, '8:6', [range])).toEqual([
    'بَعْدَ مَا تَبَيَّنَ',
  ]);
  // Ends there, and starts after it.
  expect(phraseWords(WORDS_8_6, '8:6', {from: 3, to: 4})).toBe(
    'ٱلْحَقِّ بَعْدَ مَا',
  );
  expect(phraseWords(WORDS_8_6, '8:6', {from: 6, to: 6})).toBe('كَأَنَّمَا');
});

it('counts one word of the mushaf that is written as two', () => {
  const words = [
    {text: 'سَلَٰمٌ', wordPositionInVerse: 1},
    {text: 'عَلَىٰٓ', wordPositionInVerse: 2},
    {text: 'إِلْ يَاسِينَ', wordPositionInVerse: 3},
  ];
  expect(phraseWords(words, '37:130', {from: 1, to: 2})).toBe(
    'سَلَٰمٌ عَلَىٰٓ',
  );
  expect(highlighted(words, '37:130', [{from: 3, to: 3}])).toEqual([
    'إِلْ يَاسِينَ',
  ]);
});

it('tints each place of the phrase, and never a verse number', () => {
  const words = verse('a b c a b').concat({
    text: 'd ۝١',
    wordPositionInVerse: 6,
  });
  const ranges = [
    {from: 1, to: 2},
    {from: 4, to: 6},
  ];
  expect(highlighted(words, '2:3', ranges)).toEqual(['a b', 'a b d']);
  expect(highlightedVerse(words, '2:3', ranges).text).toBe('a b c a b d ۝١');
  expect(phraseWords(words, '2:3', ranges[1])).toBe('a b d');
});

it('tints nothing where a rewayah does not read the words', () => {
  const words = verse('a b c').map(word => ({...word, text: ''}));
  expect(highlightedVerse(words, '2:3', [{from: 1, to: 2}], [1])).toEqual({
    text: '',
    highlights: [],
    marked: [],
  });
  expect(phraseWords(words, '2:3', {from: 1, to: 2})).toBe('');
});

it('marks each word that differs by its position, not by its text', () => {
  const marked = (...args: Parameters<typeof highlightedVerse>) => {
    const {text, marked: found} = highlightedVerse(...args);
    return found?.map(({start, end}) => [start, text.slice(start, end + 1)]);
  };
  // The second "a" and the last word, whose verse number is not marked.
  const words = verse('a b a').concat({text: 'c ۝١', wordPositionInVerse: 4});
  expect(marked(words, '2:3', [{from: 2, to: 4}], [3, 4])).toEqual([
    [4, 'a'],
    [6, 'c'],
  ]);
  // Two words of the mushaf for one of the data, and the word after them.
  expect(
    marked(WORDS_8_6, '8:6', [{from: 3, to: 6}], [4, 6])?.map(
      ([, text]) => text,
    ),
  ).toEqual(['بَعْدَ مَا', 'كَأَنَّمَا']);
});

describe('differingWords', () => {
  const marksOf = (kind: string, other: string, asked: string) =>
    differingWords(
      {
        key: 'x',
        verseKey: '2:28',
        ranges: [{from: 1, to: 2}],
        differences: [{kind, positions: [2]}],
        askedDifferences: [{kind, positions: [1]}],
      },
      verse(other),
      '3:83',
      verse(asked),
    );

  it('marks a word the rewayah reads in another way in each verse', () => {
    expect(
      marksOf('form_or_vowel', 'إِلَيْهِ تُرْجَعُونَ', 'يُرْجَعُونَ'),
    ).toEqual([2]);
    expect(marksOf('replaced', 'a b', 'c')).toEqual([2]);
  });

  it('does not mark one it reads alike, whatever pause or word follows', () => {
    // The tanween before two different words: 17:92 and 52:44 in al-Duri.
    expect(marksOf('form_or_vowel', 'a كِسْف\u08f0ا', 'كِسْف\u064bا')).toEqual(
      [],
    );
    expect(
      marksOf('form_or_vowel', 'إِلَيْهِ تُرْجَعُونَۖ', 'تُرْجَعُونَ'),
    ).toEqual([]);
    expect(marksOf('prefix', 'a b', 'b')).toEqual([]);
  });

  it('marks the same word in another place, and any kind it does not know', () => {
    expect(marksOf('order', 'a b', 'b')).toEqual([2]);
    expect(marksOf('later', 'a b', 'b')).toEqual([2]);
  });
});
