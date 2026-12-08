// @ai-generated
import type {RecitationActivityState} from 'bayaan-widgets';
import {
  INITIAL_RECITATION_ACTIVITY_MEMORY as INITIAL,
  PREVIEW_CHARS,
  RECITATION_REFRESH_MS,
  RECITATION_STALE_MS,
  afterRecitationStart,
  afterRecitationUpdate,
  planRecitationActivity,
  previewOf,
  recitationActivityState,
  type RecitationActivitySource,
} from '../planRecitationActivity';

// Placeholder text: no Quran text typed by hand.
const source: RecitationActivitySource = {
  surahName: surah => (surah === 18 ? 'Al-Kahf' : null),
  ayahCount: surah => (surah === 18 ? 110 : 0),
  verseText: key => `text of ${key}`,
};

const NOW = 1_800_000_000_000;

function input(
  status: string,
  verseKey: string | null,
  recited: string[] = [],
) {
  return {status, verseKey, recitedVerseKeys: recited};
}

function state(
  ayah: number,
  extra: Partial<RecitationActivityState> = {},
): RecitationActivityState {
  return {
    surahName: 'Al-Kahf',
    surah: 18,
    ayah,
    ayahCount: 110,
    preview: `text of 18:${ayah}`,
    recited: 0,
    isPaused: false,
    ...extra,
  };
}

describe('recitationActivityState', () => {
  it('shows the ayah once the tracker has found the reader', () => {
    expect(
      recitationActivityState(input('listening', '18:10', ['18:9']), source),
    ).toEqual(state(10, {recited: 1}));
  });

  it('shows nothing before the first lock or after the take', () => {
    expect(recitationActivityState(input('listening', null), source)).toBe(
      null,
    );
    expect(recitationActivityState(input('loading', '18:10'), source)).toBe(
      null,
    );
    expect(recitationActivityState(input('off', '18:10'), source)).toBe(null);
  });

  it('marks a paused take', () => {
    expect(
      recitationActivityState(input('paused', '18:10'), source)?.isPaused,
    ).toBe(true);
  });

  it('falls back to the number for an unknown surah name', () => {
    expect(
      recitationActivityState(input('listening', '2:255'), source)?.surahName,
    ).toBe('2');
  });
});

describe('previewOf', () => {
  it('keeps short text and cuts long text at a word', () => {
    expect(previewOf('  a   b ')).toBe('a b');
    expect(previewOf(null)).toBe('');
    const long = 'word '.repeat(40);
    const cut = previewOf(long);
    expect(cut.endsWith('…')).toBe(true);
    expect(cut.length).toBeLessThanOrEqual(PREVIEW_CHARS + 1);
    expect(cut).not.toMatch(/wor…$/);
  });
});

describe('planRecitationActivity', () => {
  it('starts on the first ayah, with a stale date past the idle stop', () => {
    expect(planRecitationActivity(INITIAL, state(10), NOW)).toEqual({
      kind: 'start',
      state: state(10),
      staleAt: NOW + RECITATION_STALE_MS,
    });
  });

  it('updates once per ayah, not per word', () => {
    const live = afterRecitationStart(INITIAL, state(10), 'started', NOW);
    expect(planRecitationActivity(live, state(10), NOW + 1000).kind).toBe(
      'none',
    );
    expect(planRecitationActivity(live, state(11), NOW + 1000)).toMatchObject({
      kind: 'update',
      state: state(11),
    });
  });

  it('pushes the stale date during a long ayah', () => {
    const live = afterRecitationStart(INITIAL, state(10), 'started', NOW);
    expect(
      planRecitationActivity(live, state(10), NOW + RECITATION_REFRESH_MS).kind,
    ).toBe('update');
  });

  it('ends with the take, then may start again next take', () => {
    const live = afterRecitationStart(INITIAL, state(10), 'started', NOW);
    expect(planRecitationActivity(live, null, NOW)).toEqual({kind: 'end'});
    expect(planRecitationActivity(INITIAL, null, NOW)).toEqual({kind: 'none'});
  });

  it('a refused start is not retried this take', () => {
    const off = afterRecitationStart(INITIAL, state(10), 'disabled', NOW);
    expect(planRecitationActivity(off, state(11), NOW).kind).toBe('none');
    expect(planRecitationActivity(off, null, NOW)).toEqual({kind: 'reset'});
  });

  it('a deferred start is retried on the next change', () => {
    const later = afterRecitationStart(INITIAL, state(10), 'deferred', NOW);
    expect(planRecitationActivity(later, state(11), NOW).kind).toBe('start');
  });

  it('an activity the reader swiped away stays away this take', () => {
    const live = afterRecitationStart(INITIAL, state(10), 'started', NOW);
    const gone = afterRecitationUpdate(live, state(11), false, NOW);
    expect(planRecitationActivity(gone, state(12), NOW).kind).toBe('none');
  });
});
