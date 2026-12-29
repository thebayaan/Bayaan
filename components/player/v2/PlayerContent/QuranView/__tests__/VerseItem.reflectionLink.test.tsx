// @ai-generated
/**
 * RFC-018: VoiceOver reads a verse row as one element, so the inline
 * reflection's link cannot be reached inside it. The row offers it as a
 * custom accessibility action, beside its own tap and long-press.
 */

import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

jest.mock('../SkiaVerseText', () => ({
  __esModule: true,
  default: () => null,
}));

jest.mock('../WBWVerseView', () => ({
  WBWVerseView: () => null,
}));

// The slot stands in for the reflection cards of a row: one card per key in
// `mockLink.cards` (a merged rewayah row holds several), each handing the row
// its link once shown.
const mockLink: {
  cards: string[];
  open: jest.Mock;
  /** @ai: the cards also offer their like button */
  withLike: boolean;
  like: jest.Mock;
} = {
  cards: [],
  open: jest.fn(),
  withLike: false,
  like: jest.fn(),
};
jest.mock('@/components/mushaf/AyahCommunityReflections', () => {
  const ReactActual = jest.requireActual('react');
  const {ReflectionLinkContext} = jest.requireActual(
    '@/components/mushaf/reflectionLinkAction',
  );
  function Card({verseKey}: {verseKey: string}) {
    const register = ReactActual.useContext(ReflectionLinkContext);
    ReactActual.useEffect(
      () =>
        register({
          verseKey,
          label: "Open A Siddiqui's reflection on QuranReflect",
          open: () => mockLink.open(verseKey),
        }),
      [register, verseKey],
    );
    // @ai: the card's action bar registers its buttons the same way
    ReactActual.useEffect(
      () =>
        mockLink.withLike
          ? register({
              verseKey,
              kind: 'like',
              label: 'Like',
              open: () => mockLink.like(verseKey),
            })
          : undefined,
      [register, verseKey],
    );
    return null;
  }
  return {
    AyahCommunityReflections: () =>
      mockLink.cards.map(verseKey =>
        ReactActual.createElement(Card, {key: verseKey, verseKey}),
      ),
  };
});

jest.mock('@/components/utils/FormattedText', () => ({
  __esModule: true,
  default: () => null,
}));

jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  Ionicons: () => null,
}));

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({theme: {isDarkMode: false}, isDarkMode: false}),
}));

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn(() => Promise.resolve())},
}));

jest.mock('@/utils/haptics', () => ({mediumHaptics: jest.fn()}));

jest.mock('@/utils/translationLookup', () => ({
  isBundledTranslation: () => true,
  getBundledFootnotes: () => undefined,
  getRenderedTranslationName: () => 'The Clear Quran',
}));

jest.mock('@/store/tajweedStore', () => {
  const {create} = jest.requireActual('zustand');
  return {useTajweedStore: create(() => ({indexedTajweedData: null}))};
});

jest.mock('@/store/verseAnnotationsStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseAnnotationsStore: create(() => ({
      bookmarkedVerseKeys: new Set(),
      notedVerseKeys: new Set(),
      highlights: {},
    })),
  };
});

jest.mock('@/store/verseSelectionStore', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useVerseSelectionStore: create(() => ({
      selectedVerseKey: null,
      selectedRewayah: null,
      selectVerse: () => undefined,
    })),
  };
});

import {VerseItem} from '../VerseItem';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import type {SkTypefaceFontProvider} from '@shopify/react-native-skia';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const FONT_MGR = {fake: 'fontMgr'} as unknown as SkTypefaceFontProvider;
const VERSE = {
  verse_key: '2:255',
  surah_number: 2,
  ayah_number: 255,
  text: 'BUNDLED-HAFS-TEXT',
  transliteration: 'TRANSLITERATION',
  translation: 'TRANSLATION',
} as never;

let renderer: TestRenderer.ReactTestRenderer | null = null;
const onVersePress = jest.fn();

function verseItem(isActive = false) {
  return (
    <VerseItem
      isActive={isActive}
      verse={VERSE}
      onVersePress={onVersePress}
      textColor="#111111"
      borderColor="#cccccc"
      showTajweed={false}
      arabicFontFamily="Uthmani"
      transliterationFontSize={15}
      translationFontSize={14}
      arabicFontSize={24}
      fontMgr={FONT_MGR}
      dkFontFamily="DigitalKhattV2"
      indexedTajweedData={null}
      source="mushaf"
    />
  );
}

/** The row's outer Pressable, rendered (or re-rendered) with `isActive`. */
function row(isActive = false): TestRenderer.ReactTestInstance {
  let current = renderer;
  act(() => {
    if (current) current.update(verseItem(isActive));
    else current = TestRenderer.create(verseItem(isActive));
  });
  if (!current) throw new Error('nothing rendered');
  renderer = current;
  return current.root.findAll(
    n => typeof n.props.onLongPress === 'function' && n.props.style,
  )[0];
}

beforeEach(() => {
  useMushafSettingsStore.setState({
    rewayah: 'hafs',
    mushafRenderer: 'dk_v2',
    showCommunityReflections: true,
  } as never);
  mockLink.open.mockClear();
  mockLink.like.mockClear();
  mockLink.withLike = false;
  onVersePress.mockClear();
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

const action = (verseRow: TestRenderer.ReactTestInstance, name: string) =>
  act(() =>
    verseRow.props.onAccessibilityAction({nativeEvent: {actionName: name}}),
  );

it('offers the reflection link as an action of the row', () => {
  mockLink.cards = ['2:255'];
  const verseRow = row();
  expect(verseRow.props.accessibilityActions).toEqual([
    {
      name: 'openReflection:2:255',
      label: "Open A Siddiqui's reflection on QuranReflect",
    },
  ]);
  action(verseRow, 'openReflection:2:255');
  expect(mockLink.open).toHaveBeenCalledWith('2:255');

  // The row's own tap still selects the verse.
  act(() => verseRow.props.onPress());
  expect(onVersePress).toHaveBeenCalledTimes(1);
});

it('offers one action per card in a merged row, each opening its own link', () => {
  mockLink.cards = ['103:1', '103:2'];
  let verseRow = row();
  expect(verseRow.props.accessibilityActions).toEqual([
    {
      name: 'openReflection:103:1',
      label: "Open A Siddiqui's reflection on QuranReflect (103:1)",
    },
    {
      name: 'openReflection:103:2',
      label: "Open A Siddiqui's reflection on QuranReflect (103:2)",
    },
  ]);
  action(verseRow, 'openReflection:103:2');
  action(verseRow, 'openReflection:103:1');
  expect(mockLink.open.mock.calls).toEqual([['103:2'], ['103:1']]);

  // One card goes away: the other's action stays.
  mockLink.cards = ['103:2'];
  verseRow = row(true);
  expect(verseRow.props.accessibilityActions).toEqual([
    {
      name: 'openReflection:103:2',
      label: "Open A Siddiqui's reflection on QuranReflect",
    },
  ]);
});

// @ai-start
it("offers a card's buttons next to its link, named without the ayah for one card", () => {
  mockLink.cards = ['2:255'];
  mockLink.withLike = true;
  const verseRow = row();
  expect(verseRow.props.accessibilityActions).toEqual(
    expect.arrayContaining([
      {
        name: 'openReflection:2:255',
        label: "Open A Siddiqui's reflection on QuranReflect",
      },
      {name: 'likeReflection:2:255', label: 'Like'},
    ]),
  );
  expect(verseRow.props.accessibilityActions).toHaveLength(2);
  action(verseRow, 'likeReflection:2:255');
  expect(mockLink.like).toHaveBeenCalledWith('2:255');
  expect(mockLink.open).not.toHaveBeenCalled();
});
// @ai-end

it('offers no action while no reflection is shown', () => {
  mockLink.cards = [];
  expect(row().props.accessibilityActions).toBeUndefined();
});
