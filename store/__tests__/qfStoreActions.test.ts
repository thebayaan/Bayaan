// @ai-generated
// Quran Foundation actions sent by stores: only a person's change sends,
// never a value the store already had.
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/analytics/AnalyticsService', () => ({
  analyticsService: {trackFavoriteToggled: jest.fn()},
}));
jest.mock('@/services/analytics/qf/qfAction', () => ({
  ...jest.requireActual('@/services/analytics/qf/qfAction'),
  qfAction: jest.fn(),
}));

import {qfAction} from '@/services/analytics/qf/qfAction';
import {useMushafSettingsStore} from '../mushafSettingsStore';
import {useLovedStore} from '@/services/player/store/lovedStore';
import {useFavoriteRecitersStore} from '@/services/player/store/favoriteRecitersStore';
import type {Reciter} from '@/data/reciterData';

const sent = () =>
  (qfAction as jest.Mock).mock.calls.map(([name, props]) => ({name, props}));

beforeEach(() => (qfAction as jest.Mock).mockClear());

describe('mushaf display settings', () => {
  it('sends each toggle with its new value', () => {
    useMushafSettingsStore.setState({showTranslation: false, showWBW: true});
    useMushafSettingsStore.getState().toggleTranslation();
    useMushafSettingsStore.getState().toggleWBW();
    expect(sent()).toEqual([
      {
        name: 'display_setting_changed',
        props: {setting: 'translation', value: 'on'},
      },
      {
        name: 'display_setting_changed',
        props: {setting: 'word_by_word', value: 'off'},
      },
    ]);
  });

  it('sends a view change only when the view changes', () => {
    const {viewMode} = useMushafSettingsStore.getState();
    useMushafSettingsStore.getState().setViewMode(viewMode);
    expect(sent()).toEqual([]);
    const other = viewMode === 'list' ? 'mushaf' : 'list';
    useMushafSettingsStore.getState().setViewMode(other);
    expect(sent()).toEqual([
      {
        name: 'mushaf_view_changed',
        props: {reading_mode: other === 'list' ? 'verse-by-verse' : 'arabic'},
      },
    ]);
  });
});

describe('loved recitations', () => {
  beforeEach(() => useLovedStore.setState({tracks: []}));

  it('sends loved, then unloved', () => {
    useLovedStore.getState().toggleLoved('r1', '36', 'hafs');
    useLovedStore.getState().toggleLoved('r1', '36', 'hafs');
    expect(sent()).toEqual([
      {
        name: 'recitation_loved',
        props: {surah_number: 36, recitation_id: 'r1', rewayah_id: 'hafs'},
      },
      {
        name: 'recitation_unloved',
        props: {surah_number: 36, recitation_id: 'r1', rewayah_id: 'hafs'},
      },
    ]);
  });

  it('sends nothing without a surah number from 1 to 114', () => {
    for (const surah of ['', '0', '115', 'abc', undefined])
      useLovedStore.getState().toggleLoved('r1', surah as string, 'hafs');
    expect(sent()).toEqual([]);
  });

  it('sends nothing for an own upload', () => {
    useLovedStore.getState().toggleLoved('r1', '36', '', 'upload-1');
    expect(sent()).toEqual([]);
  });
});

describe('favourite reciters', () => {
  beforeEach(() =>
    useFavoriteRecitersStore.setState({
      favoriteReciterIds: [],
      favoriteReciters: {},
    }),
  );

  it('sends added and removed once each', () => {
    const reciter = {id: 'r9', name: 'R'} as unknown as Reciter;
    const store = useFavoriteRecitersStore.getState();
    store.addFavoriteReciter(reciter);
    store.addFavoriteReciter(reciter);
    store.removeFavoriteReciter('r9');
    store.removeFavoriteReciter('r9');
    expect(sent()).toEqual([
      {name: 'reciter_favorited', props: {recitation_id: 'r9'}},
      {name: 'reciter_unfavorited', props: {recitation_id: 'r9'}},
    ]);
  });
});
