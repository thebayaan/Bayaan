// @ai
// Qariah (Sprint 47, TECH_DEBT #296): `playback_completed` carries the
// recitation id (`rewayah_id`), in the same format as `playback_started` and
// `meaningful_listen`, so the dashboard can show a finish rate per riwayah.
// Since the 2026-11-16 sync upstream's ListenSession sends the event; the
// Qariah line adds the field there.
import {ListenSession, type ListenSessionEvents} from '../ListenSession';

function session(): {
  s: ListenSession;
  events: {[K in keyof ListenSessionEvents]: jest.Mock};
} {
  const events = {
    started: jest.fn(),
    paused: jest.fn(),
    resumed: jest.fn(),
    completed: jest.fn(),
    skipped: jest.fn(),
    listened: jest.fn(),
  };
  let t = 0;
  const s = new ListenSession(events, () => (t += 1000));
  return {s, events};
}

const track = (rewayahId: string) => ({
  surahId: 2,
  reciterId: 'reciter-1',
  reciterName: 'Reciter One',
  rewayahId,
});

describe('playback_completed carries rewayah_id (TECH_DEBT #296)', () => {
  it('sends the finished track rewayah id, once', () => {
    const {s, events} = session();
    s.start(track('warsh'), 0);
    s.end('completed', {durationMs: 60_000, autoplayNext: false});
    s.end('completed', {durationMs: 60_000, autoplayNext: false});

    expect(events.completed).toHaveBeenCalledTimes(1);
    expect(events.completed).toHaveBeenCalledWith(
      expect.objectContaining({
        surah_id: 2,
        reciter_id: 'reciter-1',
        reciter_name: 'Reciter One',
        rewayah_id: 'warsh',
      }),
    );
  });

  it('sends an empty string when the track has no rewayah, as playback_started does', () => {
    const {s, events} = session();
    s.start(track(''), 0);
    s.end('completed', {durationMs: 60_000, autoplayNext: false});

    expect(events.completed.mock.calls[0][0]).toHaveProperty('rewayah_id', '');
    expect(events.started.mock.calls[0][0]).toHaveProperty('rewayah_id', '');
  });
});
