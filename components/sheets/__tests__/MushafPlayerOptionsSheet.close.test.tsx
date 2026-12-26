// @ai-generated
/**
 * What the mushaf play options sheet leaves in the player store when it
 * closes (components/sheets/MushafPlayerOptionsSheet.tsx): the real sheet
 * over the real store.
 *
 *  - closed without Play: the start verse it was opened for is forgotten
 *    (it used to become the start of the next Play on any page), and so is
 *    a range no playback is using;
 *  - closed by Play: the range Play applied stays.
 *
 * And that a person can close it while a range picker is open: the drag stays
 * on, and a phone keeps a dimmed strip above the sheet.
 */

import React, {act} from 'react';
import {Dimensions, StyleSheet, type ViewStyle} from 'react-native';
import TestRenderer from 'react-test-renderer';
import type {SheetProps} from 'react-native-actions-sheet';

// Strings come from the app's English resources (test-utils/setupI18n.ts).

interface MockSheetProps {
  children: React.ReactNode;
  onBeforeClose?: () => void;
  gestureEnabled?: boolean;
  containerStyle?: object;
  indicatorStyle?: object;
}
jest.mock('@/components/sheets/AdaptiveActionSheet', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: ({children, ...props}: MockSheetProps) => (
      <MockView testID="sheet" {...props}>
        {children}
      </MockView>
    ),
  };
});
const mockHideSheet = jest.fn();
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {
    show: jest.fn(),
    hide: (...args: unknown[]) => mockHideSheet(...args),
  },
}));
jest.mock('@/components/sheets/SheetGestures', () => {
  const {ScrollView: MockScrollView, View: MockView} =
    jest.requireActual('react-native');
  return {
    SheetScrollView: (props: object) => (
      <MockScrollView {...props} testID="sheet-scroll" />
    ),
    SheetNestedScrollView: MockScrollView,
    SheetFooter: (props: object) => (
      <MockView {...props} testID="sheet-footer" />
    ),
  };
});
jest.mock('react-native-reanimated', () => {
  const {View: MockView} = jest.requireActual('react-native');
  return {
    __esModule: true,
    default: {View: MockView},
    useAnimatedStyle: () => ({}),
    useSharedValue: (v: number) => ({value: v}),
    withTiming: (v: number) => v,
  };
});
let mockInsets = {top: 0, bottom: 0, left: 0, right: 0};
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => mockInsets,
  // @ai: useSheetBottomPadding reads the insets from the context.
  SafeAreaInsetsContext: jest
    .requireActual('react')
    .createContext({top: 0, bottom: 0, left: 0, right: 0}),
}));
// @ai: the Choose verses view (Skia verse text) is not opened here.
jest.mock('../mushaf-player/VersePicker', () => ({VersePicker: () => null}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#111111', textSecondary: '#555555', background: '#fff'},
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Ionicons: () => null}));
jest.mock('@/store/mushafSettingsStore', () => {
  const settings = {rewayah: 'hafs'};
  const useMushafSettingsStore = (select: (s: object) => unknown) =>
    select(settings);
  useMushafSettingsStore.getState = () => settings;
  return {useMushafSettingsStore};
});
jest.mock('@/hooks/useRewayahVerseUnits', () => ({
  useRewayahVerseUnits: () => ({units: null}),
}));
jest.mock('@/utils/playbackVerseUnits', () => ({
  readyVerseUnits: () => null,
  canShowRewayahVerses: () => true,
  subscribeVerseUnitsChanges: () => () => undefined,
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {
    getOrderedVerseKeysForPage: () => ['2:30', '2:31', '2:32'],
  },
}));

// mushafPlayerStore's playback dependencies: no timings can be loaded, so a
// start fails once its surah was asked for.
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

import {MushafPlayerOptionsSheet} from '../MushafPlayerOptionsSheet';
import {useMushafPlayerStore} from '@/store/mushafPlayerStore';

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

const initial = useMushafPlayerStore.getState();
const st = () => useMushafPlayerStore.getState();
let renderer: TestRenderer.ReactTestRenderer | null = null;

async function open() {
  const props = {
    sheetId: 'mushaf-player-options',
    payload: {currentPage: 5},
  } as SheetProps<'mushaf-player-options'>;
  await act(async () => {
    renderer = TestRenderer.create(<MushafPlayerOptionsSheet {...props} />);
  });
}

/** The sheet goes away: swiped down, backdrop, back, or hidden by Play. */
function close() {
  const sheet = renderer!.root.find(n => n.props.testID === 'sheet');
  act(() => {
    sheet.props.onBeforeClose();
  });
}

/**
 * The sheet's Play button (it starts playback and hides the sheet): the
 * button in its pinned footer. @ai
 */
function playButton() {
  const footer = renderer!.root.find(n => n.props.testID === 'sheet-footer');
  return footer.findAll(n => typeof n.props.onPress === 'function')[0];
}

async function pressPlay() {
  const target = playButton();
  if (!target) throw new Error('no Play button');
  await act(async () => {
    target.props.onPress();
    for (let i = 0; i < 10; i++) await Promise.resolve();
  });
}

/** Opens a range picker: a press on its row. */
async function openPicker(label: 'Starting Verse' | 'Ending Verse') {
  const row = renderer!.root
    .findAll(
      n =>
        typeof n.props.onPress === 'function' &&
        n.findAll(c => c.props.children === label).length > 0,
    )
    .pop();
  if (!row) throw new Error(`no row ${label}`);
  await act(async () => {
    row.props.onPress();
  });
}

const byTestID = (testID: string) =>
  renderer!.root.find(n => n.props.testID === testID);

function setWindow(width: number, height: number) {
  const size = {width, height, scale: 3, fontScale: 1};
  act(() => {
    Dimensions.set({window: size, screen: size});
  });
}

/** What the sheet at its full height leaves free under the status bar. */
function dimmedStrip(windowHeight: number): number {
  const flat = (style: unknown): ViewStyle =>
    StyleSheet.flatten(style as ViewStyle) ?? {};
  const n = (value: unknown) => (typeof value === 'number' ? value : 0);
  const sheet = byTestID('sheet');
  const footer = byTestID('sheet-footer');
  const play = footer.find(c => c.props.disabled !== undefined);
  const container = flat(sheet.props.containerStyle);
  const footerStyle = flat(footer.props.style);
  // react-native-actions-sheet: 5 above and below the handle, and the bottom
  // inset under the content
  const handle = 5 + n(flat(sheet.props.indicatorStyle).height) + 5;
  const sheetHeight =
    handle +
    n(container.paddingTop) +
    n(flat(byTestID('sheet-scroll').props.style).maxHeight) +
    n(footerStyle.paddingTop) +
    n(flat(play.props.style).height) +
    n(footerStyle.paddingBottom) +
    mockInsets.bottom;
  return windowHeight - mockInsets.top - sheetHeight;
}

const initialWindow = Dimensions.get('window');

beforeEach(() => {
  mockInsets = {top: 0, bottom: 0, left: 0, right: 0};
  mockHideSheet.mockClear();
  useMushafPlayerStore.setState(initial, true);
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
  jest.spyOn(console, 'log').mockImplementation(() => undefined);
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
  setWindow(initialWindow.width, initialWindow.height);
  jest.restoreAllMocks();
});

it('closed without Play: the start verse it was opened for is forgotten', async () => {
  // Play on a verse before a reciter was chosen
  useMushafPlayerStore.setState({pendingStartVerseKey: '36:1'});
  await open();
  close();
  expect(st().pendingStartVerseKey).toBeNull();
  expect(st().pendingStartUnit).toBeNull();
});

it('closed without Play while nothing plays: a range left by a failed start goes too', async () => {
  useMushafPlayerStore.setState({
    rewayatId: 'hafs-clean',
    reciterName: 'Test Reciter',
    rangeStart: {surah: 112, ayah: 3},
    rangeEnd: {surah: 112, ayah: 4},
  });
  await open();
  close();
  expect(st()).toMatchObject({rangeStart: null, rangeEnd: null});
});

it('closed without Play during playback: the range being played stays', async () => {
  useMushafPlayerStore.setState({
    rewayatId: 'hafs-clean',
    reciterName: 'Test Reciter',
    playbackState: 'paused',
    rangeStart: {surah: 2, ayah: 30},
    rangeEnd: {surah: 2, ayah: 37},
  });
  await open();
  close();
  expect(st().rangeStart).toEqual({surah: 2, ayah: 30});
  expect(st().rangeEnd).toEqual({surah: 2, ayah: 37});
});

it('closed by Play: the range it applied stays, also when the start failed', async () => {
  useMushafPlayerStore.setState({
    rewayatId: 'hafs-clean',
    reciterName: 'Test Reciter',
  });
  await open();
  await pressPlay();
  expect(mockHideSheet).toHaveBeenCalledWith('mushaf-player-options');
  // no timings: the start failed and nothing plays
  expect(st().playbackState).toBe('idle');
  close();
  // the page's first to last verse, kept for a retry with another reciter
  expect(st().rangeStart).toEqual({surah: 2, ayah: 30});
  expect(st().rangeEnd).toEqual({surah: 2, ayah: 32});
});

it('keeps the sheet drag off Play', async () => {
  await open();
  // @ai: Play is the button the SheetFooter holds.
  expect(playButton()).toBeTruthy();
});

it.each(['Starting Verse', 'Ending Verse'] as const)(
  'a swipe down can close the sheet while the picker of %s is open',
  async label => {
    await open();
    expect(byTestID('sheet').props.gestureEnabled).toBe(true);
    await openPicker(label);
    expect(byTestID('sheet').props.gestureEnabled).toBe(true);
  },
);

it('a phone keeps a dimmed strip of 48 above the sheet, also after it turns', async () => {
  mockInsets = {top: 62, bottom: 34, left: 0, right: 0};
  setWindow(402, 874);
  await open();
  await openPicker('Starting Verse');
  expect(dimmedStrip(874)).toBeCloseTo(48);

  mockInsets = {top: 0, bottom: 20, left: 62, right: 62};
  setWindow(874, 402);
  expect(dimmedStrip(402)).toBeCloseTo(48);
});

it('a tablet gets no height limit from the sheet: the card has its own', async () => {
  setWindow(820, 1180);
  await open();
  const style = StyleSheet.flatten(byTestID('sheet-scroll').props.style);
  expect(style.maxHeight).toBeUndefined();
});
