// @ai-generated
import {getSheetStack} from 'react-native-actions-sheet';
import {
  clearActiveRemoteTranslationCache,
  setActiveRemoteTranslationCache,
} from '@/utils/translationLookup';
import type {QfEventProps} from '../qfEventCatalog';
import {readerDependencies} from '../qfReaderDependencies';
import {createQfReadingTimer} from '../qfReadingTimer';
import {qfTranslationAction} from '../qfAction';

const defaults = {
  viewMode: 'list',
  rewayah: 'hafs',
  mushafRenderer: 'dk_v1',
  showTranslation: true,
  selectedTranslationId: 'clear-quran',
  showWBW: true,
  showTransliteration: true,
  showCommunityReflections: true,
};
const mockSettings = {...defaults};
const mockPlayer = {sheetMode: 'hidden'};

const mockTrack = jest.fn();
jest.mock('../index', () => ({qfAnalytics: {track: mockTrack}}));
jest.mock('react-native-actions-sheet', () => ({getSheetStack: jest.fn()}));
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: {getState: () => mockSettings},
}));
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {getState: () => mockPlayer},
}));
jest.mock('@/services/mushaf/MushafVerseMapService', () => ({
  mushafVerseMapService: {getOrderedVerseKeysForPage: () => ['1:1', '1:2']},
}));

beforeEach(() => {
  jest.useFakeTimers();
  Object.assign(mockSettings, defaults);
  mockPlayer.sheetMode = 'hidden';
  jest.mocked(getSheetStack).mockReturnValue([]);
});
afterEach(() => {
  clearActiveRemoteTranslationCache();
  jest.useRealTimers();
});

function startReading() {
  const sent: QfEventProps['quran_reading_time'][] = [];
  const timer = createQfReadingTimer({
    ...readerDependencies,
    track: props => sent.push(props),
  });
  timer.showPages([1]);
  return {timer, sent};
}

it('flushes and pauses under stacked sheets and the full player without a blur', () => {
  const {timer, sent} = startReading();
  jest.advanceTimersByTime(2_000);
  const verse = {id: 'verse-actions', context: 'global'};
  jest.mocked(getSheetStack).mockReturnValue([verse]);
  jest.advanceTimersByTime(1_000);
  expect(sent.map(e => e.duration_seconds)).toEqual([2]);
  const layout = {id: 'mushaf-layout', context: 'global'};
  jest.mocked(getSheetStack).mockReturnValue([verse, layout]);
  jest.advanceTimersByTime(5_000);
  jest.mocked(getSheetStack).mockReturnValue([verse]);
  jest.advanceTimersByTime(5_000);
  mockPlayer.sheetMode = 'full';
  jest.mocked(getSheetStack).mockReturnValue([]);
  jest.advanceTimersByTime(5_000);
  expect(sent).toHaveLength(1);
  mockPlayer.sheetMode = 'hidden';
  jest.advanceTimersByTime(3_000);
  timer.stop();
  expect(sent.map(e => e.duration_seconds)).toEqual([2, 3]);
});

it('splits the bucket when the displayed edition or aids change', () => {
  const {sent} = startReading();
  mockSettings.selectedTranslationId = 'en.pickthall';
  jest.advanceTimersByTime(2_000);
  setActiveRemoteTranslationCache('en.pickthall', {'1:1': 'text'});
  jest.advanceTimersByTime(1_000);
  mockSettings.showWBW = false;
  mockSettings.showTransliteration = false;
  mockSettings.showCommunityReflections = false;
  jest.advanceTimersByTime(2_000);
  expect(sent).toHaveLength(3);
  expect(sent[0]).toMatchObject({
    duration_seconds: 2,
    reading_mode: 'verse-by-verse',
    bayaan_translation_id: 'clear-quran',
    word_by_word: true,
    transliteration: true,
    inline_reflections: true,
  });
  expect(sent[0]).not.toHaveProperty('translations');
  expect(sent[1]).toMatchObject({
    duration_seconds: 1,
    bayaan_translation_id: 'en.pickthall',
    translations: [19],
  });
  expect(sent[2]).toMatchObject({
    duration_seconds: 2,
    translations: [19],
    word_by_word: false,
    transliteration: false,
    inline_reflections: false,
    screen: 'mushaf',
  });
});

it('passes through numeric edition IDs only while the translation is shown', () => {
  mockSettings.selectedTranslationId = '20';
  setActiveRemoteTranslationCache('20', {'1:1': 'text'});
  expect(readerDependencies.getSettings()).toMatchObject({
    bayaan_translation_id: '20',
    translations: [20],
  });
  mockSettings.showTranslation = false;
  const hidden = readerDependencies.getSettings();
  expect(hidden).not.toHaveProperty('bayaan_translation_id');
  expect(hidden).not.toHaveProperty('translations');
});

it('keeps an unmapped edition and uses the list page map even with qcf_v2 selected', () => {
  mockSettings.mushafRenderer = 'qcf_v2';
  mockSettings.selectedTranslationId = 'custom.en';
  setActiveRemoteTranslationCache('custom.en', {'1:1': 'text'});
  const props = readerDependencies.getSettings();
  expect(props).toMatchObject({
    mushaf_id: 1,
    mushaf_renderer: 'qcf_v2',
    bayaan_translation_id: 'custom.en',
  });
  expect(props).not.toHaveProperty('translations');
});

it.each([
  ['dk_v1', 'hafs', 1],
  ['dk_v2', 'hafs', 1],
  ['dk_indopak', 'hafs', 1],
  ['qcf_v2', 'hafs', 19],
  ['qcf_v2', 'warsh', 1],
])('reports the page layout for %s with %s', (renderer, rewayah, id) => {
  Object.assign(mockSettings, {
    viewMode: 'mushaf',
    mushafRenderer: renderer,
    rewayah,
  });
  expect(readerDependencies.getSettings()).toEqual({
    reading_mode: 'arabic',
    rewayah_id: rewayah,
    mushaf_renderer: renderer,
    mushaf_id: id,
    word_by_word: false,
    transliteration: false,
    inline_reflections: false,
    screen: 'mushaf',
  });
});

// @ai-start
it('names the translation an action is about, not the edition shown', () => {
  // A download or selection whose text has not loaded yet (no active cache):
  // the reader still shows the default edition.
  mockTrack.mockReset();
  qfTranslationAction('translation_downloaded', 'en.pickthall');
  qfTranslationAction('translation_selected', '20');
  qfTranslationAction('translation_deleted', 'custom.en');
  expect(mockTrack.mock.calls).toEqual([
    [
      'translation_downloaded',
      {bayaan_translation_id: 'en.pickthall', translations: [19]},
    ],
    ['translation_selected', {bayaan_translation_id: '20', translations: [20]}],
    ['translation_deleted', {bayaan_translation_id: 'custom.en'}],
  ]);
});
// @ai-end
