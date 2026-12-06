// @ai-generated
/**
 * Integration render tests for WBWContent + WBWVerseView multi-language WBW:
 * - Non-blocking initial render (shows bundled English fallback immediately
 *   while on-demand chapter fetch is in flight, then smoothly updates to
 *   localized glosses when the surah arrives)
 * - Per-language RTL `writingDirection: 'rtl'` for Urdu (`ur`) and Persian (`fa`)
 * - LTR `writingDirection: 'ltr'` for Indonesian (`id`), Bengali (`bn`), and
 *   English fallback (never flips English fallback text into RTL while offline!)
 * - System font fallback (`fontFamily: undefined`) for Indic scripts (`bn`)
 * - Arabic (`ar`) stays completely untouched with 0 network requests
 * - Skia `measureTextWidth` uses `TextDirection.RTL` + `PlexSansArabicSemiBold`
 *   for RTL glosses
 */

import path from 'path';
import React, {act} from 'react';
import {StyleSheet, Text} from 'react-native';
import TestRenderer from 'react-test-renderer';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';
import {registerAssetFile, resetDatabases} from '@/test-utils/mockExpoSqlite';

jest.mock(
  'expo-sqlite',
  () => require('@/test-utils/mockExpoSqlite').expoSqliteModule,
);

const skiaMakeCalls: Array<{
  style: {textDirection: number};
  fontFamilies: string[][];
  texts: string[];
}> = [];

jest.mock('@shopify/react-native-skia', () => ({
  Canvas: () => null,
  Paragraph: () => null,
  Skia: {
    Color: (c: string) => c,
    ParagraphBuilder: {
      Make: (style: {textDirection: number}) => {
        const entry = {
          style,
          fontFamilies: [] as string[][],
          texts: [] as string[],
        };
        skiaMakeCalls.push(entry);
        return {
          pushStyle: (s: {fontFamilies?: string[]}) => {
            if (s.fontFamilies) entry.fontFamilies.push(s.fontFamilies);
          },
          addText: (t: string) => {
            entry.texts.push(t);
          },
          pop: () => undefined,
          build: () => ({
            layout: () => undefined,
            getLongestLine: () => 48,
            getHeight: () => 28,
            dispose: () => undefined,
          }),
        };
      },
    },
  },
  TextHeightBehavior: {DisableAll: 0},
  TextDirection: {RTL: 0, LTR: 1},
}));

jest.mock('@/components/sheets/verse-actions/sheetGestures', () => ({
  SheetScrollView: ({children}: {children: React.ReactNode}) => children,
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        textTertiary: '#888888',
      },
    },
  }),
}));

jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: false},
}));

jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => null,
}));

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    initialized: true,
    isRewayahReady: () => true,
    subscribeCacheChanges: () => () => undefined,
  },
}));

jest.mock('@/hooks/useRewayahWords', () => ({
  useRewayahWords: (verseKey: string) => ({
    words: [
      {text: 'بِسْمِ', verseKey, wordPositionInVerse: 1},
      {text: 'ٱللَّهِ', verseKey, wordPositionInVerse: 2},
      {text: 'ٱلرَّحْمَـٰنِ', verseKey, wordPositionInVerse: 3},
      {text: 'ٱلرَّحِيمِ', verseKey, wordPositionInVerse: 4},
      {text: '۝١', verseKey, wordPositionInVerse: 5},
    ],
    status: 'ready',
  }),
}));

jest.mock('@/utils/haptics', () => ({mediumHaptics: jest.fn()}));
jest.mock('@/services/mushaf/TajweedAlignmentService', () => ({
  alignWordTajweed: () => null,
  detectWordTafkhim: () => null,
}));
jest.mock('@/services/mushaf/AllahNameHighlightService', () => ({
  wordContainsAllahName: () => false,
}));
jest.mock('@/utils/skiaTextWeight', () => ({
  createTextStrokePaint: () => undefined,
  getArabicTextWeightStrokeWidth: () => 0,
}));
jest.mock('@/utils/skiaDeferredDispose', () => ({
  disposeAfterPendingDraws: () => undefined,
}));

import {WBWContent} from '@/components/sheets/verse-actions/WBWContent';
import {WBWVerseView} from '@/components/player/v2/PlayerContent/QuranView/WBWVerseView';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {wbwDataService} from '../WBWDataService';

declare const global: {
  IS_REACT_ACT_ENVIRONMENT?: boolean;
  fetch: typeof fetch;
};
global.IS_REACT_ACT_ENVIRONMENT = true;

const WBW_EN_DB = path.join(__dirname, '../../../data/wbw/wbw-en.db');
const originalFetch = global.fetch;

function fatihaPayload(glosses: string[]) {
  return {
    verses: [
      {
        verse_key: '1:1',
        words: glosses.map((text, idx) => ({
          position: idx + 1,
          char_type_name: 'word',
          translation: {text},
        })),
      },
    ],
    pagination: {total_pages: 1},
  };
}

function requireRenderer(
  tree: TestRenderer.ReactTestRenderer | null,
): TestRenderer.ReactTestRenderer {
  if (!tree) throw new Error('Renderer was not mounted');
  return tree;
}

function findTextByContent(
  tree: TestRenderer.ReactTestRenderer | null,
  value: string,
) {
  return requireRenderer(tree).root.find(
    node => (node.type as unknown) === Text && node.props.children === value,
  );
}

let renderer: TestRenderer.ReactTestRenderer | null = null;

beforeEach(async () => {
  await resetDatabases();
  await wbwDataService.resetForTesting();
  skiaMakeCalls.length = 0;

  registerAssetFile(require('../../../data/wbw/wbw-en.db'), WBW_EN_DB);
  await wbwDataService.initialize();

  useMushafSettingsStore.setState({
    wbwShowTranslation: true,
    wbwShowTransliteration: false,
    showTajweed: false,
    showAllahNameHighlight: false,
  });
});

afterEach(async () => {
  act(() => renderer?.unmount());
  renderer = null;
  global.fetch = originalFetch;
  await wbwDataService.resetForTesting();
  await resetDatabases();
});

describe('WBWContent multi-language rendering & RTL glosses', () => {
  it('renders bundled fallback immediately without blocking, then updates to Urdu with writingDirection="rtl"', async () => {
    let resolveFetch!: (value: unknown) => void;
    const deferredFetch = jest.fn(
      () =>
        new Promise(resolve => {
          resolveFetch = resolve;
        }),
    );
    global.fetch = deferredFetch as unknown as typeof fetch;

    wbwDataService.setLanguageOverride('ur');

    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      // Let local SQLite microtasks settle while fetch is still pending
      await Promise.resolve();
      await Promise.resolve();
    });

    // Non-blocking initial render: bundled English fallback is visible in LTR!
    const fallbackNode = findTextByContent(renderer, 'In (the) name');
    expect(StyleSheet.flatten(fallbackNode.props.style)).toMatchObject({
      writingDirection: 'ltr',
    });
    expect(deferredFetch).toHaveBeenCalledTimes(1);

    // Resolve the on-demand Quran.com v4 Urdu chapter fetch
    await act(async () => {
      resolveFetch({
        ok: true,
        status: 200,
        json: async () =>
          fatihaPayload([
            'ساتھ نام',
            'اللہ کے',
            'جو بے حد مہربان ہے',
            'بار بار رحم فرمانے والا ہے',
          ]),
      });
      await new Promise(r => setTimeout(r, 20));
    });

    // Seamlessly updated to Urdu with RTL writingDirection!
    const urduNode = findTextByContent(renderer, 'ساتھ نام');
    expect(StyleSheet.flatten(urduNode.props.style)).toMatchObject({
      writingDirection: 'rtl',
    });
    const allahNode = findTextByContent(renderer, 'اللہ کے');
    expect(StyleSheet.flatten(allahNode.props.style)).toMatchObject({
      writingDirection: 'rtl',
    });
  });

  it('applies writingDirection="rtl" for Persian (fa) WBW glosses', async () => {
    global.fetch = jest.fn(async () => ({
      ok: true,
      status: 200,
      json: async () => fatihaPayload(['به نام', 'خداوند', 'بخشنده', 'مهربان']),
    })) as unknown as typeof fetch;

    wbwDataService.setLanguageOverride('fa');
    await wbwDataService.ensureChapterLoaded(1, 'fa');

    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      await new Promise(r => setTimeout(r, 10));
    });

    const faNode = findTextByContent(renderer, 'به نام');
    expect(StyleSheet.flatten(faNode.props.style)).toMatchObject({
      writingDirection: 'rtl',
    });
  });

  it('keeps LTR writingDirection for Indonesian (id) and uses system font fallback for Bengali (bn)', async () => {
    global.fetch = jest.fn(async (url: string) => ({
      ok: true,
      status: 200,
      json: async () =>
        String(url).includes('language=id')
          ? fatihaPayload([
              'dengan nama',
              'Allah',
              'Maha Pengasih',
              'Maha Penyayang',
            ])
          : fatihaPayload(['নামে', 'আল্লাহ (র)', 'পরম করুণাময়', 'অসীম দয়ালু']),
    })) as unknown as typeof fetch;

    // Indonesian (Latin LTR)
    wbwDataService.setLanguageOverride('id');
    await wbwDataService.ensureChapterLoaded(1, 'id');
    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      await new Promise(r => setTimeout(r, 10));
    });

    const idNode = findTextByContent(renderer, 'dengan nama');
    expect(StyleSheet.flatten(idNode.props.style)).toMatchObject({
      writingDirection: 'ltr',
      fontFamily: 'Manrope-Regular',
    });

    // Switch to Bengali (Indic LTR -> OS system font fallback)
    act(() => renderer?.unmount());
    renderer = null;
    wbwDataService.setLanguageOverride('bn');
    await wbwDataService.ensureChapterLoaded(1, 'bn');
    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      await new Promise(r => setTimeout(r, 10));
    });

    const bnNode = findTextByContent(renderer, 'নামে');
    const bnStyle = StyleSheet.flatten(bnNode.props.style);
    expect(bnStyle.writingDirection).toBe('ltr');
    expect(bnStyle.fontFamily).toBeUndefined();
  });

  it('keeps English LTR fallback cleanly when Urdu fetch fails offline', async () => {
    const warnSpy = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    global.fetch = jest.fn(async () => {
      throw new Error('Offline');
    }) as unknown as typeof fetch;

    wbwDataService.setLanguageOverride('ur');
    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      await new Promise(r => setTimeout(r, 20));
    });

    const fallbackNode = findTextByContent(renderer, 'In (the) name');
    expect(StyleSheet.flatten(fallbackNode.props.style)).toMatchObject({
      writingDirection: 'ltr',
    });
    warnSpy.mockRestore();
  });

  it('does not fetch when language is Arabic (ar)', async () => {
    const fetchMock = jest.fn();
    global.fetch = fetchMock as unknown as typeof fetch;

    wbwDataService.setLanguageOverride('ar');
    await act(async () => {
      renderer = TestRenderer.create(
        <WBWContent
          surahNumber={1}
          ayahNumber={1}
          rewayah="hafs"
          onBack={() => undefined}
        />,
      );
      await new Promise(r => setTimeout(r, 10));
    });

    expect(fetchMock).not.toHaveBeenCalled();
    const node = findTextByContent(renderer, 'In (the) name');
    expect(StyleSheet.flatten(node.props.style)).toMatchObject({
      writingDirection: 'ltr',
    });
  });

  it('uses TextDirection.RTL and PlexSansArabicSemiBold in Skia layout measurement for Urdu glosses', async () => {
    global.fetch = jest.fn(async () => ({
      ok: true,
      status: 200,
      json: async () =>
        fatihaPayload([
          'ساتھ نام',
          'اللہ کے',
          'جو بے حد مہربان ہے',
          'بار بار رحم فرمانے والا ہے',
        ]),
    })) as unknown as typeof fetch;

    wbwDataService.setLanguageOverride('ur');
    await wbwDataService.getVerseWords('1:1');

    await act(async () => {
      renderer = TestRenderer.create(
        <WBWVerseView
          verseKey="1:1"
          textColor="#111111"
          arabicFontSize={24}
          dkFontFamily="DigitalKhattV2"
          fontMgr={{} as SkTypefaceFontProvider}
          showTranslation
          showTransliteration={false}
          onWordPress={() => undefined}
          selectedWordPosition={null}
          showTajweed={false}
          indexedTajweedData={null}
          rewayah="hafs"
        />,
      );
    });

    const measured = requireRenderer(renderer).root.find(
      node => typeof node.props.onLayout === 'function',
    );
    await act(async () => {
      measured.props.onLayout({nativeEvent: {layout: {width: 400}}});
    });

    const urduMeasureCall = skiaMakeCalls.find(c =>
      c.texts.includes('ساتھ نام'),
    );
    expect(urduMeasureCall).toBeDefined();
    if (!urduMeasureCall) throw new Error('Expected Urdu Skia measure call');
    expect(urduMeasureCall.style.textDirection).toBe(0); // TextDirection.RTL
    expect(urduMeasureCall.fontFamilies[0]).toContain('PlexSansArabicSemiBold');

    // Rendered Skia overlay text also carries writingDirection: 'rtl'
    const urduOverlay = findTextByContent(renderer, 'ساتھ نام');
    expect(StyleSheet.flatten(urduOverlay.props.style)).toMatchObject({
      writingDirection: 'rtl',
    });
  });
});
