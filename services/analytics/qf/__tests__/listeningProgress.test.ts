// @ai-generated
import {ListenSession} from '../../ListenSession';
import {createQfListening} from '../qfListening';
import {listeningRange} from '../listeningRange';

jest.mock('@/store/timestampStore', () => ({
  useTimestampStore: {
    getState: () => ({
      currentTimestampKey: 'warsh-2',
      currentSurahTimestamps: [
        {ayahNumber: 1, timestampFrom: 1000, timestampTo: 6000},
        {ayahNumber: 2, timestampFrom: 6000, timestampTo: 8500},
      ],
    }),
  },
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
  const flush = jest.fn();
  const send = jest.fn();
  const listener = createQfListening({
    now: () => now,
    getPlaybackRate: () => 1,
    getRange: listeningRange,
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
    flush,
    send,
    tick(ms: number, positionMs: number, playing = true) {
      now += ms;
      session.playingChanged(playing, {positionMs, durationMs: 40_000_000});
    },
  };
}
beforeEach(() => jest.useFakeTimers());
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
