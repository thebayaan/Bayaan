// @ai-generated
import React from 'react';
import {StyleSheet} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {TrackItem} from '../TrackItem';
import {SurahOptionsContext} from '@/components/sheets/options/SurahOptionsContext';
import type {Surah} from '@/data/surahData';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#000000',
        textSecondary: '#666666',
        background: '#ffffff',
        card: '#eeeeee',
        border: '#dddddd',
      },
      fonts: {regular: 'r'},
    },
  }),
}));
jest.mock('react-i18next', () => ({
  useTranslation: () => ({t: (key: string) => key}),
}));
jest.mock('@/i18n/format', () => ({
  getReciterDisplayName: (r: {name: string}) => r.name,
  getSurahDisplayName: (s: {name: string}) => s.name,
  localizeDigits: (n: number) => String(n),
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: (id: string) =>
    id === 'r1'
      ? {
          id: 'r1',
          name: 'Mishary Alafasi',
          rewayat: [{id: 'w1', name: "Hafs A'n Assem", style: 'murattal'}],
        }
      : undefined,
  getSurahById: (id: number) => ({
    id,
    name: 'Al-Fatihah',
    verses_count: 7,
    revelation_place: 'makkah',
  }),
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: (select: (state: unknown) => unknown) =>
    select({
      playback: {state: 'paused'},
      queue: {currentIndex: -1, tracks: []},
    }),
}));
jest.mock('@/services/player/store/downloadSelectors', () => ({
  useDownloadProgress: () => 0,
  useIsDownloadedForPlayback: () => false,
  useIsDownloading: () => false,
}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/NowPlayingIndicator', () => ({
  NowPlayingIndicator: () => null,
}));
jest.mock('@/components/GradientText', () => ({GradientText: () => null}));
jest.mock('@/components/CircularProgress', () => ({
  CircularProgress: () => null,
}));
jest.mock('@expo/vector-icons', () => ({
  Feather: () => null,
  Ionicons: () => null,
}));

let mockIsTablet = true;
jest.mock('@/hooks/useResponsive', () => ({
  useResponsive: () => ({isTablet: mockIsTablet, width: 1024}),
}));

const MockMenu = jest.fn(({children}: {children?: React.ReactNode}) => (
  <>{children}</>
));
const context = {
  build: (surah: Surah) => ({surah, reciterId: 'r1', rewayatId: 'w1'}),
  Menu: MockMenu,
};

function mount(
  onOptionsPress = jest.fn(),
  onLongPress?: () => void,
  onPress = jest.fn(),
) {
  let renderer!: TestRenderer.ReactTestRenderer;
  act(() => {
    renderer = TestRenderer.create(
      <SurahOptionsContext.Provider value={context}>
        <TrackItem
          reciterId="r1"
          surahId="1"
          rewayatId="w1"
          onPress={onPress}
          onOptionsPress={onOptionsPress}
          onLongPress={onLongPress}
        />
      </SurahOptionsContext.Provider>,
    );
  });
  return renderer;
}

const findOptionsZone = (r: TestRenderer.ReactTestRenderer) =>
  r.root.findAll(n => {
    const flat = StyleSheet.flatten(n.props.style);
    return (
      typeof n.type !== 'string' &&
      flat?.width === '20%' &&
      flat?.alignSelf === 'stretch'
    );
  })[0];

const menuTriggers = () =>
  MockMenu.mock.calls.map(([props]) => (props as {trigger?: string}).trigger);

beforeEach(() => {
  MockMenu.mockClear();
  mockIsTablet = true;
});

describe('TrackItem native options menu', () => {
  it('uses an overlay menu on ••• without wrapping the row in a long-press host on tablets', () => {
    const onPress = jest.fn();
    const onOptionsPress = jest.fn();
    const onLongPress = jest.fn();
    const r = mount(onOptionsPress, onLongPress, onPress);

    // List rows disable long-press context menu hosts (#529 / listRowContextMenusEnabled).
    expect(menuTriggers()).not.toContain('longPress');
    expect(
      MockMenu.mock.calls.some(
        ([props]) => (props as {layout?: string}).layout === 'overlay',
      ),
    ).toBe(true);

    // Play zone preserves the caller's onLongPress when no row context menu wraps it.
    const playZone = r.root.findAll(
      n => typeof n.type !== 'string' && n.props.onPress === onPress,
    )[0];
    expect(playZone.props.onLongPress).toBe(onLongPress);

    // Options zone delegates taps to the overlay native menu rather than opening the sheet.
    const optionsZone = findOptionsZone(r);
    expect(optionsZone.props.onPress).toBeUndefined();
    expect(onOptionsPress).not.toHaveBeenCalled();
  });

  it('uses an overlay menu on ••• on phones too without wrapping the row in a long-press host', () => {
    mockIsTablet = false;
    const onPress = jest.fn();
    const onOptionsPress = jest.fn();
    const onLongPress = jest.fn();
    const r = mount(onOptionsPress, onLongPress, onPress);

    expect(menuTriggers()).not.toContain('longPress');
    expect(
      MockMenu.mock.calls.some(
        ([props]) => (props as {layout?: string}).layout === 'overlay',
      ),
    ).toBe(true);
    const playZone = r.root.findAll(
      n => typeof n.type !== 'string' && n.props.onPress === onPress,
    )[0];
    expect(playZone.props.onLongPress).toBe(onLongPress);
    const optionsZone = findOptionsZone(r);
    expect(optionsZone.props.onPress).toBeUndefined();
  });
});
