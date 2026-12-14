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

// The slot stands in for the reflection card: once its reflection is shown,
// it hands the row its link.
const mockLink = {shown: false, open: jest.fn()};
jest.mock('@/components/mushaf/AyahCommunityReflections', () => {
  const {useContext, useEffect} = jest.requireActual('react');
  const {ReflectionLinkContext} = jest.requireActual(
    '@/components/mushaf/reflectionLinkAction',
  );
  return {
    AyahCommunityReflections: () => {
      const register = useContext(ReflectionLinkContext);
      useEffect(
        () =>
          mockLink.shown
            ? register({
                label: "Open A Siddiqui's reflection on QuranReflect",
                open: mockLink.open,
              })
            : undefined,
        [register],
      );
      return null;
    },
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

function row(): TestRenderer.ReactTestInstance {
  act(() => {
    renderer = TestRenderer.create(
      <VerseItem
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
      />,
    );
  });
  return renderer!.root.findAll(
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
  onVersePress.mockClear();
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

it('offers the reflection link as an action of the row', () => {
  mockLink.shown = true;
  const verseRow = row();
  expect(verseRow.props.accessibilityActions).toEqual([
    {
      name: 'openReflection',
      label: "Open A Siddiqui's reflection on QuranReflect",
    },
  ]);
  act(() =>
    verseRow.props.onAccessibilityAction({
      nativeEvent: {actionName: 'openReflection'},
    }),
  );
  expect(mockLink.open).toHaveBeenCalledTimes(1);

  // The row's own tap still selects the verse.
  act(() => verseRow.props.onPress());
  expect(onVersePress).toHaveBeenCalledTimes(1);
});

it('offers no action while no reflection is shown', () => {
  mockLink.shown = false;
  expect(row().props.accessibilityActions).toBeUndefined();
});
