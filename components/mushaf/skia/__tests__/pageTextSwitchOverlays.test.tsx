// @ai-generated
/**
 * A mounted mushaf page whose text changes under it (renderer dk_v2 to
 * dk_indopak and back: the Uthmani words, then DigitalKhatt's IndoPak text,
 * on the lines each renderer's pages are set on: the 1421H lines under
 * dk_v2, IndoPak's own under dk_indopak) puts every recitation overlay on
 * the words of the text it draws now: the letters of a word marked as a
 * mistake and its underline, hidden text, and the word flash of a Quran
 * search. So does a rewayah switch. getPageLines returns the same layout
 * array for every text on the same lines, so the pages (SkiaPage, and
 * MushafPageContent in ContinuousMushafView) hand the overlay hooks a fresh
 * array per text: the hooks memo on it.
 *
 * Real DigitalKhattDataService over the bundled DBs (bundledDkSqlite:
 * node:sqlite, Node >= 22.13; skipped without it), and the real pages,
 * SkiaLine and overlay hooks. Skia's ParagraphBuilder is a stand-in that
 * records the colour of every character it is given, and JustService one
 * that lays every line out plainly: the layout plays no part in the
 * overlays' offsets.
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('expo-sqlite', () =>
  jest
    .requireActual('@/services/mushaf/__fixtures__/bundledDkSqlite')
    .bundledDkSqliteModule(),
);
jest.mock('expo-file-system/legacy', () => ({
  documentDirectory: 'file:///data/user/0/app.test/files/',
  readDirectoryAsync: async () => [],
  getInfoAsync: async () => ({exists: false}),
}));

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import Color from 'color';

interface MockParagraph {
  text: string;
  /** The colour of each character, in order. */
  colors: string[];
}
interface MockFlatListProps {
  data: number[];
  renderItem: (info: {item: number; index: number}) => React.ReactNode;
}

// Shared with the mock factories below (read lazily, after module init).
const mockSkia = {paragraphs: [] as MockParagraph[]};

jest.mock('@shopify/react-native-skia', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const makeBuilder = () => {
    const styles: {color?: unknown}[] = [];
    let text = '';
    const colors: string[] = [];
    const builder = {
      pushStyle(style: {color?: unknown}) {
        styles.push(style);
        return builder;
      },
      pop() {
        styles.pop();
        return builder;
      },
      addText(chunk: string) {
        const color = String(styles[styles.length - 1]?.color ?? '');
        for (let i = 0; i < chunk.length; i++) colors.push(color);
        text += chunk;
        return builder;
      },
      build() {
        const paragraph = {
          text,
          colors,
          layout: () => undefined,
          getLongestLine: () => 0,
          getHeight: () => 0,
          getRectsForRange: () => [],
          getGlyphPositionAtCoordinate: () => 0,
          getLineMetrics: () => [],
          dispose: () => undefined,
        };
        mockSkia.paragraphs.push(paragraph);
        return paragraph;
      },
    };
    return builder;
  };
  const Pass = ({children}: {children?: React.ReactNode}) =>
    ReactActual.createElement(ReactActual.Fragment, null, children);
  return {
    Canvas: Pass,
    Group: Pass,
    Paragraph: () => null,
    RoundedRect: () => null,
    Rect: () => null,
    Line: () => null,
    Path: () => null,
    DashPathEffect: () => null,
    vec: (x: number, y: number) => ({x, y}),
    Skia: {
      Color: (color: string) => color,
      ParagraphBuilder: {Make: () => makeBuilder()},
    },
    TextAlign: {Left: 0},
    TextDirection: {RTL: 0},
    TextHeightBehavior: {DisableAll: 3},
    PaintStyle: {Stroke: 1},
    StrokeCap: {Round: 1},
    StrokeJoin: {Round: 1},
  };
});

jest.mock('@/services/mushaf/JustificationService', () => ({
  JustService: {
    getCachedPageLayout: () => undefined,
    getPageLayout: (page: number) => {
      const {
        digitalKhattDataService,
      } = require('@/services/mushaf/DigitalKhattDataService');
      return digitalKhattDataService.getPageLines(page).map(() => ({
        fontFeatures: new Map(),
        simpleSpacing: 100,
        ayaSpacing: 100,
        fontSizeRatio: 1,
      }));
    },
    clearPageLayoutCache: () => undefined,
  },
}));

jest.mock('@/services/mushaf/MushafLayoutCacheService', () => ({
  mushafLayoutCacheService: {
    getPageLayout: () => undefined,
    setPageLayout: () => undefined,
  },
}));

jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {quranCommonTypeface: null},
}));

jest.mock('@/hooks/useMushafFontMgr', () => {
  const fontMgr = {};
  return {useMushafFontMgr: () => fontMgr};
});

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));

jest.mock('../SkiaSurahHeader', () => ({
  __esModule: true,
  default: () => null,
}));

jest.mock('react-native-gesture-handler', () => {
  const gesture = (): Record<string, unknown> => {
    const chain: Record<string, unknown> = {};
    for (const method of [
      'minDuration',
      'maxDistance',
      'activateAfterLongPress',
      'minDistance',
      'onStart',
      'onUpdate',
      'onEnd',
    ]) {
      chain[method] = () => chain;
    }
    return chain;
  };
  return {
    Gesture: {
      LongPress: gesture,
      Pan: gesture,
      Tap: gesture,
      Exclusive: () => ({}),
    },
    GestureDetector: ({children}: {children: React.ReactNode}) => children,
  };
});

jest.mock('react-native-worklets', () => ({
  runOnJS: (fn: unknown) => fn,
}));

jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock('expo-haptics', () => ({
  impactAsync: () => undefined,
  ImpactFeedbackStyle: {Light: 'light', Medium: 'medium'},
}));

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: () => undefined},
}));

jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));

// Renders the item of page 3 only (the page under test).
jest.mock('react-native/Libraries/Lists/FlatList', () => {
  const ReactActual = jest.requireActual<typeof import('react')>('react');
  const FlatList = ReactActual.forwardRef((props: MockFlatListProps, ref) => {
    ReactActual.useImperativeHandle(ref, () => ({
      scrollToIndex: () => undefined,
    }));
    return ReactActual.createElement(
      ReactActual.Fragment,
      null,
      props.data
        .filter(page => page === 3)
        .map(page =>
          ReactActual.createElement(
            ReactActual.Fragment,
            {key: page},
            props.renderItem({item: page, index: page - 1}),
          ),
        ),
    );
  });
  return {__esModule: true, default: FlatList};
});

jest.mock('@/store/mushafPlayerStore', () => {
  const idle: string[] = [];
  // Nothing is playing (playbackBand.ts reads this state).
  const idleState = {
    playbackState: 'idle',
    currentVerseKey: null,
    currentVerseKeys: idle,
    currentReciterVerseKey: null,
    numberingMode: null,
    _numbering: null,
  };
  return {
    usePlaybackVerseKeys: () => idle,
    usePlaybackBasmalaSurah: () => null,
    useMushafPlayerStore: (selector: (s: typeof idleState) => unknown) =>
      selector(idleState),
  };
});

jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual<typeof import('zustand')>('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      highlights: {},
      bookmarkedVerseKeys: new Set<string>(),
      bookmarkRows: [],
      highlightRows: [],
      loadAnnotationsForSurah: () => undefined,
    })),
  };
});

jest.mock('@/store/tajweedStore', () => {
  const {create} = jest.requireActual<typeof import('zustand')>('zustand');
  return {useTajweedStore: create(() => ({indexedTajweedData: null}))};
});

jest.mock('@/services/mushaf/ThemeDataService', () => ({
  themeDataService: {getThemeForVerse: () => undefined},
}));

// Verse units (what the pages select and paint) play no part here: none are
// built.
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: jest
    .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
    .verseUnitsServiceStub({peek: () => null, status: () => 'loading'}),
}));

import SkiaPage from '../SkiaPage';
import ContinuousMushafView from '../ContinuousMushafView';
import {getMushafLayout} from '../../constants';
import {mistakeColor} from '../useRecitationMarkColors';
import type {LineHighlight} from '../verseHighlightLayers';
import {digitalKhattDataService as dk} from '@/services/mushaf/DigitalKhattDataService';
import {hasNodeSqlite} from '@/services/mushaf/__fixtures__/bundledDkSqlite';
import {getLineWordSpans} from '@/services/mushaf/lineWordSpans';
import {quranTextService} from '@/services/mushaf/QuranTextService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useMushafWordFlashStore} from '@/store/mushafWordFlashStore';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

// Page 3: 2:10:4 فَزَادَهُمُ, on a line where the IndoPak text runs longer
// before it than the Uthmani words do; 2:10:6 مَرَضًا on the same line, where
// Warsh's text does.
const PAGE = 3;
const VERSE = '2:10';
const POSITION = 4;
const WARSH_POSITION = 6;
const TEXT_COLOR = '#111111';
const RED = mistakeColor(false);
const HIDDEN = 'rgba(0,0,0,0)';
const FLASH = Color(TEXT_COLOR).alpha(0.25).toString();

type Renderer = 'dk_v2' | 'dk_indopak';

async function until(condition: () => boolean, what: string): Promise<void> {
  for (let tries = 0; tries < 3000 && !condition(); tries++) {
    await new Promise(resolve => setTimeout(resolve, 1));
  }
  if (!condition()) throw new Error(`Timed out waiting for ${what}`);
}

/** Picks the renderer and waits for the page lines to draw its text. */
async function setRenderer(renderer: Renderer): Promise<void> {
  const text = renderer === 'dk_indopak' ? 'indopak' : 'uthmani';
  await act(async () => {
    useMushafSettingsStore.setState({mushafRenderer: renderer});
    await until(() => dk.pageText === text, `the ${text} text`);
  });
  // The pages' subscriptions render again.
  await act(async () => {
    await new Promise(resolve => setTimeout(resolve, 5));
  });
}

/** Commits a rewayah's words, as a switch in the settings does. */
async function setRewayah(rewayah: 'hafs' | 'warsh'): Promise<void> {
  await act(async () => {
    useMushafSettingsStore.setState({rewayah});
    await dk.switchRewayah(rewayah);
  });
  await act(async () => {
    await new Promise(resolve => setTimeout(resolve, 5));
  });
}

/** Where a slot's word is in the text drawn now: its line, and its
 *  whole-word span (getLineWordSpans). */
function wordNow(
  verseKey: string,
  position: number,
): {lineIndex: number; start: number; end: number} {
  const lines = dk.getPageLines(PAGE);
  for (let lineIndex = 0; lineIndex < lines.length; lineIndex++) {
    const span = getLineWordSpans(lines[lineIndex], dk).find(
      s =>
        s.info.verseKey === verseKey && s.info.wordPositionInVerse === position,
    );
    if (span) return {lineIndex, start: span.start, end: span.wordEnd};
  }
  throw new Error(`${verseKey}:${position} is not on page ${PAGE}`);
}

function range(start: number, end: number): number[] {
  const out: number[] = [];
  for (let i = start; i <= end; i++) out.push(i);
  return out;
}

interface LineProps {
  charToColor?: Map<number, string>;
  backgroundHighlights?: readonly LineHighlight[];
}

/** The props the page gives the SkiaLine of a line. */
function lineProps(
  renderer: TestRenderer.ReactTestRenderer,
  lineIndex: number,
): LineProps {
  const [line] = renderer.root.findAll(
    node =>
      node.props.lineIndex === lineIndex &&
      node.props.justResult !== undefined &&
      node.props.fontMgr !== undefined,
  );
  if (!line) throw new Error(`no SkiaLine for line ${lineIndex}`);
  return line.props as LineProps;
}

function indicesOf(
  map: Map<number, string> | undefined,
  color: string,
): number[] {
  return [...(map ?? new Map<number, string>()).entries()]
    .filter(([, c]) => c === color)
    .map(([i]) => i)
    .sort((a, b) => a - b);
}

/** Indices of the characters drawn in `color` in the last paragraph built
 *  from `text`. */
function drawnIndicesOf(text: string, color: string): number[] | null {
  for (let i = mockSkia.paragraphs.length - 1; i >= 0; i--) {
    const paragraph = mockSkia.paragraphs[i];
    if (paragraph.text !== text) continue;
    return paragraph.colors
      .map((c, index) => (c === color ? index : -1))
      .filter(index => index >= 0);
  }
  return null;
}

/** Marks a word of VERSE as a mistake: a take that ended and left its
 *  marks. */
function markMistake(position = POSITION): void {
  const words = dk
    .getVerseWords(VERSE)
    .filter(w => !w.text.trimStart().startsWith('۝'));
  const word = words.findIndex(w => w.wordPositionInVerse === position);
  expect(word).toBeGreaterThanOrEqual(0);
  const [surah, ayah] = VERSE.split(':').map(Number);
  act(() =>
    useRecitationTrackingStore.setState({
      status: 'off',
      revealedThrough: null,
      marks: [
        {
          surah,
          ayah,
          word,
          totalWords: words.length,
          kind: 'wrong',
          status: 'mistake',
          since: 0,
        },
      ],
    }),
  );
}

/** The mistake as the page shows it, and where its word is now. */
function mistakeNow(
  renderer: TestRenderer.ReactTestRenderer,
  position = POSITION,
) {
  const word = wordNow(VERSE, position);
  const props = lineProps(renderer, word.lineIndex);
  return {
    word,
    red: indicesOf(props.charToColor, RED),
    drawnRed: drawnIndicesOf(
      quranTextService.getLineText(PAGE, word.lineIndex),
      RED,
    ),
    underline: (props.backgroundHighlights ?? [])
      .filter(h => h.style === 'underline')
      .map(h => [h.start, h.end]),
  };
}

/** What a mistake on the word should look like in the text drawn now. */
function onItsWord(word: {start: number; end: number}) {
  return {
    red: range(word.start, word.end),
    drawnRed: range(word.start, word.end),
    underline: [[word.start, word.end]],
  };
}

const renderers: TestRenderer.ReactTestRenderer[] = [];

async function mount(element: React.JSX.Element) {
  await act(async () => {
    renderers.push(TestRenderer.create(element));
  });
  return renderers[renderers.length - 1];
}

const skiaPage = () => (
  <SkiaPage pageNumber={PAGE} textColor={TEXT_COLOR} dividerColor="#666666" />
);

const continuousView = () => (
  <ContinuousMushafView
    textColor={TEXT_COLOR}
    dividerColor="#666666"
    initialPage={PAGE}
    metrics={getMushafLayout({width: 390, height: 844, isTablet: false})}
  />
);

(hasNodeSqlite() ? describe : describe.skip)(
  'overlays of a mounted page across a change of its text',
  () => {
    let spies: jest.SpyInstance[] = [];

    beforeAll(async () => {
      spies = [
        jest.spyOn(console, 'log').mockImplementation(() => undefined),
        jest.spyOn(console, 'warn').mockImplementation(() => undefined),
      ];
      // As MushafPreloadService does: the line-text caches follow the text.
      dk.onRewayahChange(() => quranTextService.clearCaches());
      useMushafSettingsStore.setState({
        rewayah: 'hafs',
        mushafRenderer: 'dk_v2',
        uthmaniFont: 'v2',
        arabicTextWeight: 'normal',
        showTajweed: false,
        showThemes: false,
        showAllahNameHighlight: false,
        showRewayahDiffs: false,
        recitationHideText: false,
      });
      await dk.initialize();
    });

    afterAll(() => {
      for (const spy of spies) spy.mockRestore();
    });

    afterEach(async () => {
      await act(async () => {
        for (const renderer of renderers.splice(0)) renderer.unmount();
      });
      await setRenderer('dk_v2');
      act(() => {
        useRecitationTrackingStore.setState({
          status: 'off',
          marks: [],
          revealedThrough: null,
        });
        useMushafWordFlashStore.getState().clear();
      });
      useMushafSettingsStore.setState({recitationHideText: false});
      mockSkia.paragraphs.length = 0;
    });

    describe.each([
      ['SkiaPage', skiaPage],
      ['ContinuousMushafView', continuousView],
    ])('%s', (_name, view) => {
      it('keeps a mistake on its word: marked under dk_v2, then dk_indopak, then dk_v2', async () => {
        markMistake();
        const page = await mount(view());
        const before = mistakeNow(page);
        expect(before).toEqual({word: before.word, ...onItsWord(before.word)});

        await setRenderer('dk_indopak');
        const indopak = mistakeNow(page);
        // The word moved: a mistake left at its old offsets would show.
        expect(indopak.word).not.toEqual(before.word);
        expect(indopak).toEqual({
          word: indopak.word,
          ...onItsWord(indopak.word),
        });

        await setRenderer('dk_v2');
        const back = mistakeNow(page);
        expect(back).toEqual({word: back.word, ...onItsWord(back.word)});
      });

      it('keeps a mistake on its word: marked under dk_indopak, then dk_v2', async () => {
        await setRenderer('dk_indopak');
        markMistake();
        const page = await mount(view());
        const indopak = mistakeNow(page);
        expect(indopak).toEqual({
          word: indopak.word,
          ...onItsWord(indopak.word),
        });

        await setRenderer('dk_v2');
        const uthmani = mistakeNow(page);
        expect(uthmani.word).not.toEqual(indopak.word);
        expect(uthmani).toEqual({
          word: uthmani.word,
          ...onItsWord(uthmani.word),
        });
      });

      it('keeps a mistake on its word across a rewayah switch', async () => {
        markMistake(WARSH_POSITION);
        const page = await mount(view());
        const hafs = mistakeNow(page, WARSH_POSITION);
        expect(hafs).toEqual({word: hafs.word, ...onItsWord(hafs.word)});
        try {
          await setRewayah('warsh');
          const warsh = mistakeNow(page, WARSH_POSITION);
          expect(warsh.word).not.toEqual(hafs.word);
          expect(warsh).toEqual({word: warsh.word, ...onItsWord(warsh.word)});
        } finally {
          await setRewayah('hafs');
        }
      });

      it('hides exactly the words not recited yet after a switch to dk_indopak', async () => {
        useMushafSettingsStore.setState({recitationHideText: true});
        act(() =>
          useRecitationTrackingStore.setState({
            status: 'paused',
            marks: [],
            revealedThrough: {surah: 2, ayah: 10, position: POSITION},
          }),
        );
        const page = await mount(view());
        // The whole-word parts of the slots after 2:10:4 on its line.
        const hiddenNow = () => {
          const {lineIndex} = wordNow(VERSE, POSITION);
          const expected: number[] = [];
          for (const span of getLineWordSpans(
            dk.getPageLines(PAGE)[lineIndex],
            dk,
          )) {
            if (span.wordEnd < span.start) continue;
            const [surah, ayah] = span.info.verseKey.split(':').map(Number);
            const position = span.info.wordPositionInVerse;
            const revealed =
              surah < 2 ||
              (surah === 2 &&
                (ayah < 10 || (ayah === 10 && position <= POSITION)));
            if (!revealed) expected.push(...range(span.start, span.wordEnd));
          }
          return {
            hidden: indicesOf(lineProps(page, lineIndex).charToColor, HIDDEN),
            expected,
          };
        };
        const before = hiddenNow();
        expect(before.expected.length).toBeGreaterThan(0);
        expect(before.hidden).toEqual(before.expected);

        await setRenderer('dk_indopak');
        const after = hiddenNow();
        expect(after.expected).not.toEqual(before.expected);
        expect(after.hidden).toEqual(after.expected);
      });

      it('bands the word a search matched after a switch to dk_indopak', async () => {
        const page = await mount(view());
        act(() =>
          useMushafWordFlashStore.getState().show(VERSE, [POSITION], 600_000),
        );
        const bandNow = () => {
          const word = wordNow(VERSE, POSITION);
          return {
            word,
            band: (lineProps(page, word.lineIndex).backgroundHighlights ?? [])
              .filter(h => h.style === 'band' && h.color === FLASH)
              .map(h => [h.start, h.end]),
          };
        };
        const before = bandNow();
        expect(before.band).toEqual([[before.word.start, before.word.end]]);

        await setRenderer('dk_indopak');
        const after = bandNow();
        expect(after.word).not.toEqual(before.word);
        expect(after.band).toEqual([[after.word.start, after.word.end]]);
      });
    });
  },
);
