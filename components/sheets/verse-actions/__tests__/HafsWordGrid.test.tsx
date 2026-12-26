// @ai-generated
/**
 * HafsWordGrid: shared Hafs grid setup for WordStudyContent and WBWContent
 * (mushaf font, tajweed, Allah-name highlight, Skia fontMgr gating,
 * Digital Khatt Hafs-readiness remount, and tap/long-press forwarding).
 */
import React, {act} from 'react';
import TestRenderer from 'react-test-renderer';

const mockState = {
  themeDark: false,
  dkReady: true,
  dkInit: true,
  preloadInit: true,
  fontMgr: {tag: 'mock-font-mgr'},
  listeners: new Set<() => void>(),
  mounts: 0,
  lastProps: null as Record<string, unknown> | null,
};

jest.mock('@/components/player/v2/PlayerContent/QuranView/WBWVerseView', () => {
  const ReactActual = jest.requireActual('react');
  return {
    WBWVerseView: (props: Record<string, unknown>) => {
      ReactActual.useEffect(() => {
        mockState.mounts += 1;
      }, []);
      mockState.lastProps = props;
      return null;
    },
  };
});
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: mockState.themeDark,
      colors: {text: mockState.themeDark ? '#ffffff' : '#111111'},
    },
  }),
}));
jest.mock('@/hooks/useMushafFontMgr', () => ({
  useMushafFontMgr: () => mockState.fontMgr,
}));
jest.mock('@/services/mushaf/MushafPreloadService', () => ({
  mushafPreloadService: {
    get initialized() {
      return mockState.preloadInit;
    },
  },
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {
    get initialized() {
      return mockState.dkInit;
    },
    isRewayahReady: () => mockState.dkReady,
    subscribeCacheChanges: (listener: () => void) => {
      mockState.listeners.add(listener);
      return () => {
        mockState.listeners.delete(listener);
      };
    },
  },
}));

import {getAllahNameHighlightColorHex} from '@/constants/mushafAllahHighlight';
import {
  getDkFontFamily,
  useMushafSettingsStore,
} from '@/store/mushafSettingsStore';
import {useTajweedStore} from '@/store/tajweedStore';
import {HafsWordGrid} from '../HafsWordGrid';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;

beforeEach(() => {
  mockState.themeDark = false;
  mockState.dkReady = true;
  mockState.dkInit = true;
  mockState.preloadInit = true;
  mockState.mounts = 0;
  mockState.lastProps = null;
  mockState.listeners.clear();
  useMushafSettingsStore.setState({
    mushafRenderer: 'dk_v2',
    arabicFontSize: 28,
    arabicTextWeight: 'bold',
    showTajweed: true,
    showAllahNameHighlight: true,
    allahNameHighlightColor: 'gold',
  });
  useTajweedStore.setState({indexedTajweedData: null});
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

it('wires mushaf font, tajweed, Allah highlight, fontMgr and defaults to tap-to-select', () => {
  const onWordPress = jest.fn();
  act(() => {
    renderer = TestRenderer.create(
      <HafsWordGrid
        verseKey="1:4"
        wordRange={{first: 1, last: 3}}
        rewayah="warsh"
        onWordPress={onWordPress}
        selectedWordPosition={2}
      />,
    );
  });

  expect(mockState.lastProps).toMatchObject({
    verseKey: '1:4',
    wordRange: {first: 1, last: 3},
    rewayah: 'warsh',
    textColor: '#111111',
    arabicFontSize: 28,
    dkFontFamily: getDkFontFamily('dk_v2', 'hafs'),
    fontMgr: mockState.fontMgr,
    showTranslation: false,
    showTransliteration: false,
    onWordPress,
    selectedWordPosition: 2,
    showTajweed: true,
    arabicTextWeight: 'bold',
    showAllahNameHighlight: true,
    allahNameHighlightColor: getAllahNameHighlightColorHex('gold', false),
    onTap: undefined,
  });
});

it('passes fontMgr=null until both preload and DigitalKhatt are initialized', () => {
  mockState.preloadInit = false;
  act(() => {
    renderer = TestRenderer.create(
      <HafsWordGrid
        verseKey="1:1"
        onWordPress={() => undefined}
        selectedWordPosition={null}
      />,
    );
  });
  expect(mockState.lastProps?.fontMgr).toBeNull();
});

it('remounts WBWVerseView when Hafs words become ready in the side cache', () => {
  mockState.dkReady = false;
  act(() => {
    renderer = TestRenderer.create(
      <HafsWordGrid
        verseKey="1:7"
        rewayah="warsh"
        showTranslation
        showTransliteration
        onWordPress={() => undefined}
        selectedWordPosition={null}
        onTap={() => undefined}
      />,
    );
  });
  expect(mockState.mounts).toBe(1);
  expect(typeof mockState.lastProps?.onTap).toBe('function');

  act(() => {
    mockState.dkReady = true;
    for (const listener of [...mockState.listeners]) listener();
  });
  expect(mockState.mounts).toBe(2);
});
