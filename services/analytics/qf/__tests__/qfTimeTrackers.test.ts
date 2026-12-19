// @ai-generated
import {
  createQfReadingTimer,
  READING_FLUSH_MS,
  verseKeysToRanges,
} from '../qfReadingTimer';
import {
  createQfListening,
  formatPlaybackSpeed,
  LISTENING_FLUSH_MS,
} from '../qfListening';
import type {QfEventProps} from '../qfEventCatalog';

beforeEach(() => jest.useFakeTimers());
afterEach(() => jest.useRealTimers());

const PAGES: Record<number, string[]> = {
  1: ['1:1', '1:2', '1:3', '1:4', '1:5', '1:6', '1:7'],
  2: ['2:1', '2:2', '2:3', '2:4', '2:5'],
  604: ['112:1', '112:2', '112:3', '112:4', '113:1', '113:2'],
};

function reader(options: {loaded?: () => boolean} = {}) {
  const sent: QfEventProps['quran_reading_time'][] = [];
  const timer = createQfReadingTimer({
    track: props => sent.push(props),
    getVerseKeysForPage: page =>
      options.loaded && !options.loaded() ? [] : (PAGES[page] ?? []),
    isCovered: () => false,
    getSettings: () => ({
      reading_mode: 'arabic',
      rewayah_id: 'hafs',
      mushaf_renderer: 'dk_v1',
    }),
  });
  const total = () => sent.reduce((sum, e) => sum + e.duration_seconds, 0);
  return {timer, sent, total};
}

describe('quran_reading_time', () => {
  it('credits 20 seconds of reading in 5-second flushes', () => {
    const {timer, sent, total} = reader();
    timer.showPages([1]);
    jest.advanceTimersByTime(20_000);
    expect(total()).toBe(20);
    expect(sent.length).toBe(20_000 / READING_FLUSH_MS);
    expect(sent[0]).toEqual({
      duration_seconds: 5,
      page_number: 1,
      surah_number: 1,
      ranges: '1:1-1:7',
      reading_mode: 'arabic',
      rewayah_id: 'hafs',
      mushaf_renderer: 'dk_v1',
    });
  });

  it('counts nothing while the app is in the background or the reader is covered', () => {
    const {timer, total} = reader();
    timer.showPages([1]);
    jest.advanceTimersByTime(3_000);
    timer.setAppActive(false);
    expect(total()).toBe(3); // flushed when counting stopped
    jest.advanceTimersByTime(60_000);
    timer.setAppActive(true);
    timer.setReaderFocused(false);
    jest.advanceTimersByTime(60_000);
    expect(total()).toBe(3);
  });

  it('counts nothing while the page text is loading', () => {
    let loaded = false;
    const {timer, total} = reader({loaded: () => loaded});
    timer.showPages([2]);
    jest.advanceTimersByTime(5_000);
    expect(total()).toBe(0);
    loaded = true;
    jest.advanceTimersByTime(5_000);
    expect(total()).toBe(5);
  });

  it('keeps pages in separate buckets and sends each once', () => {
    const {timer, sent} = reader();
    timer.showPages([1]);
    jest.advanceTimersByTime(2_000);
    timer.showPages([2]);
    jest.advanceTimersByTime(2_000);
    timer.stop();
    expect(sent.map(e => [e.page_number, e.duration_seconds])).toEqual([
      [1, 2],
      [2, 2],
    ]);
    jest.advanceTimersByTime(20_000);
    expect(sent).toHaveLength(2);
  });

  it('credits a facing-pages spread as one bucket', () => {
    const {timer, sent} = reader();
    timer.showPages([2, 1]);
    jest.advanceTimersByTime(5_000);
    expect(sent[0]).toMatchObject({
      page_number: 1,
      surah_number: 1,
      ranges: '1:1-1:7,2:1-2:5',
    });
  });

  it('does not borrow the upper page’s surah while the lower page loads', () => {
    const {timer, sent} = reader();
    timer.showPages([604, 603]);
    jest.advanceTimersByTime(5_000);
    expect(sent).toEqual([]);
  });

  it('uses the first verse on a page spanning multiple surahs', () => {
    const {timer, sent} = reader();
    timer.showPages([604]);
    jest.advanceTimersByTime(5_000);
    expect(sent[0]).toMatchObject({page_number: 604, surah_number: 112});
  });

  it('forgets pending seconds on reset', () => {
    const {timer, sent} = reader();
    timer.showPages([1]);
    jest.advanceTimersByTime(3_000);
    timer.reset();
    timer.stop();
    expect(sent).toEqual([]);
  });

  it('adds a spread page to the ranges once its text loads', () => {
    let page3Loaded = false;
    const sent: QfEventProps['quran_reading_time'][] = [];
    const timer = createQfReadingTimer({
      track: props => sent.push(props),
      getVerseKeysForPage: page => {
        if (page === 2) return PAGES[2];
        if (!page3Loaded) throw new Error('loading');
        return ['2:6', '2:7'];
      },
      isCovered: () => false,
      getSettings: () => ({
        reading_mode: 'arabic',
        rewayah_id: 'hafs',
        mushaf_renderer: 'dk_v1',
      }),
    });
    timer.showPages([2, 3]);
    jest.advanceTimersByTime(5_000);
    page3Loaded = true;
    jest.advanceTimersByTime(5_000);
    expect(sent.map(e => e.ranges)).toEqual(['2:1-2:5', '2:1-2:7']);
  });
});

describe('verseKeysToRanges', () => {
  it('splits ranges at surah boundaries', () => {
    expect(verseKeysToRanges(PAGES[604])).toBe('112:1-112:4,113:1-113:2');
    expect(verseKeysToRanges(['2:255'])).toBe('2:255-2:255');
    expect(verseKeysToRanges([])).toBe('');
  });

  it('leaves a skipped verse out of every range', () => {
    expect(verseKeysToRanges(['2:1', '2:3'])).toBe('2:1-2:1,2:3-2:3');
    expect(verseKeysToRanges(['2:1', '2:2', '2:4', '2:5'])).toBe(
      '2:1-2:2,2:4-2:5',
    );
    expect(verseKeysToRanges(['2:15', '2:16', '2:16', '2:17'])).toBe(
      '2:15-2:17',
    );
  });
});

const TRACK = {
  surahId: 2,
  reciterId: 'r1',
  reciterName: 'R',
  rewayahId: 'hafs',
};

function listener(rate = 1) {
  const sent: {name: string; props: Record<string, unknown>}[] = [];
  // Modern fake timers move Date.now with the timers.
  const listening = createQfListening({
    track: (name, props) => sent.push({name, props: {...props}}),
    getPlaybackRate: () => rate,
    now: () => Date.now(),
  });
  const advance = (ms: number) => jest.advanceTimersByTime(ms);
  const times = () => sent.filter(e => e.name === 'audio_listening_time');
  return {listening, sent, advance, times};
}

describe('audio_listening_time', () => {
  it('sends one ≈30 s event at a pause, and nothing while paused', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(30_400);
    listening.segmentClosed();
    advance(120_000);
    expect(times()).toEqual([
      {
        name: 'audio_listening_time',
        props: {
          surah_number: 2,
          recitation_id: 'r1',
          rewayah_id: 'hafs',
          duration_seconds: 30,
          start_seconds: 0,
          end_seconds: 0,
          playback_speed: '1x',
        },
      },
    ]);
  });

  it('flushes every 60 seconds during long playback without losing time', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(150_500);
    listening.segmentClosed();
    expect(times().map(e => e.props.duration_seconds)).toEqual([60, 60, 31]);
  });

  it('starts a new event when the speed changes', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(10_000);
    listening.rateChanged(1.25);
    advance(10_000);
    listening.segmentClosed();
    expect(
      times().map(e => [e.props.duration_seconds, e.props.playback_speed]),
    ).toEqual([
      [10, '1x'],
      [10, '1.25x'],
    ]);
  });

  it('skips zero-second slices', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(300);
    listening.segmentClosed();
    expect(times()).toEqual([]);
  });

  it('keeps counting after an opt-out, without the time before it', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(20_000);
    listening.reset();
    advance(15_200);
    listening.segmentClosed();
    expect(times().map(e => e.props.duration_seconds)).toEqual([15]);
  });

  it('sends counted time at a checkpoint and keeps counting', () => {
    const {listening, advance, times} = listener();
    listening.segmentOpened(TRACK);
    advance(12_500);
    listening.checkpoint();
    advance(7_600);
    listening.segmentClosed();
    expect(times().map(e => e.props.duration_seconds)).toEqual([12, 8]);
  });

  it('maps the playback events with the rewayah of the start', () => {
    const {listening, sent} = listener(1.5);
    listening.started({
      surah_id: 2,
      reciter_id: 'r1',
      reciter_name: 'R',
      rewayah_id: 'warsh',
      source: 'queue',
      position_ms: 4_400,
    });
    listening.paused({
      surah_id: 2,
      reciter_id: 'r1',
      reciter_name: 'R',
      position_ms: 64_600,
      listened_ms: 60_200,
    });
    expect(sent).toEqual([
      {
        name: 'audio_playback_started',
        props: {
          surah_number: 2,
          recitation_id: 'r1',
          rewayah_id: 'warsh',
          source: 'queue',
          position_seconds: 4,
          playback_speed: '1.5x',
        },
      },
      {
        name: 'audio_playback_paused',
        props: {
          surah_number: 2,
          recitation_id: 'r1',
          rewayah_id: 'warsh',
          position_seconds: 65,
          listened_seconds: 60,
        },
      },
    ]);
  });

  it('formats speeds as the standard asks', () => {
    expect(formatPlaybackSpeed(1)).toBe('1x');
    expect(formatPlaybackSpeed(1.25)).toBe('1.25x');
    expect(formatPlaybackSpeed(0.75)).toBe('0.75x');
    expect(formatPlaybackSpeed(NaN)).toBe('1x');
    expect(LISTENING_FLUSH_MS).toBe(60_000);
  });
});
