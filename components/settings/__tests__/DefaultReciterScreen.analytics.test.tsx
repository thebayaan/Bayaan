// @ai-generated
/**
 * Settings → Default reciter: choosing another reciter is a reciter
 * selected (`reciter_selected`); tapping the current one again is not.
 */
import React from 'react';
import TestRenderer, {act} from 'react-test-renderer';

const mockBack = jest.fn();
jest.mock('expo-router', () => ({useRouter: () => ({back: mockBack})}));
jest.mock('expo-router/react-navigation', () => ({useHeaderHeight: () => 0}));
jest.mock('@/hooks/useGlassProps', () => ({USE_GLASS: false}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#111111',
        textSecondary: '#555555',
        textTertiary: '#888888',
        background: '#ffffff',
      },
    },
  }),
}));
jest.mock('@/components/ReciterImage', () => ({ReciterImage: () => null}));
jest.mock('@/components/SearchInput', () => {
  const {TextInput} = jest.requireActual('react-native');
  return {SearchInput: TextInput};
});
jest.mock('@/components/ReciterItem', () => {
  const {Pressable, Text} = jest.requireActual('react-native');
  return {
    ReciterItem: ({item, onPress}: {item: {name: string}; onPress(): void}) => (
      <Pressable testID="reciter-row" onPress={onPress}>
        <Text>{item.name}</Text>
      </Pressable>
    ),
  };
});

// The catalogue: two reciters with the whole Quran.
jest.mock('@/data/reciterData', () => {
  const surahList = Array.from({length: 114}, (_, i) => i + 1);
  const reciter = (id: string, name: string) => ({
    id,
    name,
    rewayat: [{id: `${id}-hafs`, name: 'Hafs', surah_list: surahList}],
  });
  return {
    RECITERS: [
      reciter('reciter-a', 'Reciter A'),
      reciter('reciter-b', 'Reciter B'),
    ],
  };
});
jest.mock('@/utils/search/catalog', () => ({
  rankReciters: (_query: string, reciters: unknown[]) => reciters,
}));

const mockSetDefaultReciter = jest.fn();
// Reciter A is the default.
jest.mock('@/store/reciterStore', () => ({
  useReciterStore: (select: (s: object) => unknown) =>
    select({
      defaultReciter: jest.requireMock('@/data/reciterData').RECITERS[0],
      setDefaultReciter: mockSetDefaultReciter,
    }),
}));

const mockTrackReciterSelected = jest.fn();
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {
    trackReciterSelected: (...args: unknown[]) =>
      mockTrackReciterSelected(...args),
  },
}));

import DefaultReciterScreen from '@/app/(tabs)/(d.settings)/default-reciter';
import {RECITERS} from '@/data/reciterData';

const [RECITER_A, RECITER_B] = RECITERS;

declare const global: {IS_REACT_ACT_ENVIRONMENT?: boolean};
global.IS_REACT_ACT_ENVIRONMENT = true;

let renderer: TestRenderer.ReactTestRenderer | null = null;

beforeEach(() => {
  mockBack.mockClear();
  mockSetDefaultReciter.mockClear();
  mockTrackReciterSelected.mockClear();
  act(() => {
    renderer = TestRenderer.create(<DefaultReciterScreen />);
  });
  // A search lists the reciters to choose from.
  const search = renderer?.root.find(
    n => typeof n.props.onChangeText === 'function',
  );
  if (!search) throw new Error('no search field');
  act(() => search.props.onChangeText('reciter'));
});

afterEach(() => {
  act(() => renderer?.unmount());
  renderer = null;
});

function tap(name: string) {
  const row = renderer?.root
    .findAll(n => n.props.testID === 'reciter-row')
    .find(n => n.findAll(c => c.props.children === name).length > 0);
  if (!row) throw new Error(`no row for ${name}`);
  act(() => row.props.onPress());
}

it('opening the screen sends nothing', () => {
  expect(mockTrackReciterSelected).not.toHaveBeenCalled();
});

it('choosing another reciter sends reciter_selected', () => {
  tap('Reciter B');
  expect(mockSetDefaultReciter).toHaveBeenCalledWith(RECITER_B);
  expect(mockTrackReciterSelected).toHaveBeenCalledTimes(1);
  expect(mockTrackReciterSelected).toHaveBeenCalledWith({
    reciter_id: 'reciter-b',
    reciter_name: 'Reciter B',
  });
});

it('tapping the current default again sends none', () => {
  tap('Reciter A');
  expect(mockSetDefaultReciter).toHaveBeenCalledWith(RECITER_A);
  expect(mockTrackReciterSelected).not.toHaveBeenCalled();
});
