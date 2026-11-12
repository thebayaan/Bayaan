// @ai-generated
/**
 * Qariah (#847, word highlight B): while a timed word is lit, the page
 * shows no ayah tint (only the word has a tint), and the word mark is drawn
 * to the glyph band of its line, as the ayah tint is.
 */
import type {SkParagraph} from '@shopify/react-native-skia';

jest.mock('@shopify/react-native-skia', () => ({
  Group: 'Group',
  RoundedRect: 'RoundedRect',
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({isDarkMode: false}),
}));

jest.mock('@/services/mushaf/QuranTextService', () => ({
  quranTextService: {
    analyzeText: () => ({wordInfos: [{startIndex: 0, endIndex: 3}]}),
  },
}));

import {
  computePageHighlightLayers,
  type PageHighlightLayersInput,
  type VerseLineSegment,
} from '../verseHighlightLayers';
import {wordMarkColor, wordMarkRects} from '../wordMark';

// Line 0: 36:9 (chars 0-9), 36:10 (11-40); line 1: 36:10 (0-20), 36:11.
const SEGMENTS: Record<string, VerseLineSegment[]> = {
  '36:9': [{lineIndex: 0, segment: {startCharIndex: 0, endCharIndex: 9}}],
  '36:10': [
    {lineIndex: 0, segment: {startCharIndex: 11, endCharIndex: 40}},
    {lineIndex: 1, segment: {startCharIndex: 0, endCharIndex: 20}},
  ],
  '36:11': [{lineIndex: 1, segment: {startCharIndex: 22, endCharIndex: 50}}],
};

function input(
  over: Partial<PageHighlightLayersInput> = {},
): PageHighlightLayersInput {
  return {
    getVerseSegments: key => SEGMENTS[key] ?? [],
    diffHighlights: new Map(),
    themes: null,
    bookmarkedVerseKeys: new Set(['36:10', '36:11']),
    bookmarkColor: 'BOOKMARK',
    persistentHighlights: {'36:10': 'yellow', '36:9': 'yellow'},
    highlightColors: {yellow: 'Y'},
    playbackVerseKeys: ['36:10'],
    playbackColor: 'PLAY',
    selectedVerseKeys: null,
    selectionColor: 'SELECT',
    ...over,
  };
}

describe('the playback layer while a timed word is lit', () => {
  it('without a lit word: the ayah tint as before', () => {
    const map = computePageHighlightLayers(input()) ?? new Map();
    expect(map.get(0)).toEqual([
      {start: 0, end: 9, color: 'Y'},
      {start: 11, end: 40, color: 'PLAY'},
    ]);
    expect(map.get(1)).toEqual([
      {start: 22, end: 50, color: 'BOOKMARK'},
      {start: 0, end: 20, color: 'PLAY'},
    ]);
  });

  it('with a lit word: no ayah tint, and the bookmark and colour of the recited ayah stay hidden', () => {
    const map =
      computePageHighlightLayers(input({playbackTintHidden: true})) ??
      new Map();
    // Only the other verses keep their tints.
    expect(map.get(0)).toEqual([{start: 0, end: 9, color: 'Y'}]);
    expect(map.get(1)).toEqual([{start: 22, end: 50, color: 'BOOKMARK'}]);
  });

  it('with a lit word: the basmala band is not painted either', () => {
    const map = computePageHighlightLayers(
      input({
        playbackVerseKeys: [],
        bookmarkedVerseKeys: new Set(),
        persistentHighlights: {},
        playbackBasmalaLines: [{lineIndex: 2, length: 20}],
        playbackTintHidden: true,
      }),
    );
    expect(map?.get(2)).toBeUndefined();
  });

  it('a selection still paints over the recited ayah', () => {
    const map =
      computePageHighlightLayers(
        input({playbackTintHidden: true, selectedVerseKeys: ['36:10']}),
      ) ?? new Map();
    expect(map.get(0)).toContainEqual({start: 11, end: 40, color: 'SELECT'});
  });
});

describe('wordMarkColor (`--word-alone` of the approved mock)', () => {
  it('is the text colour at 30 % (light) and 28 % (dark)', () => {
    expect(wordMarkColor('#06151c', false)).toBe('rgba(6, 21, 28, 0.3)');
    expect(wordMarkColor('#ffffff', true)).toBe('rgba(255, 255, 255, 0.28)');
  });
});

describe('wordMarkRects (the mark in the glyph band)', () => {
  // The first word's rects give the band 10-40; a justified space is taller.
  const rectsByRange: Record<
    string,
    {x: number; y: number; width: number; height: number}[]
  > = {
    '0:4': [{x: 300, y: 10, width: 40, height: 30}],
    '6:11': [
      {x: 200, y: 4, width: 30, height: 44}, // a run with a taller box
      {x: 230, y: 10, width: 20, height: 30},
    ],
  };
  const paragraph = {
    getRectsForRange: (start: number, end: number) =>
      rectsByRange[`${start}:${end}`] ?? [],
  } as unknown as SkParagraph;

  it('clamps the word to the band of the line and merges touching rects', () => {
    // The band 10-40 of the first word, cut at the slot's bottom (37).
    expect(
      wordMarkRects(paragraph, 440, 0, {start: 6, end: 10}, 0, 37),
    ).toEqual([{x: 200, y: 10, width: 50, height: 27}]);
    // A tall slot: the band of the first word.
    expect(
      wordMarkRects(paragraph, 440, 0, {start: 6, end: 10}, 0, 60),
    ).toEqual([{x: 200, y: 10, width: 50, height: 30}]);
  });

  it('stays inside the line slot', () => {
    // A slot that starts 12 px below the paragraph's top cuts the band.
    expect(
      wordMarkRects(paragraph, 440, 0, {start: 6, end: 10}, 12, 37),
    ).toEqual([{x: 200, y: 12, width: 50, height: 28}]);
  });

  it('gives nothing for a range with no rects', () => {
    expect(
      wordMarkRects(paragraph, 440, 0, {start: 50, end: 52}, 0, 37),
    ).toEqual([]);
  });
});
