// @ai-generated
import React, {act} from 'react';
import {Text} from 'react-native';
import TestRenderer, {
  type ReactTestInstance,
  type ReactTestRenderer,
} from 'react-test-renderer';
import {RECITERS, Reciter, Rewayat} from '@/data/reciterData';
import {useReciterStore} from '@/store/reciterStore';
import {useSettings} from '@/hooks/useSettings';
import DefaultReciterScreen from '@/app/(tabs)/(d.settings)/default-reciter';

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {text: '#06151C', background: '#f4f3ec'},
      fonts: {regular: 'R', semiBold: 'S', bold: 'B'},
      typography: {mediumSize: 14, smallSize: 12},
      isDarkMode: false,
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/search/SearchField', () => {
  const {TextInput} = jest.requireActual('react-native');
  return {
    SearchField: (props: {
      value: string;
      onChangeText: (s: string) => void;
      placeholder: string;
    }) => (
      <TextInput
        value={props.value}
        onChangeText={props.onChangeText}
        placeholder={props.placeholder}
      />
    ),
  };
});
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/utils/haptics', () => ({lightHaptics: jest.fn()}));
// @ai-start
const mockSetOptions = jest.fn();
jest.mock('expo-router', () => ({
  useFocusEffect: () => undefined,
  useNavigation: () => ({setOptions: mockSetOptions}),
}));
jest.mock('react-native-safe-area-context', () => ({
  useSafeAreaInsets: () => ({top: 0, bottom: 0, left: 0, right: 0}),
}));
jest.mock('@/components/search/SearchHeader', () => {
  const {TextInput} = jest.requireActual('react-native');
  return {
    SEARCH_HEADER_ROW_HEIGHT: 44,
    useHideHeaderWhileSearching: (searching: boolean) =>
      mockSetOptions({headerShown: !searching}),
    SearchHeader: (props: {
      value: string;
      onChangeText: (s: string) => void;
      placeholder: string;
    }) => (
      <TextInput
        testID="search-header"
        value={props.value}
        onChangeText={props.onChangeText}
        placeholder={props.placeholder}
      />
    ),
  };
});
// @ai-end
jest.mock('expo-audio', () => ({createAudioPlayer: jest.fn()}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => ({playback: {state: 'paused'}})},
}));
jest.mock('react-native-reanimated', () => {
  const {View} = jest.requireActual('react-native');
  const anim = {duration: () => anim};
  return {
    __esModule: true,
    default: {View},
    FadeInUp: anim,
    FadeOutUp: anim,
  };
});

const ALL = Array.from({length: 114}, (_, i) => i + 1);
const HAFS = "Hafs A'n Assem";

function rewayah(reciterId: string, style: string): Rewayat {
  const entry = {
    id: `${reciterId}-${style}`,
    reciter_id: reciterId,
    name: HAFS,
    style,
    surah_list: ALL,
  };
  return entry as unknown as Rewayat;
}

function reciter(id: string, name: string, styles: string[]): Reciter {
  return {
    id,
    name,
    date: null,
    image_url: null,
    rewayat: styles.map(style => rewayah(id, style)),
  };
}

beforeEach(() => {
  RECITERS.splice(
    0,
    RECITERS.length,
    reciter('mishary', 'Mishary Alafasi', ['murattal']),
    reciter('minshawi', 'Al-Minshawi', ['murattal', 'mojawwad']),
  );
  useReciterStore.getState().setDefaultReciter(RECITERS[0]);
  useReciterStore.getState().catalogLoaded();
});

let mounted: ReactTestRenderer | null = null;

afterEach(() => {
  act(() => {
    mounted?.unmount();
    jest.runOnlyPendingTimers();
  });
  mounted = null;
  jest.useRealTimers();
});

function render(): ReactTestRenderer {
  jest.useFakeTimers();
  let renderer: ReactTestRenderer | null = null;
  act(() => {
    renderer = TestRenderer.create(<DefaultReciterScreen />);
    jest.runOnlyPendingTimers();
  });
  if (!renderer) throw new Error('Screen did not render');
  mounted = renderer;
  return renderer;
}

function texts(renderer: ReactTestRenderer, label: string) {
  return renderer.root.findAll(
    n => n.type === Text && n.props.children === label,
  );
}

/** Presses the nearest pressable around the first text with this label. */
function press(renderer: ReactTestRenderer, label: string) {
  let node: ReactTestInstance | null = texts(renderer, label)[0] ?? null;
  while (node && typeof node.props.onPress !== 'function') node = node.parent;
  if (!node) throw new Error(`Nothing pressable labelled ${label}`);
  const target = node;
  act(() => {
    target.props.onPress();
  });
}

it('shows the default reciter and lists every full-Quran reciter', () => {
  const screen = render();
  expect(texts(screen, 'Mishary Alafasi').length).toBeGreaterThan(0);
  expect(texts(screen, 'Al-Minshawi')).toHaveLength(1);
});

it('sets a new default from the list and can undo it', () => {
  const screen = render();
  press(screen, 'Al-Minshawi');
  expect(useReciterStore.getState().defaultReciter.id).toBe('minshawi');
  expect(texts(screen, 'Al-Minshawi is your default reciter')).toHaveLength(1);

  // The hero now offers the reciter's recitations.
  press(screen, 'Mojawwad');
  expect(useSettings.getState().reciterPreferences.minshawi).toBe(
    'minshawi-mojawwad',
  );

  press(screen, 'Undo');
  expect(useReciterStore.getState().defaultReciter.id).toBe('mishary');
});

it('undo restores the previous default and recitation choices', () => {
  useSettings.setState({reciterPreferences: {mishary: 'mishary-murattal'}});
  const screen = render();
  press(screen, 'Al-Minshawi');
  press(screen, 'Mojawwad');
  press(screen, 'Undo');
  expect(useReciterStore.getState().defaultReciter.id).toBe('mishary');
  expect(useSettings.getState().reciterPreferences).toEqual({
    mishary: 'mishary-murattal',
  });
  // The screen follows the store: Al-Minshawi is back to a plain row.
  expect(texts(screen, 'Al-Minshawi')).toHaveLength(1);
  expect(texts(screen, 'Mojawwad')).toHaveLength(0);
});

it('switches between playing the default and asking each time', () => {
  const screen = render();
  press(screen, 'Ask each time');
  expect(useSettings.getState().askEveryTime).toBe(true);
  press(screen, 'Play my default');
  expect(useSettings.getState().askEveryTime).toBe(false);
  expect(useSettings.getState().defaultReciterSelection).toBe('useDefault');
});

// @ai-start
it('opens search mode from the field: the capsule replaces the header', () => {
  const screen = render();
  expect(screen.root.findAllByProps({testID: 'search-header'})).toHaveLength(0);
  const field = screen.root.find(
    n => n.props.accessibilityRole === 'search' && !!n.props.onPress,
  );
  act(() => field.props.onPress());
  expect(mockSetOptions).toHaveBeenLastCalledWith({headerShown: false});
  const header = screen.root.findByProps({testID: 'search-header'});
  act(() => header.props.onChangeText('Minshawi'));
  expect(texts(screen, 'Al-Minshawi')).toHaveLength(1);
  // The hero and the rest of the page step aside while searching.
  expect(texts(screen, 'Ask each time')).toHaveLength(0);
});
// @ai-end
