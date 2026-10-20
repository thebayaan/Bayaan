// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): "continue listening" follows each play
// start; the switches and the app state sync the scheduled types.
import {DEFAULT_NOTIFICATION_TYPE_PREFS} from '../prefsStore';
import type {NotificationPrefsState} from '../prefsStore';
import {
  CONTINUE_RESCHEDULE_MIN_MS,
  FOREGROUND_SYNC_MIN_MS,
  __resetNotificationSchedulingForTests,
  playedTrackOf,
  scheduleContinueListening,
  setNotificationSchedulingReady,
  startNotificationScheduling,
  type ContinueScheduleDeps,
  type PlayedTrack,
} from '../notificationScheduling';
import {CONTINUE_LISTENING_DELAY_DAYS} from '../scheduler';
import type {
  NotificationPermissionStatus,
  NotificationPrefsSnapshot,
  Notifier,
} from '../types';

jest.mock('@sentry/react-native', () => ({
  captureMessage: jest.fn(),
  addBreadcrumb: jest.fn(),
}));
// The player store and the catalog are not needed: the tests inject the
// subscriptions and the text.
jest.mock('@/services/player/store/playerStore', () => ({
  usePlayerStore: {subscribe: jest.fn(() => () => undefined)},
}));
jest.mock('@/services/dataService', () => ({
  getReciterByIdSync: jest.fn(() => undefined),
}));

type FakeNotifier = Notifier & {
  scheduled: Map<string, {type: string; at?: number; body?: unknown}>;
  schedule: jest.Mock;
  cancelByType: jest.Mock;
  getPermission: jest.Mock;
};

function fakeNotifier(
  permission: NotificationPermissionStatus = 'granted',
): FakeNotifier {
  const scheduled = new Map<
    string,
    {type: string; at?: number; body?: unknown}
  >();
  return {
    scheduled,
    schedule: jest.fn(
      async (
        candidate: {dedupeKey: string; type: string; body?: unknown},
        trigger: {at?: number},
      ) => {
        scheduled.set(candidate.dedupeKey, {
          type: candidate.type,
          at: trigger.at,
          body: candidate.body,
        });
        return candidate.dedupeKey;
      },
    ),
    cancel: jest.fn(async () => undefined),
    cancelByType: jest.fn(async (type: string) => {
      for (const [id, entry] of scheduled) {
        if (entry.type === type) scheduled.delete(id);
      }
    }),
    getPermission: jest.fn(async () => permission),
    listScheduled: async () =>
      [...scheduled].map(([id, entry]) => ({id, type: entry.type})),
  };
}

const prefs = (
  overrides: Partial<NotificationPrefsSnapshot> = {},
): NotificationPrefsSnapshot => ({
  ...DEFAULT_NOTIFICATION_TYPE_PREFS,
  lastNotifiedDay: null,
  ...overrides,
});

const KAHF: PlayedTrack = {
  reciterId: 'r1',
  reciterName: 'Zaynab',
  surahId: 18,
  rewayatId: 'w1',
};
const YASIN: PlayedTrack = {...KAHF, surahId: 36};

function continueDeps(
  notifier: FakeNotifier,
  overrides: Partial<ContinueScheduleDeps> = {},
): ContinueScheduleDeps {
  return {
    notifier,
    isHoldout: () => false,
    readPrefs: async () => prefs(),
    textFor: track => ({
      surahName: `surah:${track.surahId}`,
      reciterName: track.reciterName,
    }),
    ...overrides,
  };
}

async function flush(): Promise<void> {
  for (let i = 0; i < 20; i++) await Promise.resolve();
}

beforeEach(() => {
  __resetNotificationSchedulingForTests();
});

describe('playedTrackOf', () => {
  it('takes a surah track; an upload or a track with no surah gives null', () => {
    expect(
      playedTrackOf({
        id: 'r1:18',
        url: 'u',
        title: 'Al-Kahf',
        artist: 'Zaynab',
        reciterId: 'r1',
        reciterName: 'Zaynab',
        surahId: '18',
        rewayatId: 'w1',
      }),
    ).toEqual(KAHF);
    expect(
      playedTrackOf({
        id: 'u',
        url: 'u',
        title: 't',
        artist: 'a',
        reciterId: 'r1',
        reciterName: 'a',
        surahId: '18',
        isUserUpload: true,
      }),
    ).toBeNull();
    expect(
      playedTrackOf({
        id: 'x',
        url: 'u',
        title: 't',
        artist: 'a',
        reciterId: 'r1',
        reciterName: 'a',
      }),
    ).toBeNull();
    expect(playedTrackOf(undefined)).toBeNull();
  });
});

describe('scheduleContinueListening', () => {
  it('schedules the notice 3 calendar days after the play, at the same time, with the track text', async () => {
    const notifier = fakeNotifier();
    const playedAt = new Date(2026, 9, 20, 21, 15);
    await expect(
      scheduleContinueListening(KAHF, playedAt, continueDeps(notifier)),
    ).resolves.toBe('scheduled');
    const entry = notifier.scheduled.get('continue_listening');
    const at = new Date(entry?.at ?? 0);
    expect([at.getDate(), at.getHours(), at.getMinutes()]).toEqual([
      20 + CONTINUE_LISTENING_DELAY_DAYS,
      21,
      15,
    ]);
    expect(entry?.body).toEqual({
      key: 'qariah:notifications.continueListening.body',
      params: {surahName: 'surah:18', reciterName: 'Zaynab'},
    });
  });

  it('a second play replaces the pending notice (one id)', async () => {
    const notifier = fakeNotifier();
    await scheduleContinueListening(
      KAHF,
      new Date(2026, 9, 20, 8),
      continueDeps(notifier),
    );
    await expect(
      scheduleContinueListening(
        YASIN,
        new Date(2026, 9, 21, 22),
        continueDeps(notifier),
      ),
    ).resolves.toBe('rescheduled');
    expect([...notifier.scheduled.keys()]).toEqual(['continue_listening']);
    expect(
      new Date(notifier.scheduled.get('continue_listening')?.at ?? 0).getDate(),
    ).toBe(24);
  });

  it.each([
    [
      'the toggle is off',
      {readPrefs: async () => prefs({continue_listening: false})},
    ],
    ['the toggles cannot be read', {readPrefs: async () => null}],
    ['the holdout', {isHoldout: () => true}],
  ])('schedules nothing when %s', async (_label, override) => {
    const notifier = fakeNotifier();
    await expect(
      scheduleContinueListening(
        KAHF,
        new Date(),
        continueDeps(notifier, override),
      ),
    ).resolves.toBe('skipped');
    expect(notifier.schedule).not.toHaveBeenCalled();
  });

  it('schedules nothing without the permission', async () => {
    const notifier = fakeNotifier('denied');
    await expect(
      scheduleContinueListening(KAHF, new Date(), continueDeps(notifier)),
    ).resolves.toBe('skipped');
  });

  it('gives failed, and does not throw, when the native call fails', async () => {
    const notifier = fakeNotifier();
    notifier.schedule.mockRejectedValue(new Error('native'));
    await expect(
      scheduleContinueListening(KAHF, new Date(), continueDeps(notifier)),
    ).resolves.toBe('failed');
  });
});

describe('startNotificationScheduling', () => {
  function harness(start = Date.UTC(2026, 9, 20, 9)) {
    let now = start;
    const play: {listener: ((track: PlayedTrack) => void) | null} = {
      listener: null,
    };
    const prefsListener: {
      listener:
        | ((
            next: NotificationPrefsState,
            previous: NotificationPrefsState,
          ) => void)
        | null;
    } = {listener: null};
    const active: {listener: (() => void) | null} = {listener: null};
    const notifier = fakeNotifier();
    const sync = jest.fn(async () => undefined);
    const onContinueScheduled = jest.fn();
    startNotificationScheduling({
      subscribePlayStarts: listener => {
        play.listener = listener;
        return () => undefined;
      },
      subscribePrefs: listener => {
        prefsListener.listener = listener;
        return () => undefined;
      },
      subscribeAppActive: listener => {
        active.listener = listener;
        return () => undefined;
      },
      notifier: () => notifier,
      isHoldout: () => false,
      readPrefs: async () => prefs(),
      textFor: track => ({
        surahName: String(track.surahId),
        reciterName: track.reciterName,
      }),
      sync,
      now: () => now,
      onContinueScheduled,
    });
    return {
      notifier,
      sync,
      onContinueScheduled,
      play: (track: PlayedTrack) => play.listener?.(track),
      changePrefs: (
        next: Partial<NotificationPrefsState>,
        previous: Partial<NotificationPrefsState>,
      ) =>
        prefsListener.listener?.(
          next as NotificationPrefsState,
          previous as NotificationPrefsState,
        ),
      active: () => active.listener?.(),
      advance: (ms: number) => {
        now += ms;
      },
    };
  }

  it('keeps a play start before the boot step, and schedules it when ready', async () => {
    const h = harness();
    h.play(KAHF);
    await flush();
    expect(h.notifier.schedule).not.toHaveBeenCalled();
    setNotificationSchedulingReady();
    await flush();
    expect(h.notifier.schedule).toHaveBeenCalledTimes(1);
    expect(h.onContinueScheduled).toHaveBeenCalledWith('scheduled');
  });

  it('each play start reschedules; the same track only after the minimum gap', async () => {
    const h = harness();
    setNotificationSchedulingReady();
    h.play(KAHF);
    await flush();
    h.play(KAHF); // buffering → playing again
    await flush();
    expect(h.notifier.schedule).toHaveBeenCalledTimes(1);
    h.play(YASIN); // another track: at once
    await flush();
    expect(h.notifier.schedule).toHaveBeenCalledTimes(2);
    h.advance(CONTINUE_RESCHEDULE_MIN_MS);
    h.play(YASIN);
    await flush();
    expect(h.notifier.schedule).toHaveBeenCalledTimes(3);
  });

  it('the Al-Kahf switch syncs; "continue listening" OFF cancels its notice', async () => {
    const h = harness();
    setNotificationSchedulingReady();
    h.play(KAHF);
    await flush();
    expect(h.notifier.scheduled.has('continue_listening')).toBe(true);

    h.changePrefs(
      {kahf_friday: false, continue_listening: true},
      {kahf_friday: true, continue_listening: true},
    );
    expect(h.sync).toHaveBeenCalledWith('toggle');

    h.changePrefs(
      {kahf_friday: false, continue_listening: false},
      {kahf_friday: false, continue_listening: true},
    );
    await flush();
    expect(h.notifier.cancelByType).toHaveBeenCalledWith('continue_listening');
    expect(h.notifier.scheduled.has('continue_listening')).toBe(false);
    // The next play of the same track schedules again (the gap starts over).
    h.play(KAHF);
    await flush();
    expect(h.notifier.schedule).toHaveBeenCalledTimes(2);
  });

  it('changes to other fields do nothing', async () => {
    const h = harness();
    setNotificationSchedulingReady();
    h.changePrefs(
      {kahf_friday: true, continue_listening: true, lastNotifiedDay: 'x'},
      {kahf_friday: true, continue_listening: true, lastNotifiedDay: null},
    );
    await flush();
    expect(h.sync).not.toHaveBeenCalled();
    expect(h.notifier.cancelByType).not.toHaveBeenCalled();
  });

  it('back in the foreground: a sync, at most once in the minimum gap', () => {
    const h = harness();
    h.active(); // before the boot step: nothing
    expect(h.sync).not.toHaveBeenCalled();
    setNotificationSchedulingReady();
    h.active(); // the boot sync just ran
    expect(h.sync).not.toHaveBeenCalled();
    h.advance(FOREGROUND_SYNC_MIN_MS);
    h.active();
    h.active();
    expect(h.sync).toHaveBeenCalledTimes(1);
    expect(h.sync).toHaveBeenCalledWith('foreground');
  });

  it('by default, a NEW notice sends notification_scheduled (a moved one does not)', async () => {
    const {__setNotificationAnalyticsSinkForTests} =
      require('../notificationAnalytics') as typeof import('../notificationAnalytics');
    const scheduled: unknown[] = [];
    __setNotificationAnalyticsSinkForTests({
      isReadyToCapture: () => true,
      onReadyToCapture: () => () => undefined,
      trackNotificationPermissionPrompted: jest.fn(),
      trackNotificationPermissionResult: jest.fn(),
      trackNotificationScheduled: props => scheduled.push(props),
      trackNotificationOpened: jest.fn(),
    });
    try {
      const notifier = fakeNotifier();
      let playListener: ((track: PlayedTrack) => void) | null = null;
      startNotificationScheduling({
        subscribePlayStarts: listener => {
          playListener = listener;
          return () => undefined;
        },
        subscribePrefs: () => () => undefined,
        subscribeAppActive: () => () => undefined,
        notifier: () => notifier,
        isHoldout: () => false,
        readPrefs: async () => prefs(),
        textFor: track => ({surahName: '18', reciterName: track.reciterName}),
      });
      setNotificationSchedulingReady();
      (playListener as unknown as (track: PlayedTrack) => void)(KAHF);
      await flush();
      (playListener as unknown as (track: PlayedTrack) => void)(YASIN);
      await flush();
      expect(notifier.schedule).toHaveBeenCalledTimes(2);
      expect(scheduled).toEqual([
        expect.objectContaining({
          type: 'continue_listening',
          trigger: 'date',
          source: 'play',
        }),
      ]);
    } finally {
      __setNotificationAnalyticsSinkForTests(null);
    }
  });

  it('starts once in a process', () => {
    const subscribe = jest.fn(() => () => undefined);
    const first = startNotificationScheduling({
      subscribePlayStarts: subscribe,
      subscribePrefs: subscribe,
      subscribeAppActive: subscribe,
    });
    const second = startNotificationScheduling({
      subscribePlayStarts: subscribe,
      subscribePrefs: subscribe,
      subscribeAppActive: subscribe,
    });
    expect(first).toBe(second);
    expect(subscribe).toHaveBeenCalledTimes(3);
  });
});
