// @ai-generated
import {ListenSession} from '../../ListenSession';
import {createQfListening} from '../qfListening';
import {listeningRange, listeningRangeOf} from '../listeningRange';

const surah2Timings = {
  currentTimestampKey: 'warsh-2',
  currentSurahTimestamps: [
    {ayahNumber: 1, timestampFrom: 1000, timestampTo: 6000},
    {ayahNumber: 2, timestampFrom: 6000, timestampTo: 8500},
  ],
};
let mockTimestamps: {
  currentTimestampKey: string | null;
  currentSurahTimestamps: typeof surah2Timings.currentSurahTimestamps | null;
} = surah2Timings;
jest.mock('@/store/timestampStore', () => ({
  useTimestampStore: {getState: () => mockTimestamps},
}));
jest.mock('@/utils/timestampNumbering', () => ({
  getRegisteredTimingNumbering: () => ({
    mode: 'riwayah',
    hafsKeysForEntry: (n: number) => (n === 1 ? ['2:1', '2:2'] : ['2:3']),
  }),
}));
const track = {
  reciterId: 'r',
  reciterName: 'name',
  rewayahId: 'warsh',
  surahId: 2,
};
function setup() {
  // Only the native clock advances. No JavaScript timer gets to run.
  let now = 1000;
  let rate = 1;
  const flush = jest.fn();
  const send = jest.fn();
  const listener = createQfListening({
    now: () => now,
    getPlaybackRate: () => rate,
    rangeOf: listeningRangeOf,
    track: send,
    flush,
  });
  const session = new ListenSession(
    {
      ...listener,
      listeningChanged: change =>
        change.playing
          ? listener.segmentOpened(change.track)
          : listener.segmentClosed(),
    },
    () => now,
  );
  return {
    session,
    listener,
    flush,
    send,
    setRate(value: number) {
      rate = value;
    },
    /** The native clock now. */
    clock: () => now,
    /** The listening records sent, as [start, end, duration] seconds. */
    records: () =>
      send.mock.calls
        .filter(([name]) => name === 'audio_listening_time')
        .map(([, p]) => [p.start_seconds, p.end_seconds, p.duration_seconds]),
    tick(ms: number, positionMs: number, playing = true) {
      now += ms;
      session.playingChanged(playing, {positionMs, durationMs: 40_000_000});
    },
  };
}
beforeEach(() => {
  jest.useFakeTimers();
  mockTimestamps = surah2Timings;
});
afterEach(() => jest.useRealTimers());

it('checks in every minute for eight hours with suspended timers and excludes a call', () => {
  const {session, flush, tick, send} = setup();
  session.start(track, 0);
  for (let m = 0; m < 480; m++) {
    tick(59_999, m * 60000 + 59_999);
    expect(flush).toHaveBeenCalledTimes(m);
    tick(1, (m + 1) * 60000);
    if (m === 30) {
      tick(0, 1860000, false);
      tick(90000, 1860000);
    }
  }
  expect(flush).toHaveBeenCalledTimes(480);
  expect(
    send.mock.calls.filter(
      ([name, p]) =>
        name === 'audio_listening_time' && p.duration_seconds === 60,
    ),
  ).toHaveLength(480);
  session.end('replaced');
});
it('splits a seek, using half-open file intervals and all Hafs keys', () => {
  const {session, tick, send} = setup();
  session.start(track, 1000);
  tick(5000, 6000);
  session.seeked(6000, 7000);
  tick(1000, 8000, false);
  expect(send).toHaveBeenCalledWith(
    'audio_listening_time',
    expect.objectContaining({
      range: '2:1-2:2',
      start_seconds: 1,
      end_seconds: 6,
      duration_seconds: 5,
    }),
  );
  expect(send).toHaveBeenCalledWith(
    'audio_listening_time',
    expect.objectContaining({
      range: '2:3-2:3',
      start_seconds: 7,
      end_seconds: 8,
      duration_seconds: 1,
    }),
  );
  expect(listeningRange(track, 0, 1000)).toBeUndefined();
  expect(
    listeningRange({...track, rewayahId: 'other'}, 1000, 6000),
  ).toBeUndefined();
});
it.each([0, 2])('sends time only for uploads (label %i)', surahId => {
  const {session, tick, send} = setup();
  session.start(
    {...track, ownUpload: true, surahId, reciterName: 'private.mp3'},
    0,
  );
  tick(5000, 5000, false);
  session.end('replaced');
  expect(send.mock.calls).toEqual([
    [
      'audio_listening_time',
      {
        own_upload: true,
        ...(surahId ? {surah_number: surahId} : {}),
        duration_seconds: 5,
        start_seconds: 0,
        end_seconds: 5,
        playback_speed: '1x',
      },
    ],
  ]);
});

describe('seeks outside the app (lock screen, headphones, car)', () => {
  it('a jump forward closes the record where it was last heard', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    // The lock screen's +15 s, between two reports half a second apart.
    tick(500, 25_500);
    tick(4_500, 30_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 10, 11],
      [26, 30, 5],
    ]);
  });

  it('a jump back closes the record as well', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(30_000, 30_000);
    tick(500, 15_500);
    tick(4_500, 20_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 30, 31],
      [16, 20, 5],
    ]);
  });

  it('at 2x the position runs twice as fast without being a seek', () => {
    const {session, tick, setRate, records} = setup();
    setRate(2);
    session.start(track, 0);
    for (let s = 1; s <= 20; s++) tick(1000, s * 2000);
    session.end('replaced');
    expect(records()).toEqual([[0, 40, 20]]);
  });

  it('a speed change starts a record and predicts at the new speed', () => {
    const {session, listener, tick, setRate, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    setRate(1.5);
    listener.rateChanged(1.5);
    for (let s = 1; s <= 10; s++) tick(1000, 10_000 + s * 1500);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 10, 10],
      [10, 25, 10],
    ]);
  });

  it('a stall the player does not report is not a seek back', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    // Eight seconds without progress, then playback goes on from there.
    for (let s = 1; s <= 8; s++) tick(1000, 10_000);
    tick(5_000, 15_000);
    session.end('replaced');
    expect(records()).toEqual([[0, 15, 23]]);
  });

  it('a small step back within the threshold is not a seek', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    tick(500, 8_000);
    tick(2_000, 10_000);
    session.end('replaced');
    expect(records()).toEqual([[0, 10, 13]]);
  });
});

describe('seeks in the app', () => {
  it('one seek is one record boundary, though old reports still arrive', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    session.seeked(10_000, 60_000);
    // A report from before the seek, then the player at its target.
    tick(100, 10_100);
    tick(400, 60_400);
    tick(4_500, 65_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 10, 10],
      [60, 65, 5],
    ]);
  });

  it('a seek back the same way', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(30_000, 30_000);
    session.seeked(30_000, 5_000);
    tick(100, 30_100);
    tick(400, 5_400);
    tick(4_600, 10_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 30, 30],
      [5, 10, 5],
    ]);
  });

  it('ends the record at the latest report when the store is behind', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    tick(1_500, 11_500);
    // The store last updated at 10 s.
    session.seeked(10_000, 40_000);
    tick(500, 40_500);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 12, 12],
      [40, 41, 1],
    ]);
  });

  // The store takes a seek's target only once the seek returns: until then
  // it still holds the place the seek left.
  it('two quick taps back: the second does not end the record where the first left', () => {
    const {session, tick, clock, records} = setup();
    session.start(track, 40_000);
    tick(60_000, 100_000);
    // The store wrote 100 s, then -15 s was tapped.
    const storeAt = clock();
    session.seeked(100_000, 85_000, storeAt);
    tick(500, 85_500);
    // 0.7 s after the first tap, the second; the first seek has not returned,
    // so the store still says 100 s.
    tick(200, 85_700);
    session.seeked(100_000, 70_000, storeAt);
    tick(500, 70_500);
    tick(4_500, 75_000);
    session.end('replaced');
    expect(records()).toEqual([
      [40, 100, 60],
      [85, 86, 1],
      [70, 75, 5],
    ]);
  });

  it('the same when the second tap comes before the player reported the first', () => {
    const {session, tick, clock, records} = setup();
    session.start(track, 40_000);
    tick(60_000, 100_000);
    const storeAt = clock();
    session.seeked(100_000, 85_000, storeAt);
    // A report from before the seek, which is still pending.
    tick(700, 100_200);
    session.seeked(100_000, 70_000, storeAt);
    tick(500, 70_500);
    tick(4_500, 75_000);
    session.end('replaced');
    expect(records()).toEqual([
      [40, 100, 60],
      [85, 85, 1],
      [70, 75, 5],
    ]);
  });

  it('a seek on the lock screen, then one in the app before the store caught up', () => {
    const {session, tick, clock, records} = setup();
    session.start(track, 0);
    tick(40_000, 40_000);
    const storeAt = clock();
    // The lock screen's -15 s, seen in the next report.
    tick(500, 25_500);
    tick(500, 26_000);
    // An in-app seek within two seconds: the store still says 40 s.
    session.seeked(40_000, 50_000, storeAt);
    tick(500, 50_500);
    tick(4_500, 55_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 40, 41],
      [26, 26, 1],
      [50, 55, 5],
    ]);
  });

  it('(safety) takes the later position again once the store caught up after a seek', () => {
    const {session, tick, clock, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    session.seeked(10_000, 40_000, clock());
    tick(500, 40_500);
    tick(1_000, 41_500);
    // The store wrote 41.5 s after the seek; a report since is half a second on.
    const storeAt = clock();
    tick(500, 42_000);
    session.seeked(41_500, 60_000, storeAt);
    tick(1_000, 61_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 10, 10],
      [40, 42, 2],
      [60, 61, 1],
    ]);
  });

  it('a seek that never lands is followed by the player after a while', () => {
    const {session, tick, records} = setup();
    session.start(track, 0);
    tick(10_000, 10_000);
    session.seeked(10_000, 60_000);
    tick(1_000, 11_000);
    tick(1_000, 12_000);
    tick(1_000, 13_000);
    tick(1_000, 14_000);
    session.end('replaced');
    expect(records()).toEqual([
      [0, 10, 10],
      [60, 60, 3],
      [13, 14, 1],
    ]);
  });
});

describe('verse range', () => {
  const noTimings = {currentTimestampKey: null, currentSurahTimestamps: null};

  it('keeps the range of the last record after the queue moved on', () => {
    const {session, tick, send} = setup();
    session.start(track, 1000);
    tick(5000, 6000);
    // The next track was picked: the store already holds its timings.
    mockTimestamps = {...surah2Timings, currentTimestampKey: 'warsh-3'};
    session.end('replaced');
    expect(send).toHaveBeenCalledWith(
      'audio_listening_time',
      expect.objectContaining({range: '2:1-2:2', end_seconds: 6}),
    );
  });

  it('uses timings that load after the track started', () => {
    const {session, tick, send} = setup();
    mockTimestamps = noTimings;
    session.start(track, 1000);
    tick(1000, 2000);
    mockTimestamps = surah2Timings;
    tick(1000, 3000);
    mockTimestamps = noTimings;
    tick(4000, 7000, false);
    expect(send).toHaveBeenCalledWith(
      'audio_listening_time',
      expect.objectContaining({range: '2:1-2:3', end_seconds: 7}),
    );
  });

  it('does not carry the timings of one track over to another', () => {
    const {session, tick, send} = setup();
    session.start(track, 1000);
    tick(5000, 6000);
    mockTimestamps = noTimings;
    session.start({...track, surahId: 3}, 1000);
    tick(5000, 6000, false);
    const ranges = send.mock.calls
      .filter(([name]) => name === 'audio_listening_time')
      .map(([, p]) => p.range);
    expect(ranges).toEqual(['2:1-2:2', undefined]);
  });
});
