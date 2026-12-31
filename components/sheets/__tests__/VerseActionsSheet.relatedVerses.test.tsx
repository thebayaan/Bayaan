// @ai-generated
/**
 * The verse actions sheet offers Related Verses and Shared Phrases for a verse
 * that has some installed, and opens the screen in the rewayah it resolved for
 * the selection (the payload's, e.g. the rewayah of the track playing in the
 * player, else the mushaf's): the same rewayah its copy, share, translation
 * and word-by-word screens use.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockRelatedProps: Array<Record<string, unknown>> = [];
const mockPhrasesProps: Array<Record<string, unknown>> = [];

// The sheet's lists and footers as plain views: no sheet here.
jest.mock('../verse-actions/sheetGestures');
jest.mock('../verse-actions/RelatedVersesContent', () => ({
  RelatedVersesContent: (props: Record<string, unknown>) => {
    mockRelatedProps.push(props);
    return null;
  },
}));
jest.mock('../verse-actions/SharedPhrasesContent', () => ({
  SharedPhrasesContent: (props: Record<string, unknown>) => {
    mockPhrasesProps.push(props);
    return null;
  },
}));
// The other screens are not under test.
// The iPad translations picker is not under test. @ai
jest.mock('../verse-actions/TranslationsDialog', () => ({
  TranslationsDialog: () => null,
}));
jest.mock('../verse-actions/HighlightContent', () => ({
  HighlightContent: () => null,
}));
jest.mock('../verse-actions/NoteContent', () => ({NoteContent: () => null}));
// @ai-start: root search (RootResults uses FlashList) is not under test here
jest.mock('@/components/search/quran/RootResults', () => ({
  RootResults: () => null,
}));
// @ai-end
jest.mock('../verse-actions/ShareContent', () => ({ShareContent: () => null}));
jest.mock('../verse-actions/TranslationContent', () => ({
  TranslationContent: () => null,
}));
jest.mock('../verse-actions/TafseerContent', () => ({
  TafseerContent: () => null,
}));
jest.mock('../verse-actions/WBWContent', () => ({WBWContent: () => null}));
jest.mock('../verse-actions/WordStudyContent', () => ({
  WordStudyContent: () => null, // @ai
}));
jest.mock('../verse-actions/CommunityReflectionsContent', () => ({
  CommunityReflectionsContent: () => null,
}));

jest.mock('react-native-actions-sheet', () => {
  const ReactActual = jest.requireActual('react');
  const {View} = jest.requireActual('react-native');
  const Container = (props: {children?: React.ReactNode}) =>
    ReactActual.createElement(View, null, props.children);
  return {
    __esModule: true,
    default: Container,
    ScrollView: Container,
    SheetManager: {
      show: jest.fn(() => Promise.resolve()),
      hide: jest.fn(() => Promise.resolve()),
      hideAll: jest.fn(),
    },
  };
});

jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  MaterialCommunityIcons: () => null,
}));

jest.mock('@/components/Icons', () => {
  const Icon = () => null;
  return {
    PlayIcon: Icon,
    RepeatIcon: Icon,
    StackedVolumesIcon: Icon,
    PageQuillIcon: Icon,
    MirrorWavesIcon: Icon,
    ChainLinksIcon: Icon, // @ai
    HighlightIcon: Icon,
    BreakdownIcon: Icon,
    CopyIcon: Icon,
    ShareIcon: Icon,
  };
});

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        background: '#ffffff',
        card: '#ffffff',
      },
    },
    isDarkMode: false,
  }),
}));

jest.mock('@/utils/haptics', () => ({lightHaptics: jest.fn()}));
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock('expo-clipboard', () => ({setStringAsync: jest.fn()}));
jest.mock('expo-router', () => ({router: {push: jest.fn()}}));
jest.mock('@/utils/translationLookup', () => ({
  getTranslationPlainText: () => '',
}));
jest.mock('@/utils/timestampUtils', () => ({getPlayFromHereTarget: jest.fn()}));
jest.mock('@/services/verse-annotations/VerseAnnotationService', () => ({
  verseAnnotationService: {},
}));
jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      isBookmarked: () => false,
      highlights: {},
    })),
    // @ai-start
    // A rewayah's verses read their marks through the store's unit API:
    // none here.
    selectUnitAnnotations: () => ({
      rewayah: 'warsh',
      bookmarkedUnitKeys: new Set(),
      notedUnitKeys: new Set(),
      highlightColors: {},
      bookmarkRowKeys: () => [],
      highlightRowKeys: () => [],
    }),
    // @ai-end
  };
});
jest.mock('@/store/mushafPlayerStore', () => ({
  useMushafPlayerStore: {getState: () => ({}), setState: jest.fn()},
}));
const mockSetSheetMode = jest.fn();
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {
    getState: () => ({
      queue: {tracks: [], currentIndex: 0},
      setSheetMode: (mode: string) => mockSetSheetMode(mode),
    }),
  },
}));
jest.mock('@/store/timestampStore', () => ({
  useTimestampStore: {getState: () => ({supportedRewayatIds: new Set()})},
}));
let mockHasRelated = true;
jest.mock('@/hooks/useRelatedVerses', () => ({
  useHasRelatedVerses: () => mockHasRelated,
}));
let mockHasPhrases = true;
jest.mock('@/hooks/useSharedPhrases', () => ({
  useHasSharedPhrases: () => mockHasPhrases,
}));
// Every rewayah's words are in memory; the sheet's own text is not under
// test here.
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'warsh',
    isRewayahReady: () => true,
    getRewayahLoadState: () => 'ready',
    getVerseText: () => 'W1',
    getVerseWords: () => [],
    getPageForVerse: () => 1,
    subscribeCacheChanges: () => () => undefined,
    getCacheVersion: () => 0,
    retainRewayah: () => () => undefined,
    ensureRewayahLoaded: jest.fn(async () => undefined),
  },
}));

// @ai-start
// Decision 3 (verse units): a non-Hafs rewayah's verses come from its verse
// units. These Warsh units are synthetic and numbered like Hafs (every Hafs
// verse of surahs 1-3 is one Warsh verse of placeholder words), so the
// expectations keep their verse keys.
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => {
  const {buildRewayahVerseUnits} = jest.requireActual(
    '@/services/mushaf/RewayahVerseUnits',
  );
  const arabic = (n: number) =>
    String(n).replace(/[0-9]/g, d => String.fromCharCode(0x0660 + Number(d)));
  const counts: Record<number, number> = {1: 7, 2: 286, 3: 200};
  const slots: object[] = [];
  let id = 0;
  for (const surah of [1, 2, 3]) {
    for (let ayah = 1; ayah <= counts[surah]; ayah++) {
      const texts = [
        `WARSH-${ayah}a`,
        `WARSH-${ayah}b`,
        `\u06DD${arabic(ayah)}`,
      ];
      texts.forEach((text, i) => {
        id += 1;
        slots.push({id, surah, ayah, word: i + 1, text});
      });
    }
  }
  const warsh = buildRewayahVerseUnits('warsh', slots, 'warsh@test');
  return {
    rewayahVerseUnitsService: jest
      .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
      .verseUnitsServiceStub({
        peek: (rewayah: string) => (rewayah === 'warsh' ? warsh : null),
      }),
  };
});
// @ai-end

import {VerseActionsSheet} from '../VerseActionsSheet';
import {
  useMushafSettingsStore,
  type RewayahId,
} from '@/store/mushafSettingsStore';
import {SheetManager} from 'react-native-actions-sheet';
import {router} from 'expo-router';
import {useMushafNavigationStore} from '@/store/mushafNavigationStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;

/** The rendered tree (throws if nothing is rendered). */
function root(): TestRenderer.ReactTestInstance {
  if (!renderer) throw new Error('nothing rendered');
  return renderer.root;
}

async function openSheet(
  rewayah?: RewayahId,
  source: 'player' | 'mushaf' = 'player',
) {
  const props = {
    sheetId: 'verse-actions',
    payload: {
      verseKey: '2:5',
      surahNumber: 2,
      ayahNumber: 5,
      source,
      rewayah,
    },
  } as React.ComponentProps<typeof VerseActionsSheet>;
  await act(async () => {
    renderer = TestRenderer.create(<VerseActionsSheet {...props} />);
  });
  // Let the sheet's own lookups resolve.
  await act(async () => {
    await Promise.resolve();
  });
}

function press(label: string) {
  const target = root()
    .findAll(
      n =>
        typeof n.props.onPress === 'function' &&
        n.findAll(c => c.props.children === label).length > 0,
    )
    .pop();
  if (!target) throw new Error(`nothing to press for ${label}`);
  act(() => {
    target.props.onPress();
  });
}

/** The texts drawn in the sheet's rows. */
const rowLabels = () =>
  root()
    .findAll(n => typeof n.props.children === 'string')
    .map(n => n.props.children as string);

const lastRelatedProps = () => mockRelatedProps[mockRelatedProps.length - 1];

beforeEach(() => {
  mockRelatedProps.length = 0;
  mockPhrasesProps.length = 0;
  mockHasRelated = true;
  mockHasPhrases = true;
  useMushafSettingsStore.setState({rewayah: 'warsh', mushafRenderer: 'dk_v2'});
  mockSetSheetMode.mockClear();
  (router.push as jest.Mock).mockClear();
  (SheetManager.hide as jest.Mock).mockReset();
  (SheetManager.hide as jest.Mock).mockImplementation(() => Promise.resolve());
  useMushafNavigationStore.setState({
    targetPage: null,
    targetVerseKey: null,
    readerCount: 0,
  });
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

it('opens Related Verses in the payload rewayah, not the mushaf one', async () => {
  await openSheet('hafs');
  press('Related Verses');
  expect(lastRelatedProps()).toMatchObject({
    verseKey: '2:5',
    rewayah: 'hafs',
  });
});

it('opens Shared Phrases in the payload rewayah, and a verse of it as a related verse', async () => {
  await openSheet('hafs');
  press('Shared Phrases');
  const props = mockPhrasesProps[mockPhrasesProps.length - 1];
  expect(props).toMatchObject({verseKey: '2:5', rewayah: 'hafs'});
  expect(mockRelatedProps).toHaveLength(0);
  const open = props.onOpenVerse as (key: string, page: number) => unknown;
  await act(async () => {
    await open('31:5', 411);
  });
  expect(router.push).toHaveBeenCalledWith({
    pathname: '/mushaf',
    params: {page: '411', surah: '31', ayah: '5'},
  });
});

it('has a row only for what the verse has, and not the older rows', async () => {
  await openSheet('hafs');
  expect(rowLabels()).toEqual(
    expect.arrayContaining(['Related Verses', 'Shared Phrases']),
  );
  for (const old of ['Theme', 'Similar Verses']) {
    expect(rowLabels()).not.toContain(old);
  }
  act(() => renderer?.unmount());
  mockHasRelated = false;
  await openSheet('hafs');
  expect(rowLabels()).not.toContain('Related Verses');
  expect(rowLabels()).toContain('Shared Phrases');
  act(() => renderer?.unmount());
  mockHasRelated = true;
  mockHasPhrases = false;
  await openSheet('hafs');
  expect(rowLabels()).toContain('Related Verses');
  expect(rowLabels()).not.toContain('Shared Phrases');
  expect(rowLabels()).toContain('Translation');
});

it('uses the mushaf rewayah when the payload names none', async () => {
  await openSheet(undefined);
  press('Related Verses');
  expect(lastRelatedProps()).toMatchObject({
    rewayah: 'warsh',
  });
});

// Tapping a result opens that verse in the mushaf. The request went to a
// store that only an open reader reads: from the audio player nothing
// happened, and the request replayed the next time the reader opened. From
// the mushaf the page jumped, but the sheet's closing (which clears the
// selection) came after the verse had been lit and put it out again.
describe('a result tapped in Related Verses', () => {
  /** Taps the result 2:255 (on page 42), as the Related Verses screen does. */
  async function tapResult(): Promise<void> {
    press('Related Verses');
    const open = lastRelatedProps().onOpenVerse as (
      verseKey: string,
      page: number,
    ) => Promise<void>;
    await act(async () => {
      await open('2:255', 42);
    });
  }

  const request = () => {
    const {targetVerseKey, targetPage} = useMushafNavigationStore.getState();
    return {targetVerseKey, targetPage};
  };

  it('from the audio player: closes the sheet and the player, and opens the reader at the verse', async () => {
    await openSheet('hafs');
    await tapResult();
    expect(SheetManager.hide).toHaveBeenCalledWith('verse-actions');
    expect(mockSetSheetMode).toHaveBeenCalledWith('hidden');
    expect(router.push).toHaveBeenCalledWith({
      pathname: '/mushaf',
      params: {page: '42', surah: '2', ayah: '255'},
    });
    // Nothing is left for a reader opened later to replay.
    expect(request()).toEqual({targetVerseKey: null, targetPage: null});
  });

  it('from the reader: asks it to go to the verse, without opening a second reader', async () => {
    const readerClosed = useMushafNavigationStore.getState().readerOpened();
    await openSheet('hafs', 'mushaf');
    await tapResult();
    expect(request()).toEqual({targetVerseKey: '2:255', targetPage: 42});
    expect(router.push).not.toHaveBeenCalled();
    expect(mockSetSheetMode).not.toHaveBeenCalled();
    readerClosed();
  });

  // The full player can be open over a reader (a widget's bayaan://player
  // opens it over the screen underneath). The reader jumped and flashed the
  // verse under the player, so the tap still seemed to do nothing.
  it('from the audio player over an open reader: closes the player, and asks the reader under it to go to the verse', async () => {
    const readerClosed = useMushafNavigationStore.getState().readerOpened();
    await openSheet('hafs', 'player');
    await tapResult();
    expect(mockSetSheetMode).toHaveBeenCalledWith('hidden');
    expect(request()).toEqual({targetVerseKey: '2:255', targetPage: 42});
    expect(router.push).not.toHaveBeenCalled();
    readerClosed();
  });

  it('from the audio player over Translations above the reader: pops Translations to reveal the reader', async () => {
    const {
      registerNavigationContainer,
      unregisterNavigationContainer,
    } = require('@/services/navigation/openFromTabs');
    const dispatch = jest.fn();
    const container = {
      isReady: () => true,
      getRootState: () => ({
        key: 'root',
        index: 2,
        routes: [{name: '(tabs)'}, {name: 'mushaf'}, {name: 'translations'}],
      }),
      dispatch,
    };
    registerNavigationContainer(container);
    const readerClosed = useMushafNavigationStore.getState().readerOpened();
    try {
      await openSheet('hafs', 'player');
      await tapResult();
      expect(mockSetSheetMode).toHaveBeenCalledWith('hidden');
      expect(dispatch).toHaveBeenCalledWith(
        expect.objectContaining({
          type: 'POP',
          payload: {count: 1},
          target: 'root',
        }),
      );
      expect(request()).toEqual({targetVerseKey: '2:255', targetPage: 42});
      expect(router.push).not.toHaveBeenCalled();
    } finally {
      readerClosed();
      unregisterNavigationContainer(container);
    }
  });

  it('asks the reader only once the sheet has closed, so its closing cannot clear the flash', async () => {
    const readerClosed = useMushafNavigationStore.getState().readerOpened();
    let sheetClosed: () => void = () => undefined;
    (SheetManager.hide as jest.Mock).mockImplementation(
      () =>
        new Promise<void>(resolve => {
          sheetClosed = resolve;
        }),
    );
    await openSheet('hafs');
    press('Related Verses');
    const open = lastRelatedProps().onOpenVerse as (
      verseKey: string,
      page: number,
    ) => Promise<void>;
    let done: Promise<void> = Promise.resolve();
    await act(async () => {
      done = open('2:255', 42);
      await Promise.resolve();
    });
    // The sheet is still closing.
    expect(request()).toEqual({targetVerseKey: null, targetPage: null});
    await act(async () => {
      sheetClosed();
      await done;
    });
    expect(request()).toEqual({targetVerseKey: '2:255', targetPage: 42});
    readerClosed();
  });
});
