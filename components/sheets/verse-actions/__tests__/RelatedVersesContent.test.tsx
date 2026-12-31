// @ai-generated
/**
 * The Related Verses screen of the verse actions sheet: the installed
 * related verses by topic and heading, each with its Hafs reference and its
 * text in the sheet's rewayah. Placeholder texts, not Quran text.
 */
import React, {act} from 'react';
import {ActivityIndicator, Text} from 'react-native';
import TestRenderer from 'react-test-renderer';
import type {RelatedVerses} from '@/services/content/relatedVersesInstaller';

interface SkiaProps {
  text?: string;
  width: number;
  fontFamily: string;
}
const mockSkia: SkiaProps[] = [];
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
jest.mock('@shopify/flash-list', () => {
  const ReactActual = jest.requireActual('react');
  return {
    FlashList: (props: {
      data: {key: string}[];
      renderItem: (info: {item: unknown; index: number}) => unknown;
      ListHeaderComponent?: React.ReactNode;
    }) =>
      ReactActual.createElement(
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
      ),
  };
});
jest.mock('../sheetGestures');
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
let mockRelated: RelatedVerses | undefined;
jest.mock('@/hooks/useRelatedVerses', () => ({
  useRelatedVerses: () => mockRelated,
}));
const mockRetry = jest.fn();
let mockText: {status: string; retry: () => void};
jest.mock('@/components/share/useRewayahVerseTexts', () => ({
  useRewayahVerseTexts: () => mockText,
}));
let mockPage: number | null = 42;
let mockWordsLoaded = true;
const mockLoad = jest.fn(async (..._args: unknown[]) => undefined);
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    getVerseText: (key: string, rewayah: string) => `${rewayah}-${key}`,
    getPageForVerse: () => mockPage,
    isRewayahReady: () => mockWordsLoaded,
    ensureRewayahLoaded: (...args: unknown[]) => mockLoad(...args),
  },
}));

jest.mock('@/services/quran/quranText', () => ({
  hafsText: (key: string) => `bundled-${key}`,
}));

import {RelatedVersesContent} from '../RelatedVersesContent';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const RELATED: RelatedVerses = {
  topics: [
    {
      key: 't1',
      name: 'Allah',
      sections: [
        {key: 'g1', heading: null, spans: [{surah: 3, from: 2, to: 2}]},
        {
          key: 'g2',
          heading: 'The Sustainer',
          spans: [{surah: 26, from: 100, to: 103}],
        },
      ],
    },
    {
      key: 't2',
      name: 'Sleep',
      sections: [
        {
          key: 'g3',
          heading: null,
          spans: Array.from({length: 25}, (_, i) => ({
            surah: 2,
            from: i + 1,
            to: i + 1,
          })),
        },
      ],
    },
  ],
  sources: ['The Index, via Quran Foundation'],
};

let renderer: TestRenderer.ReactTestRenderer;
const onOpenVerse = jest.fn();

function render(rewayah: 'hafs' | 'warsh' = 'hafs') {
  act(() => {
    renderer = TestRenderer.create(
      <RelatedVersesContent
        verseKey="2:255"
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

function press(label: string) {
  const target = renderer.root
    .findAll(
      n =>
        typeof n.props.onPress === 'function' &&
        n.findAll(child => child.props.children === label).length > 0,
    )
    .pop();
  if (!target) throw new Error(`nothing to press for ${label}`);
  act(() => target.props.onPress());
}

beforeEach(() => {
  mockSkia.length = 0;
  mockRelated = RELATED;
  mockText = {status: 'ready', retry: mockRetry};
  mockPage = 42;
  mockWordsLoaded = true;
  jest.clearAllMocks();
});
afterEach(() => act(() => renderer.unmount()));

it('lists the verses by topic and heading, and credits the source', () => {
  render();
  expect(texts().slice(0, 7)).toEqual([
    'Allah',
    "3:2 · Ali 'Imran",
    'The Sustainer',
    "26:100-103 · Ash-Shu'ara",
    '…',
    'Sleep',
    '2:1 · Al-Baqarah',
  ]);
  expect(texts().at(-1)).toBe('Source: The Index, via Quran Foundation');
});

it('draws at most three verses of a range, inside the card', () => {
  render();
  const drawn = mockSkia.map(props => props.text);
  expect(drawn).toContain('hafs-3:2');
  const range = drawn.find(text => text?.includes('26:100'));
  expect(range).toContain('26:102');
  expect(range).not.toContain('26:103');
  for (const {width} of mockSkia) expect(width).toBeLessThan(300);
});

it('shows 20 verses of a heading, then all, then 20 again', () => {
  render();
  expect(texts()).toContain('2:20 · Al-Baqarah');
  expect(texts()).not.toContain('2:21 · Al-Baqarah');
  press('+5 more');
  expect(texts()).toContain('2:25 · Al-Baqarah');
  press('Show less');
  expect(texts()).not.toContain('2:21 · Al-Baqarah');
});

it('opens the first verse of a tapped card', () => {
  render();
  press("26:100-103 · Ash-Shu'ara");
  expect(onOpenVerse).toHaveBeenCalledWith('26:100', 42);
  mockPage = null;
  onOpenVerse.mockClear();
  press("3:2 · Ali 'Imran");
  expect(onOpenVerse).not.toHaveBeenCalled();
});

it('names Hafs references and draws the rewayah in another rewayah', () => {
  render('warsh');
  expect(texts()).toContain("Hafs 26:100-103 · Ash-Shu'ara");
  expect(mockSkia.every(props => props.text?.startsWith('warsh-'))).toBe(true);
});

it('says so while the text loads, and offers a retry when it cannot', () => {
  mockText = {status: 'loading', retry: mockRetry};
  render('warsh');
  expect(mockSkia).toHaveLength(0);
  expect(texts()).toContain("Hafs 3:2 · Ali 'Imran");
  expect(texts()[0]).toContain('Warsh');
  act(() => renderer.unmount());
  mockText = {status: 'error', retry: mockRetry};
  render('warsh');
  press('Try again');
  expect(mockRetry).toHaveBeenCalledTimes(1);
  expect(mockLoad).toHaveBeenCalledWith('warsh', {retry: true});
});

it('draws the bundled Hafs text when the Hafs words could not be loaded', () => {
  mockWordsLoaded = false;
  render();
  expect(mockSkia.map(props => props.text)).toContain('bundled-3:2');
});

it('counts reading time only while verses are listed', () => {
  render();
  expect(mockContentTime).toHaveBeenLastCalledWith({
    name: 'related_verses_reading_time',
    props: {ayah_key: '2:255'},
  });
  act(() => renderer.unmount());
  mockRelated = undefined;
  render();
  expect(all(ActivityIndicator)).toHaveLength(1);
  expect(mockContentTime).toHaveBeenLastCalledWith(null);
  act(() => renderer.unmount());
  mockRelated = {topics: [], sources: []};
  render();
  expect(texts()).toEqual(['No related verses found for this ayah.']);
  expect(mockContentTime).toHaveBeenLastCalledWith(null);
});
