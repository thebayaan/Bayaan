// @ai-generated
/**
 * The verse sheet's lists when the Hafs words could not be loaded. The mushaf
 * fonts have no glyph for some signs of the bundled Hafs text, so a list must
 * not draw it: it shows references only until a retry has loaded the words.
 * The hooks and the page layout are the real ones. Placeholder texts, not
 * Quran text.
 */
import React, {act} from 'react';
import {Text} from 'react-native';
import TestRenderer from 'react-test-renderer';
import type {SharedWording} from '@/hooks/useSharedPhrases';
import type {RelatedVerses} from '@/services/content/relatedVersesInstaller';

const mockDrawn: string[] = [];
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => ({
    __esModule: true,
    default: ({text}: {text: string}) => {
      mockDrawn.push(text);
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
jest.mock('@/hooks/useQfContentTime', () => ({
  useQfContentTime: () => undefined,
  useSheetFront: () => () => true,
}));
const mockRelated: RelatedVerses = {
  topics: [
    {
      key: 't1',
      name: 'Allah',
      sections: [
        {
          key: 'g1',
          heading: null,
          spans: [
            {surah: 3, from: 2, to: 2},
            {surah: 26, from: 100, to: 103},
          ],
        },
      ],
    },
  ],
  sources: ['The Index'],
};
jest.mock('@/hooks/useRelatedVerses', () => ({
  useRelatedVerses: () => mockRelated,
}));
const mockPhrases: SharedWording = {
  phrases: [
    {
      key: 'p1',
      ranges: [{from: 1, to: 2}],
      verseCount: 2,
      verses: [{verseKey: '8:3', ranges: [{from: 2, to: 3}]}],
    },
    {
      key: 'p2',
      ranges: [{from: 2, to: 3}],
      verseCount: 3,
      verses: [
        {verseKey: '8:3', ranges: [{from: 1, to: 2}]},
        {verseKey: '22:35', ranges: [{from: 1, to: 2}]},
      ],
    },
  ],
  pairs: [],
  sources: ['The Index'],
};
let mockShared: SharedWording;
jest.mock('@/hooks/useSharedPhrases', () => ({
  useSharedPhrases: () => mockShared,
}));
jest.mock('@/services/quran/quranText', () => ({
  hafsText: (key: string) => `bundled-${key}`,
}));

// The mushaf's own Hafs words, as DigitalKhattDataService has them: a failed
// load stays failed until one with `retry`, and no page is known without them.
let mockState: 'error' | 'loading' | 'ready';
let mockFinish: ((loaded: boolean) => void) | undefined;
jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const listeners = new Set<() => void>();
  let version = 0;
  const set = (state: typeof mockState) => {
    mockState = state;
    version += 1;
    listeners.forEach(listener => listener());
  };
  let loading: Promise<void> | undefined;
  return {
    digitalKhattDataService: {
      subscribeCacheChanges: (listener: () => void) => {
        listeners.add(listener);
        return () => listeners.delete(listener);
      },
      getCacheVersion: () => version,
      retainRewayah: () => () => undefined,
      isRewayahReady: () => mockState === 'ready',
      getRewayahLoadState: () => mockState,
      ensureRewayahLoaded: (_: string, options?: {retry?: boolean}) => {
        if (mockState === 'error') {
          if (!options?.retry) return Promise.reject(new Error('failed'));
          loading = new Promise((resolve, reject) => {
            mockFinish = loaded => {
              set(loaded ? 'ready' : 'error');
              if (loaded) resolve();
              else reject(new Error('failed again'));
            };
          });
          set('loading');
        }
        return loading;
      },
      getVerseText: (key: string) => (mockState === 'ready' ? key : ''),
      // Three words a verse: "2:3-1" to "2:3-3".
      getVerseWords: (key: string) =>
        (mockState === 'ready' ? [1, 2, 3] : []).map(word => ({
          text: `${key}-${word}`,
          wordPositionInVerse: word,
        })),
      getPageForVerse: () => (mockState === 'ready' ? 42 : undefined),
    },
  };
});

import {RelatedVersesContent} from '../RelatedVersesContent';
import {SharedPhrasesContent} from '../SharedPhrasesContent';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer;
const onOpenVerse = jest.fn();

async function render(screen: React.JSX.Element) {
  await act(async () => {
    renderer = TestRenderer.create(screen);
  });
  const [list] = renderer.root.findAll(
    n => typeof n.type === 'string' && !!n.props.onLayout,
  );
  await act(async () =>
    list.props.onLayout({nativeEvent: {layout: {width: 300}}}),
  );
}

const texts = () =>
  renderer.root
    .findAll(node => (node.type as unknown) === Text)
    .map(node => [node.props.children].flat().join(''));

const button = (label: string) => {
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
const press = (label: string) => act(async () => button(label).props.onPress());
const finishLoad = (loaded: boolean) => act(async () => mockFinish?.(loaded));

/** The failed state, a retry that fails too, and one that loads the words. */
async function expectNoTextUntilLoaded(loaded: string) {
  const failed = "Couldn't load the Hafs text.";
  expect(texts()[0]).toBe(failed);
  await press('Try again');
  expect(texts()[0]).toBe('Loading the Hafs text');
  await finishLoad(false);
  expect(texts()[0]).toBe(failed);
  // Nothing at all was drawn so far, the bundled text included.
  expect(mockDrawn).toEqual([]);
  await press('Try again');
  await finishLoad(true);
  expect(texts()).not.toContain(failed);
  expect(mockDrawn).toContain(loaded);
  expect(mockDrawn.join()).not.toContain('bundled');
}

beforeEach(() => {
  mockDrawn.length = 0;
  mockState = 'error';
  mockShared = mockPhrases;
  jest.clearAllMocks();
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => act(() => renderer.unmount()));

describe('Related Verses', () => {
  const screen = (
    <RelatedVersesContent
      verseKey="2:255"
      rewayah="hafs"
      onOpenVerse={onOpenVerse}
    />
  );

  it('shows references only until a retry has loaded the words', async () => {
    await render(screen);
    expect(texts().slice(2)).toEqual([
      'Allah',
      "3:2 · Ali 'Imran",
      "26:100-103 · Ash-Shu'ara",
      'Source: The Index',
    ]);
    await expectNoTextUntilLoaded('3:2');
  });

  it('still opens a tapped verse, on its page of the mushaf', async () => {
    await render(screen);
    await press("26:100-103 · Ash-Shu'ara");
    expect(onOpenVerse).toHaveBeenCalledWith('26:100', 371);
  });
});

describe('Shared Phrases', () => {
  const screen = (
    <SharedPhrasesContent
      verseKey="2:3"
      rewayah="hafs"
      onOpenVerse={onOpenVerse}
    />
  );

  it('shows references only until a retry has loaded the words', async () => {
    await render(screen);
    expect(texts().slice(2)).toEqual([
      '8:3 · Al-Anfal',
      'Found in 2 verses',
      '8:3 · Al-Anfal',
      '8:3 · Al-Anfal, 22:35 · Al-Hajj',
      'Found in 3 verses',
      'Source: The Index',
    ]);
    expect(button('Found in 3 verses').props.accessibilityLabel).toBe(
      '8:3 · Al-Anfal, 22:35 · Al-Hajj\nFound in 3 verses',
    );
    await expectNoTextUntilLoaded('8:3-1 8:3-2 8:3-3');
    // The phrase as the verse itself writes it, in place of its references.
    expect(mockDrawn).toContain('2:3-1 2:3-2');
    expect(texts()).not.toContain('8:3 · Al-Anfal, 22:35 · Al-Hajj');
  });

  it('still opens a phrase, and a tapped verse on its page', async () => {
    await render(screen);
    await press('Found in 3 verses');
    await press('22:35 · Al-Hajj');
    expect(onOpenVerse).toHaveBeenCalledWith('22:35', 336);
  });
});

describe('Similar Wording', () => {
  const screen = (
    <SharedPhrasesContent
      verseKey="7:120"
      rewayah="hafs"
      onOpenVerse={onOpenVerse}
    />
  );
  beforeEach(() => {
    mockShared = {
      phrases: [],
      pairs: [
        {
          key: 's1',
          verseKey: '20:70',
          ranges: [{from: 1, to: 3}],
          differences: [{kind: 'replaced', positions: [2]}],
          askedDifferences: [{kind: 'replaced', positions: [2]}],
        },
      ],
      sources: ['The Index'],
    };
  });

  it('shows references only until a retry has loaded the words', async () => {
    await render(screen);
    expect(texts().slice(2)).toEqual([
      'Similar Wording',
      '20:70 · Taha',
      'Source: The Index',
    ]);
    await expectNoTextUntilLoaded('20:70-1 20:70-2 20:70-3');
  });

  it('still opens a tapped verse, on its page of the mushaf', async () => {
    await render(screen);
    await press('20:70 · Taha');
    expect(onOpenVerse).toHaveBeenCalledWith('20:70', 316);
  });
});
