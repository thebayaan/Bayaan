// @ai-generated
import {createQfListening} from '../qf/qfListening';
import {mushafRangeOf} from '../qf/mushafTimings';
import type {AyahTimestamp} from '@/types/timestamps';
import type {TimingNumbering} from '@/utils/timestampNumbering';

let mockNow = 0;
const mockSent: {name: string; props: Record<string, unknown>}[] = [];
const mockListening = createQfListening({
  track: (name, props) => mockSent.push({name, props: {...props}}),
  getPlaybackRate: () => 1,
  now: () => mockNow,
  rangeOf: track => mushafRangeOf(track),
  player: 'mushaf',
});
jest.mock('../qf', () => ({
  qfAnalytics: {
    get mushafListening() {
      return mockListening;
    },
  },
}));
jest.mock('@/utils/mushafAudioUtils', () => ({
  findReciterForRewayat: (id: string) =>
    id === 'rw1' ? {reciter: {id: 'r1', name: 'Reciter'}} : undefined,
}));

// Loaded after the mocks are set up.
const time =
  require('../mushafListening') as typeof import('../mushafListening');

const TIMINGS: AyahTimestamp[] = [
  [1, 0, 5000],
  [2, 5000, 10_000],
  [3, 10_000, 20_000],
].map(([ayahNumber, timestampFrom, timestampTo]) => ({
  surahNumber: 1,
  ayahNumber,
  timestampFrom,
  timestampTo,
  durationMs: timestampTo - timestampFrom,
}));
const NUMBERING = {
  mode: 'hafs',
  hafsKeysForEntry: (ayah: number) => [`1:${ayah}`],
} as unknown as TimingNumbering;

function play(fromMs: number, toMs: number): void {
  for (let position = fromMs; position <= toMs; position += 1000) {
    mockNow = 1_000_000 + position;
    time.mushafAudioStatus(true, position);
  }
}

beforeEach(() => {
  mockSent.length = 0;
  time.mushafAudioStopped();
  mockSent.length = 0;
});

it('sends listening time tagged with the mushaf player and the verses heard', () => {
  time.mushafAudioLoaded(1, 'rw1', TIMINGS, NUMBERING);
  play(0, 8000);
  time.mushafAudioStatus(false, 8000);
  expect(mockSent).toEqual([
    {
      name: 'audio_listening_time',
      props: expect.objectContaining({
        surah_number: 1,
        recitation_id: 'r1',
        rewayah_id: 'rw1',
        player: 'mushaf',
        range: '1:1-1:2',
        duration_seconds: 8,
        playback_speed: '1x',
      }),
    },
  ]);
});

it('ends the record when another surah loads or the bar stops', () => {
  time.mushafAudioLoaded(1, 'rw1', TIMINGS, NUMBERING);
  play(0, 3000);
  time.mushafAudioLoaded(1, 'rw1', TIMINGS, NUMBERING);
  expect(mockSent).toHaveLength(1);
  play(10_000, 12_000);
  time.mushafAudioStopped();
  expect(mockSent).toHaveLength(2);
  expect(mockSent[1].props.range).toBe('1:3-1:3');
});

it('sends nothing for a rewayah with no known reciter', () => {
  time.mushafAudioLoaded(1, 'unknown', TIMINGS, NUMBERING);
  play(0, 5000);
  time.mushafAudioStopped();
  expect(mockSent).toEqual([]);
});
