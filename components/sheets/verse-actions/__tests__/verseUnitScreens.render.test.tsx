// @ai-generated
/**
 * The verse actions sheet's Hafs-aligned screens, rendered for a verse of
 * another rewayah in its own numbering (decision 3; verse-units contract
 * 4.3, 4.6): the translation and tafsir pagers page through the rewayah's
 * verses and show every Hafs verse holding the verse (a divided Hafs verse
 * whole, with a note); word by word shows one view per Hafs verse, captioned.
 * The pure page builders are checked by verseUnitScreens.test.ts; this checks
 * each screen uses them.
 *
 * Real Warsh slots (verseUnitsFixture.json: Warsh 1:5 = Hafs 1:6, 1:6 = Hafs
 * 1:7 words 1-4, 1:7 = the rest of Hafs 1:7, 103:1 = Hafs 103:1 + 103:2);
 * translations and tafsir are placeholders keyed by Hafs verse.
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';
import {Text} from 'react-native';

const mockLog: Array<[string, Record<string, unknown>]> = [];
function mockRecord(name: string, props: Record<string, unknown>) {
  mockLog.push([name, props]);
  return null;
}
// The sheet's lists and footers as plain views: no sheet here.
jest.mock('../sheetGestures');
jest.mock('@/components/share/SkiaVersePreview', () => ({
  __esModule: true,
  default: (props: Record<string, unknown>) => mockRecord('preview', props),
}));
jest.mock('../TafseerHtmlRenderer', () => ({
  TafseerHtmlRenderer: (props: Record<string, unknown>) =>
    mockRecord('tafsir', props),
}));
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/WBWVerseView',
  () => ({
    WBWVerseView: (props: Record<string, unknown>) => mockRecord('wbw', props),
  }),
);
jest.mock(
  '@/components/player/v2/PlayerContent/QuranView/SkiaVerseText',
  () => ({
    __esModule: true,
    default: (props: Record<string, unknown>) => mockRecord('skia', props),
  }),
);
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/Icons', () => ({StackedVolumesIcon: () => null}));
jest.mock('expo-router', () => ({router: {push: jest.fn()}}));
jest.mock('@/utils/haptics', () => ({lightHaptics: jest.fn()}));
jest.mock('burnt', () => ({toast: jest.fn()}));
// tafseerStore imports contentSync, whose analytics and notices need native modules.
jest.mock('@/services/content/contentSync', () => ({
  getOfferedTafsirIds: async () => null,
  installContent: jest.fn(),
  removeContent: jest.fn(),
  isEngineManagingTafsir: () => false,
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => ({setSheetMode: jest.fn()})},
}));
jest.mock('react-native-actions-sheet', () => {
  const ReactActual = jest.requireActual('react');
  const {View} = jest.requireActual('react-native');
  return {
    ScrollView: (props: {
      children?: React.ReactNode;
      onLayout?: (e: unknown) => void;
    }) =>
      ReactActual.createElement(
        View,
        {onLayout: props.onLayout},
        props.children,
      ),
    SheetManager: {hideAll: jest.fn(), hide: jest.fn()},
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
jest.mock('@/utils/translationLookup', () => ({
  getEffectiveTranslationId: (id: string) => id,
  getTranslationPlainText: (key: string, id: string) => `T(${key},${id})`,
  getTranslationName: (id: string) => `Name-${id}`,
  getTranslationDisplayName: (id: string) => `Name-${id}`,
  isBundledTranslation: () => true,
}));
jest.mock('@/services/translation/TranslationDbService', () => ({
  translationDbService: {getTranslation: jest.fn(async () => null)},
}));
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: new Proxy({}, {get: () => () => undefined}),
}));
jest.mock('@/services/tafseer/TafseerDbService', () => ({
  tafseerDbService: {
    getTafseerForVerse: jest.fn(async (key: string, id: string) => {
      const [s, a] = key.split(':').map(Number);
      return {surahNumber: s, fromAyah: a, toAyah: a, text: `${id}@${key}`};
    }),
  },
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {initialized: true, quranCommonTypeface: null},
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => ({fake: 'fontMgr'}),
}));
jest.mock('@/store/mushafNavigationStore', () => ({
  useMushafNavigationStore: {getState: () => ({navigateTo: jest.fn()})},
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    rewayah: 'hafs',
    initialized: true,
    isRewayahReady: () => true,
    getRewayahLoadState: () => 'ready',
    getVerseText: (key: string) => `TEXT-${key}`,
    getVerseWords: () => [],
    getPageForVerse: () => 1,
    subscribeCacheChanges: () => () => undefined,
    getCacheVersion: () => 0,
    retainRewayah: () => () => undefined,
    ensureRewayahLoaded: jest.fn(async () => undefined),
  },
  getRewayahDataIdentityKey: (r: string) => `${r}@test`,
}));
jest.mock('@/services/mushaf/RewayahVerseUnitsService', () => ({
  rewayahVerseUnitsService: jest
    .requireActual('@/services/mushaf/__fixtures__/verseUnitsServiceStub')
    .verseUnitsServiceStub({peek: () => null, status: () => 'error'}),
}));

import {TranslationContent} from '../TranslationContent';
import {TafseerContent} from '../TafseerContent';
import {WBWContent} from '../WBWContent';
import {tafseerDbService} from '@/services/tafseer/TafseerDbService';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useTafseerStore} from '@/store/tafseerStore';
import {
  buildRewayahVerseUnits,
  type RewayahVerseUnits,
  type VerseUnitSlot,
} from '@/services/mushaf/RewayahVerseUnits';
import type {UnitStart} from '../verseUnitScreens';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const fixture =
  require('@/services/mushaf/__fixtures__/verseUnitsFixture.json') as {
    ids: number[];
    locations: string[];
    texts: Record<'warsh', string[]>;
  };
function buildWarsh(): RewayahVerseUnits {
  const slots: VerseUnitSlot[] = fixture.ids.map((id, i) => {
    const [surah, ayah, word] = fixture.locations[i].split(':').map(Number);
    return {id, surah, ayah, word, text: fixture.texts.warsh[i]};
  });
  return buildRewayahVerseUnits('warsh', slots, 'warsh@test');
}
const warsh = buildWarsh();
const start = (key: string): UnitStart => ({
  model: warsh,
  unit: warsh.unitByKey(key)!,
});
const unitText = (key: string) => warsh.unitText(warsh.unitByKey(key)!);
const NOTE_17 =
  'Translation of all of Hafs 1:7, which Warsh divides between verses 1:6 and 1:7.';
const TAFSIR_NOTE_17 =
  'Tafsir of all of Hafs 1:7, which Warsh divides between verses 1:6 and 1:7.';

let renderer: TestRenderer.ReactTestRenderer | null = null;

async function settle() {
  for (let i = 0; i < 3; i++) {
    await act(async () => {
      await Promise.resolve();
    });
  }
}

async function render(element: Parameters<typeof TestRenderer.create>[0]) {
  mockLog.length = 0;
  await act(async () => {
    renderer = TestRenderer.create(element);
  });
  await settle();
}

/** Every string drawn in a Text. */
function texts(): string[] {
  return renderer!.root
    .findAll(n => (n.type as unknown) === Text)
    .map(n =>
      ([] as unknown[])
        .concat(n.props.children)
        .filter(c => typeof c === 'string' || typeof c === 'number')
        .join(''),
    )
    .filter(Boolean);
}

async function press(label: string) {
  const target = renderer!.root
    .findAll(
      n =>
        typeof n.props.onPress === 'function' &&
        n.findAll(c => c.props.children === label).length > 0,
    )
    .pop();
  if (!target) throw new Error(`nothing to press for ${label}`);
  await act(async () => {
    await target.props.onPress();
  });
  await settle();
}

const logged = (name: string) =>
  mockLog.filter(([n]) => n === name).map(([, props]) => props);
const lastLogged = (name: string) => logged(name).pop();

beforeEach(() => {
  jest.clearAllMocks();
  useMushafSettingsStore.setState({
    rewayah: 'warsh',
    mushafRenderer: 'dk_v2',
    // Changed on purpose: Clear Quran is the only bundled edition now.
    selectedTranslationId: 'clear-quran',
  });
  useTafseerStore.setState({
    selectedTafseerId: 'tf-1',
    downloadedMeta: [
      {
        identifier: 'tf-1',
        name: 'Tafsir One',
        englishName: 'Tafsir One',
        direction: 'ltr',
      },
    ],
  } as never);
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

describe('translation pager', () => {
  it("shows the verse's Hafs verse whole, with a note, and pages Warsh verses", async () => {
    // The sheet passes the Hafs fields of Warsh 1:6's anchor (Hafs 1:7).
    await render(
      <TranslationContent
        surahNumber={1}
        ayahNumber={7}
        rewayah="warsh"
        unitStart={start('1:6')}
        onBack={() => undefined}
      />,
    );
    expect(texts()).toEqual(
      expect.arrayContaining(['1:6', 'T(1:7,clear-quran)', NOTE_17]),
    );
    expect(lastLogged('preview')).toMatchObject({
      text: unitText('1:6'),
      rewayah: 'warsh',
    });

    await press('Prev');
    // Warsh 1:5 is Hafs 1:6: no note.
    expect(texts()).toEqual(
      expect.arrayContaining(['1:5', 'T(1:6,clear-quran)']),
    );
    expect(texts()).not.toContain(NOTE_17);

    await press('Next');
    await press('Next');
    expect(texts()).toEqual(
      expect.arrayContaining(['1:7', 'T(1:7,clear-quran)', NOTE_17]),
    );
    expect(lastLogged('preview')).toMatchObject({text: unitText('1:7')});
  });

  it('a verse holding two Hafs verses shows both translations', async () => {
    await render(
      <TranslationContent
        surahNumber={103}
        ayahNumber={1}
        rewayah="warsh"
        unitStart={start('103:1')}
        onBack={() => undefined}
      />,
    );
    expect(texts()).toEqual(
      expect.arrayContaining([
        '103:1',
        'T(103:1,clear-quran)\nT(103:2,clear-quran)',
      ]),
    );
  });

  it('Hafs: pages the Hafs verses, as before', async () => {
    await render(
      <TranslationContent
        surahNumber={1}
        ayahNumber={7}
        rewayah="hafs"
        onBack={() => undefined}
      />,
    );
    expect(texts()).toEqual(
      expect.arrayContaining(['1:7', 'T(1:7,clear-quran)']),
    );
    expect(lastLogged('preview')).toMatchObject({verseKey: '1:7'});
    expect(lastLogged('preview')?.text).toBeUndefined();
  });
});

describe('tafsir pager', () => {
  it("reads the verse's Hafs verse, notes it, and pages Warsh verses", async () => {
    await render(
      <TafseerContent
        surahNumber={1}
        ayahNumber={7}
        rewayah="warsh"
        unitStart={start('1:6')}
        onBack={() => undefined}
      />,
    );
    expect(tafseerDbService.getTafseerForVerse).toHaveBeenCalledWith(
      '1:7',
      'tf-1',
    );
    expect(lastLogged('tafsir')).toMatchObject({html: 'tf-1@1:7'});
    // The passage is Hafs 1:7, not the page's own verse: labelled as Hafs.
    expect(texts()).toEqual(
      expect.arrayContaining(['1:6', 'HAFS 1:7', TAFSIR_NOTE_17]),
    );

    await press('Prev');
    expect(lastLogged('tafsir')).toMatchObject({html: 'tf-1@1:6'});
    expect(texts()).toContain('1:5');
    expect(texts()).not.toContain(TAFSIR_NOTE_17);
  });

  it('a verse holding two Hafs verses shows both passages', async () => {
    await render(
      <TafseerContent
        surahNumber={103}
        ayahNumber={1}
        rewayah="warsh"
        unitStart={start('103:1')}
        onBack={() => undefined}
      />,
    );
    expect(logged('tafsir').map(p => p.html)).toEqual(
      expect.arrayContaining(['tf-1@103:1', 'tf-1@103:2']),
    );
    expect(texts()).toEqual(
      expect.arrayContaining(['103:1', 'HAFS 103:1', 'HAFS 103:2']),
    );
  });
});

describe('word by word', () => {
  it('one view per Hafs verse of the verse, captioned', async () => {
    await render(
      <WBWContent
        surahNumber={103}
        ayahNumber={1}
        rewayah="warsh"
        unitStart={start('103:1')}
        onBack={() => undefined}
      />,
    );
    expect(logged('wbw').map(p => p.verseKey)).toEqual(['103:1', '103:2']);
    expect(texts()).toEqual(
      expect.arrayContaining(['Hafs 103:1', 'Hafs 103:2']),
    );
  });

  it('Hafs: the verse itself, uncaptioned', async () => {
    await render(
      <WBWContent
        surahNumber={103}
        ayahNumber={1}
        rewayah="hafs"
        onBack={() => undefined}
      />,
    );
    expect(logged('wbw').map(p => p.verseKey)).toEqual(['103:1']);
    expect(texts().some(t => t.startsWith('Hafs'))).toBe(false);
  });
});
