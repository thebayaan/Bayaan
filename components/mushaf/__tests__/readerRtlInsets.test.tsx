// @ai-generated
/**
 * TECH_DEBT #386 (issue #902): in the Arabic UI, landscape, the reader put
 * the physical side insets on the wrong side. `getMushafLayout()` and the
 * safe area give PHYSICAL left and right insets, but React Native reads the
 * `left` style keys as the start side (the physical right) in a tree laid out
 * right to left (`swapLeftAndRightInRTL(true)`).
 *
 * Pixel 3, release 3.2.5 (4644), Arabic, 3-button navigation, page 50: in
 * rotation 1 (the bar on the right) each of the four modes drew its text
 * under the bar and left a blank 132 px strip on the left; rotation 3 was the
 * mirror image. Evidence: ~/qariah-releases/evidence/auto-2026-11-16/lane-a/.
 *
 * These tests render the readers under RTL with a side inset and check the
 * style key that gets it. The two Skia views draw in physical coordinates, so
 * they take `direction: 'ltr'` (checked in the source).
 */
import {readFileSync} from 'fs';
import {join} from 'path';
import React, {act} from 'react';
import {ScrollView, StyleSheet} from 'react-native';
import TestRenderer from 'react-test-renderer';

const mockInsets = {top: 24, bottom: 0, left: 0, right: 0};
const mockRtl = {value: false};

interface MockFlashListProps {
  data: unknown[];
  renderItem: (info: {item: unknown; index: number}) => React.ReactNode;
  contentContainerStyle?: {paddingHorizontal?: number};
  style?: {direction?: string; marginLeft?: number; marginRight?: number};
  scrollsToTop?: boolean;
}

const mockRecorded = {
  dividerWidths: [] as number[],
  flashList: null as MockFlashListProps | null,
};

jest.mock('@/components/player/v2/PlayerContent/QuranView/VerseItem', () => ({
  VerseItem: () => null,
}));
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/BasmalaHeader',
  () => ({__esModule: true, default: () => null}),
);
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SurahDivider',
  () => ({
    __esModule: true,
    default: (props: {width: number}) => {
      mockRecorded.dividerWidths.push(props.width);
      return null;
    },
  }),
);
jest.mock('@/components/mushaf/PageEdgeDecoration', () => ({
  __esModule: true,
  default: () => null,
  EDGE_BORDER_RADIUS: 40,
  EDGE_HORIZONTAL_INSET: 4,
}));
jest.mock('@shopify/flash-list', () => {
  const ReactActual = jest.requireActual('react');
  const FlashList = ReactActual.forwardRef(
    (props: MockFlashListProps, _ref: unknown) => {
      mockRecorded.flashList = props;
      return ReactActual.createElement(
        ReactActual.Fragment,
        null,
        props.data
          .slice(0, 3)
          .map((item: unknown, index: number) =>
            ReactActual.createElement(
              ReactActual.Fragment,
              {key: index},
              props.renderItem({item, index}),
            ),
          ),
      );
    },
  );
  return {FlashList};
});
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => mockInsets,
}));
// The direction of each tree, set by each test.
jest.mock('@/components/mushaf/readerSideInsets', () => ({
  ...jest.requireActual('@/components/mushaf/readerSideInsets'),
  pagerTreeIsRTL: () => mockRtl.value,
  screenTreeIsRTL: () => mockRtl.value,
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => null,
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: true},
}));
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/mushaf/DigitalKhattDataService', () => {
  const actual = jest.requireActual(
    '@/services/mushaf/DigitalKhattDataService',
  );
  const {createFakeDKService} = jest.requireActual(
    '@/services/mushaf/__fixtures__/rewayahOverlayFixture',
  );
  const service = createFakeDKService(actual.BASMALLAH_TEXT);
  return {
    ...actual,
    digitalKhattDataService: Object.assign(service, {
      getRewayahLoadState: () => 'loaded',
      ensureRewayahLoaded: async () => undefined,
    }),
  };
});
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: jest
    .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
    .verseUnitsServiceStub({peek: () => null}),
}));
jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {getThemeForVerse: () => undefined},
}));
jest.mock('@/utils/translationLookup', () => ({
  ...jest.requireActual('@/utils/translationLookup'),
  getTranslationName: () => 'Translation',
}));
jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      loadAnnotationsForSurah: () => undefined,
    })),
  };
});
jest.mock('@/store/tajweedStore', () => {
  const {create} = jest.requireActual('zustand');
  return {useTajweedStore: create(() => ({indexedTajweedData: null}))};
});
// mushafPlayerStore's playback dependencies (not exercised here)
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/audio/AudioCoordinator', () => ({
  audioCoordinator: {mushafWillPlay: jest.fn(), sourceDidStop: jest.fn()},
}));
jest.mock('@/data/reciterData', () => ({RECITERS: []}));
jest.mock('@/services/timestamps/TimestampService', () => ({
  timestampService: {getTimestampsForSurah: async () => null},
}));
jest.mock('@/services/timestamps/TimestampFetchService', () => ({
  timestampFetchService: {hasSurah: () => true, hasSource: () => true},
}));

import ContinuousListView from '@/components/mushaf/reading/ContinuousListView';
import ReadingPageView from '@/components/mushaf/reading/ReadingPageView';
import {
  PAGE_PADDING_HORIZONTAL,
  getMushafLayout,
} from '@/components/mushaf/constants';
import {sideInsetsFor} from '@/components/mushaf/readerSideInsets';
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
import {mushafVerseMapService} from '@/services/mushaf/MushafVerseMapService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {moderateScale} from '@/utils/scale';
import type {FakeDKService} from '@/services/mushaf/__fixtures__/rewayahOverlayFixture';
import {
  fixtureLines,
  fixtureWords,
} from '@/services/mushaf/__fixtures__/verseUnitPages';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const dk = digitalKhattDataService as unknown as FakeDKService;

beforeAll(() => {
  dk.loadData({
    rewayah: 'hafs',
    words: fixtureWords('hafs'),
    lines: fixtureLines(),
  });
  useMushafSettingsStore.setState({rewayah: 'hafs', mushafRenderer: 'dk_v2'});
});

afterAll(() => mushafVerseMapService.clear());

// Pixel 3 in landscape (dp), the 3-button navigation bar on one side.
const W = 2160 / 2.75;
const H = 1080 / 2.75;
const NAV_BAR = 48;

const landscape = (left: number, right: number) =>
  getMushafLayout({
    width: W,
    height: H,
    isTablet: false,
    insets: {top: 24, bottom: 0, left, right},
    // The trunk reads the side insets from `sideInsets` (main.tsx passes them).
    sideInsets: {left, right},
  });

const mounted: TestRenderer.ReactTestRenderer[] = [];
afterEach(() => {
  act(() => {
    for (const r of mounted.splice(0)) r.unmount();
  });
});

const flat = (node: TestRenderer.ReactTestInstance) =>
  StyleSheet.flatten(node.props.style) ?? {};

beforeEach(() => {
  mockRecorded.dividerWidths = [];
  mockRecorded.flashList = null;
  mockRtl.value = false;
  mockInsets.left = 0;
  mockInsets.right = 0;
});

describe('sideInsetsFor', () => {
  it('keeps the sides in a left-to-right tree', () => {
    expect(sideInsetsFor({left: NAV_BAR, right: 0}, false)).toEqual({
      left: NAV_BAR,
      right: 0,
    });
  });

  it('swaps the sides in a right-to-left tree', () => {
    expect(sideInsetsFor({left: NAV_BAR, right: 0}, true)).toEqual({
      left: 0,
      right: NAV_BAR,
    });
  });
});

describe('List + Horizontal (ReadingPageView) in landscape', () => {
  function renderPage(
    metrics: ReturnType<typeof landscape>,
    isBookLayout: boolean,
  ): TestRenderer.ReactTestRenderer {
    let r = {} as TestRenderer.ReactTestRenderer;
    act(() => {
      r = TestRenderer.create(
        <ReadingPageView
          pageNumber={1}
          textColor="#111111"
          surahLabel="Al-Fatihah"
          juzLabel="Juz 1"
          pageLabel="1"
          labelColor="#666666"
          borderColor="#cccccc"
          cardColor="#ffffff"
          bgColor="#fafafa"
          isBookLayout={isBookLayout}
          metrics={metrics}
        />,
      );
    });
    mounted.push(r);
    return r;
  }
  const pad = PAGE_PADDING_HORIZONTAL + 8;
  const padding = (r: TestRenderer.ReactTestRenderer) => {
    const style = r.root.find(n => (n.type as unknown) === ScrollView).props
      .contentContainerStyle;
    return {left: style.paddingLeft, right: style.paddingRight};
  };

  it('English, the bar on the left (rotation 3): the left key gets it', () => {
    const r = renderPage(landscape(NAV_BAR, 0), false);
    expect(padding(r)).toEqual({left: pad + NAV_BAR, right: pad});
  });

  it('Arabic, the bar on the left (rotation 3): the right key (the physical left in RTL) gets it', () => {
    mockRtl.value = true;
    const r = renderPage(landscape(NAV_BAR, 0), false);
    expect(padding(r)).toEqual({left: pad, right: pad + NAV_BAR});
  });

  it('Arabic, the bar on the right (rotation 1): the left key (the physical right in RTL) gets it', () => {
    mockRtl.value = true;
    const r = renderPage(landscape(0, NAV_BAR), false);
    expect(padding(r)).toEqual({left: pad + NAV_BAR, right: pad});
  });

  it('Arabic, book layout: the card and the edge strips move with it', () => {
    mockRtl.value = true;
    const r = renderPage(landscape(0, NAV_BAR), true);
    // The edge strips layer: absolute, inset by the cutouts.
    const strips = r.root.find(
      n => n.props.pointerEvents === 'none' && flat(n).position === 'absolute',
    );
    expect(flat(strips)).toMatchObject({left: NAV_BAR, right: 0});
  });
});

describe('List + Vertical (ContinuousListView) on a phone', () => {
  function renderList() {
    act(() => {
      mounted.push(
        TestRenderer.create(
          <ContinuousListView
            textColor="#111111"
            labelColor="#666666"
            borderColor="#cccccc"
            initialPage={1}
          />,
        ),
      );
    });
  }

  it('reads the side insets: the bar on the left in English', () => {
    mockInsets.left = NAV_BAR;
    renderList();
    expect(mockRecorded.flashList?.style).toMatchObject({
      direction: 'ltr',
      marginLeft: NAV_BAR,
      marginRight: 0,
    });
  });

  it('puts the inset on its own side in Arabic (the bar on the right)', () => {
    mockRtl.value = true;
    mockInsets.right = NAV_BAR;
    renderList();
    expect(mockRecorded.flashList?.style).toMatchObject({
      direction: 'rtl',
      marginLeft: NAV_BAR,
      marginRight: 0,
    });
  });

  it('narrows the rows by the inset', () => {
    mockInsets.right = NAV_BAR;
    renderList();
    expect(mockRecorded.dividerWidths[0]).toBeCloseTo(
      750 - moderateScale(8) * 2 - NAV_BAR,
    );
  });

  it('is unchanged in portrait (no side insets)', () => {
    renderList();
    expect(mockRecorded.flashList?.style).toMatchObject({
      marginLeft: 0,
      marginRight: 0,
    });
  });
});

describe('the Skia views draw in physical coordinates', () => {
  const read = (...parts: string[]) =>
    readFileSync(join(__dirname, '..', ...parts), 'utf8');

  it('Mushaf + Horizontal: the landscape page pads by pageOffsetX in an LTR container', () => {
    const source = read('main.tsx');
    const start = source.indexOf('paddingLeft: metrics.pageOffsetX');
    expect(start).toBeGreaterThan(-1);
    const block = source.slice(start, source.indexOf('}}', start));
    expect(block).toMatch(/direction: 'ltr'/);
  });

  it('Mushaf + Vertical: the canvas margin counts from the left of an LTR view', () => {
    const source = read('skia', 'ContinuousMushafView.tsx');
    const start = source.indexOf('height: canvasHeight,');
    expect(start).toBeGreaterThan(-1);
    const block = source.slice(start, source.indexOf('}}', start));
    expect(block).toMatch(/direction: 'ltr'/);
  });

  it('the reader header and bottom bar swap the insets with the direction they set', () => {
    const source = read('main.tsx');
    expect(source).toMatch(
      /const chromeSides = sideInsetsFor\(insets, screenTreeIsRTL\(\)\)/,
    );
    expect(source.match(/paddingLeft: insets\.left/g)).toBeNull();
    expect(
      source.match(/direction: screenTreeIsRTL\(\) \? 'rtl' : 'ltr'/g),
    ).toHaveLength(2);
  });
});
