// @ai-generated
/**
 * The Shared Phrases screen of the verse actions sheet: the verse's phrases,
 * the rarest first and open, each with the other verses that have it and its
 * words tinted there. Placeholder texts, not Quran text.
 */
import React, {act} from 'react';
import {ActivityIndicator, Text} from 'react-native';
import TestRenderer from 'react-test-renderer';
import Color from 'color';
import type {SharedWording} from '@/hooks/useSharedPhrases';

interface SkiaProps {
  text?: string;
  width: number;
  highlightRanges?: {start: number; end: number}[];
  markRanges?: {start: number; end: number}[];
  highlightColor?: string;
}
let mockSkia: SkiaProps[] = [];
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => ({
    __esModule: true,
    default: (props: SkiaProps) => {
      mockSkia.push(props);
      return null;
    },
  }),
);
/** Tells the list which rows are on the screen, by their indexes. */
let mockShow: (...indexes: number[]) => void;
jest.mock('@shopify/flash-list', () => {
  const ReactActual = jest.requireActual('react');
  return {
    FlashList: (props: {
      data: {key: string}[];
      renderItem: (info: {item: unknown; index: number}) => unknown;
      ListHeaderComponent?: React.ReactNode;
      onViewableItemsChanged: (info: {
        viewableItems: {index: number}[];
      }) => void;
    }) => {
      mockShow = (...indexes) =>
        props.onViewableItemsChanged({
          viewableItems: indexes.map(index => ({index})),
        });
      return ReactActual.createElement(
        ReactActual.Fragment,
        null,
        props.ListHeaderComponent,
        props.data.map((item, index) =>
          ReactActual.createElement(
            ReactActual.Fragment,
            {key: item.key},
            props.renderItem({item, index}),
          ),
        ),
      );
    },
  };
});
jest.mock('../sheetGestures');
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {text: '#111111', textSecondary: '#666666'},
    },
  }),
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => ({fake: 'fontMgr'}),
}));
const mockContentTime = jest.fn();
jest.mock('@/hooks/useQfContentTime', () => ({
  useQfContentTime: (content: unknown) => mockContentTime(content),
  useSheetFront: () => () => true,
}));
let mockShared: SharedWording | undefined;
jest.mock('@/hooks/useSharedPhrases', () => ({
  useSharedPhrases: () => mockShared,
}));
const mockRetry = jest.fn();
let mockText: {status: string; retry: () => void};
jest.mock('@/components/share/useRewayahVerseTexts', () => ({
  useRewayahVerseTexts: () => mockText,
}));
let mockPage: number | null = 42;
let mockWordsLoaded = true;
let mockCacheChanged = () => undefined as void;
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    // Six words a verse: "2:3-1" to "2:3-6".
    // In shubah the fourth of 2:3 and the fifth of 20:70 are one word.
    getVerseWords: (key: string, rewayah: string) =>
      [1, 2, 3, 4, 5, 6].map(word => ({
        text:
          rewayah === 'shubah' &&
          ['2:3-4', '20:70-5'].includes(`${key}-${word}`)
            ? 'same'
            : `${rewayah === 'hafs' ? '' : rewayah}${key}-${word}`,
        wordPositionInVerse: word,
      })),
    getPageForVerse: () => mockPage,
    isRewayahReady: () => mockWordsLoaded,
    subscribeCacheChanges: (listener: () => void) => {
      mockCacheChanged = listener;
      return () => undefined;
    },
  },
}));
jest.mock('@/services/quran/quranText', () => ({
  hafsText: (key: string) => `bundled-${key}`,
}));

import {SharedPhrasesContent} from '../SharedPhrasesContent';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const SHARED: SharedWording = {
  phrases: [
    {
      key: 'p1',
      ranges: [{from: 4, to: 6}],
      verseCount: 2,
      verses: [{verseKey: '8:3', ranges: [{from: 2, to: 4}]}],
    },
    {
      key: 'p2',
      ranges: [{from: 5, to: 6}],
      verseCount: 3,
      verses: [
        {verseKey: '8:3', ranges: [{from: 3, to: 4}]},
        {
          verseKey: '22:35',
          ranges: [
            {from: 1, to: 2},
            {from: 5, to: 6},
          ],
        },
      ],
    },
  ],
  pairs: [],
  sources: ['Quran Foundation'],
};

const PAIRS: SharedWording['pairs'] = [
  {
    key: 's1',
    verseKey: '20:70',
    ranges: [{from: 3, to: 5}],
    differences: [
      {kind: 'order', positions: [3]},
      {kind: 'replaced', positions: [5]},
    ],
    askedDifferences: [
      {kind: 'order', positions: [6]},
      {kind: 'replaced', positions: [4]},
    ],
  },
  // Its word is only in the verse that was asked for.
  {
    key: 's2',
    verseKey: '26:48',
    ranges: [{from: 1, to: 2}],
    differences: [{kind: 'added_or_missing', positions: []}],
    askedDifferences: [{kind: 'added_or_missing', positions: [2]}],
  },
];

let renderer: TestRenderer.ReactTestRenderer;
const onOpenVerse = jest.fn();

function render(rewayah: 'hafs' | 'warsh' | 'shubah' = 'hafs') {
  act(() => {
    renderer = TestRenderer.create(
      <SharedPhrasesContent
        verseKey="2:3"
        rewayah={rewayah}
        onOpenVerse={onOpenVerse}
      />,
    );
  });
  const list = renderer.root.findAll(
    n => typeof n.type === 'string' && !!n.props.onLayout,
  )[0];
  if (list) {
    act(() => {
      list.props.onLayout({nativeEvent: {layout: {width: 300.4}}});
    });
  }
}

const all = (type: unknown) =>
  renderer.root.findAll(node => (node.type as unknown) === type);

const texts = () =>
  all(Text).map(node => [node.props.children].flat().join(''));

const pressable = (label: string) => {
  const target = renderer.root
    .findAll(
      n =>
        typeof n.props.onPress === 'function' &&
        n.findAll(child => child.props.children === label).length > 0,
    )
    .pop();
  if (!target) throw new Error(`nothing to press for ${label}`);
  return target;
};
const press = (label: string) => act(() => pressable(label).props.onPress());

/** The tinted parts of a drawn text, and the marked ones. */
const tinted = ({text = '', highlightRanges = []}: SkiaProps) =>
  highlightRanges.map(({start, end}) => text.slice(start, end + 1));
const marked = ({text = '', markRanges = []}: SkiaProps) =>
  markRanges.map(({start, end}) => text.slice(start, end + 1));
const drawn = (verseKey: string) => {
  const found = mockSkia.find(props => props.text?.includes(`${verseKey}-1 `));
  if (!found) throw new Error(`${verseKey} is not drawn`);
  return found;
};

beforeEach(() => {
  mockSkia = [];
  mockShared = SHARED;
  mockText = {status: 'ready', retry: mockRetry};
  mockPage = 42;
  mockWordsLoaded = true;
  jest.clearAllMocks();
});
afterEach(() => act(() => renderer.unmount()));

it('lists the phrases with the first one open, and credits the source', () => {
  render();
  expect(texts()).toEqual([
    'Found in 2 verses',
    '8:3 · Al-Anfal',
    'Found in 3 verses',
    'Source: Quran Foundation',
  ]);
  // The phrases as this verse writes them.
  const lines = mockSkia.map(props => props.text);
  expect(lines).toContain('2:3-4 2:3-5 2:3-6');
  expect(lines).toContain('2:3-5 2:3-6');
  for (const {width} of mockSkia) expect(width).toBeLessThan(300);
});

it('opens a tapped phrase with its verses, and closes it', () => {
  render();
  expect(pressable('Found in 3 verses').props.accessibilityState).toEqual({
    expanded: false,
  });
  mockSkia = [];
  press('Found in 3 verses');
  expect(texts()).toContain('22:35 · Al-Hajj');
  const verse = mockSkia.find(props => props.text?.startsWith('22:35-1'));
  expect(verse && tinted(verse)).toEqual([
    '22:35-1 22:35-2',
    '22:35-5 22:35-6',
  ]);
  expect(verse?.highlightColor).toBeTruthy();
  press('Found in 3 verses');
  expect(texts()).not.toContain('22:35 · Al-Hajj');
  press('Found in 2 verses');
  expect(texts()).not.toContain('8:3 · Al-Anfal');
});

it('tells a screen reader the words of a phrase, which are drawn', () => {
  render();
  expect(pressable('Found in 2 verses').props).toMatchObject({
    accessibilityLabel: '2:3-4 2:3-5 2:3-6\nFound in 2 verses',
    accessibilityState: {expanded: true},
  });
});

it('opens a tapped verse', () => {
  render();
  press('8:3 · Al-Anfal');
  expect(onOpenVerse).toHaveBeenCalledWith('8:3', 42);
  mockPage = null;
  onOpenVerse.mockClear();
  press('8:3 · Al-Anfal');
  expect(onOpenVerse).not.toHaveBeenCalled();
});

it('names Hafs references and draws the rewayah in another rewayah', () => {
  render('warsh');
  expect(texts()).toContain('Hafs 8:3 · Al-Anfal');
  expect(mockSkia.every(props => props.text?.startsWith('warsh'))).toBe(true);
});

it('says so while the text loads, and offers a retry when it cannot', () => {
  mockWordsLoaded = false;
  mockText = {status: 'loading', retry: mockRetry};
  render('warsh');
  expect(mockSkia).toHaveLength(0);
  expect(texts()[0]).toContain('Warsh');
  expect(texts()).toContain('Found in 2 verses');
  act(() => renderer.unmount());
  mockText = {status: 'unavailable', retry: mockRetry};
  render('warsh');
  press('Try again');
  expect(mockRetry).toHaveBeenCalledTimes(1);
});

it('says so when the Hafs words could not be loaded, and shows the phrases once they are', () => {
  mockWordsLoaded = false;
  render();
  expect(texts()[0]).toContain('Hafs');
  // The bundled text of the verses serves, without a tint.
  expect(mockSkia.map(props => props.text)).toContain('bundled-8:3');
  for (const props of mockSkia) expect(props.highlightRanges).toBeUndefined();
  press('Try again');
  expect(mockRetry).toHaveBeenCalledTimes(1);
  mockSkia = [];
  mockWordsLoaded = true;
  act(() => mockCacheChanged());
  expect(texts()[0]).toBe('Found in 2 verses');
  expect(mockSkia.map(props => props.text)).toContain('2:3-4 2:3-5 2:3-6');
});

it('counts reading time only while phrases are listed', () => {
  render();
  expect(mockContentTime).toHaveBeenLastCalledWith({
    name: 'shared_phrases_reading_time',
    props: {ayah_key: '2:3', list: 'shared_phrases'},
  });
  act(() => renderer.unmount());
  mockShared = undefined;
  render();
  expect(all(ActivityIndicator)).toHaveLength(1);
  expect(mockContentTime).toHaveBeenLastCalledWith(null);
  act(() => renderer.unmount());
  mockShared = {phrases: [], pairs: [], sources: []};
  render();
  expect(texts()).toEqual(['No similar verses found for this ayah.']);
  expect(mockContentTime).toHaveBeenLastCalledWith(null);
});

describe('similar wording', () => {
  it('lists the similar verses under the phrases, with the words that differ marked', () => {
    mockShared = {...SHARED, pairs: PAIRS};
    render();
    expect(texts()).toEqual([
      'Found in 2 verses',
      '8:3 · Al-Anfal',
      'Found in 3 verses',
      'Similar Wording',
      '20:70 · Taha',
      "26:48 · Ash-Shu'ara",
      'Source: Quran Foundation',
    ]);
    expect(tinted(drawn('20:70'))).toEqual(['20:70-3 20:70-4 20:70-5']);
    expect(marked(drawn('20:70'))).toEqual(['20:70-3', '20:70-5']);
    expect(tinted(drawn('26:48'))).toEqual(['26:48-1 26:48-2']);
    expect(marked(drawn('26:48'))).toEqual([]);
    // A phrase is the same everywhere: nothing to mark, and tinted once, so
    // twice as strongly. Its verses are set in.
    expect(drawn('8:3').markRanges).toBeUndefined();
    const tint = (key: string) => Color(drawn(key).highlightColor).alpha();
    expect(tint('20:70')).toBeCloseTo(tint('8:3') / 2, 2);
    expect(drawn('8:3').width).toBeLessThan(drawn('20:70').width);
  });

  it('shows only that part for a verse without phrases, and counts reading it', () => {
    mockShared = {phrases: [], pairs: PAIRS, sources: ['Quran Foundation']};
    render();
    expect(texts()[0]).toBe('Similar Wording');
    expect(texts()).not.toContain('No similar verses found for this ayah.');
    expect(mockContentTime).toHaveBeenLastCalledWith({
      name: 'shared_phrases_reading_time',
      props: {ayah_key: '2:3', list: 'similar_wording'},
    });
  });

  it('says which of the lists is on the screen while it counts', () => {
    mockShared = {...SHARED, pairs: PAIRS};
    render();
    const counted = () => mockContentTime.mock.lastCall?.[0].props.list;
    // 0 phrase, 1 its verse, 2 phrase, 3 heading, 4 and 5 similar, 6 source.
    expect(counted()).toBe('shared_phrases');
    act(() => mockShow(1, 2, 3, 4));
    expect(counted()).toBe('both');
    act(() => mockShow(3, 4, 5, 6));
    expect(counted()).toBe('similar_wording');
    // Opening the second phrase puts its verses at the same places.
    act(() => mockShow(2, 3, 4));
    expect(counted()).toBe('both');
    press('Found in 3 verses');
    expect(counted()).toBe('shared_phrases');
  });

  it('opens a tapped verse', () => {
    mockShared = {...SHARED, pairs: PAIRS};
    render();
    press('20:70 · Taha');
    expect(onOpenVerse).toHaveBeenCalledWith('20:70', 42);
  });

  it('draws and marks the words of another rewayah', () => {
    mockShared = {...SHARED, pairs: PAIRS};
    render('warsh');
    expect(texts()).toContain('Hafs 20:70 · Taha');
    expect(marked(drawn('20:70'))).toEqual(['warsh20:70-3', 'warsh20:70-5']);
  });

  it('leaves a word unmarked that both verses read alike in this rewayah', () => {
    mockShared = {...SHARED, pairs: PAIRS};
    render('shubah');
    expect(tinted(drawn('20:70'))).toEqual([
      'shubah20:70-3 shubah20:70-4 same',
    ]);
    expect(marked(drawn('20:70'))).toEqual(['shubah20:70-3']);
  });

  it('shows the verses without marks when the words could not be loaded, with a retry', () => {
    mockShared = {phrases: [], pairs: PAIRS, sources: ['Quran Foundation']};
    mockWordsLoaded = false;
    render();
    expect(mockSkia.map(props => props.text)).toContain('bundled-20:70');
    for (const props of mockSkia) {
      expect(props.highlightRanges).toBeUndefined();
      expect(props.markRanges).toBeUndefined();
    }
    press('Try again');
    expect(mockRetry).toHaveBeenCalledTimes(1);
    mockSkia = [];
    mockWordsLoaded = true;
    act(() => mockCacheChanged());
    expect(marked(drawn('20:70'))).toEqual(['20:70-3', '20:70-5']);
  });
});
