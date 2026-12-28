// Follow-along with Tilawa v5 (`v1`): confirmed memorization, Tashkeel (Beta),
// and Tajweed (Alpha) marks reach the page directly (matching tilawa.dev), and
// a stop lets Tilawa settle open decisions first.

import {AppState} from 'react-native'; // @ai
import * as mockRecitation from '@/test-utils/recitationMocks';
import {
  captureAppStateChange,
  digitalKhattModule,
  flush, // @ai
  micControl,
  resetRecitationControls,
  wordProgress,
} from '@/test-utils/recitationMocks';
import type {EngineMessage} from '../recitationEngine';
import {BACKGROUND_IDLE_MS} from '../sessionRunner'; // @ai
import {TAJWEED_CLASSES, TASHKEEL_CLASSES} from '../v1/pronunciation';
import type {V1MarkMessage} from '../v1/types';

jest.mock(
  '@/services/recitation/recitationEngine',
  () => mockRecitation.recitationEngineModule,
);
jest.mock(
  '@/services/recitation/micStream',
  () => mockRecitation.micStreamModule,
);
jest.mock(
  '@/services/recitation/recitationAssets',
  () => mockRecitation.recitationAssetsModule,
);
jest.mock(
  '@/services/analytics/AnalyticsService',
  () => mockRecitation.analyticsModule,
);
jest.mock(
  '@/services/player/store/playerStore',
  () => mockRecitation.playerStoreModule,
);
jest.mock(
  '@/store/mushafPlayerStore',
  () => mockRecitation.mushafPlayerStoreModule,
);
jest.mock(
  '@/services/mushaf/DigitalKhattDataService',
  () => mockRecitation.digitalKhattModule,
);
const mockLog = {
  recordTake: jest.fn(async (_take: unknown) => undefined),
  dismissedKeys: jest.fn(async () => new Set<string>()),
  dismissWord: jest.fn(async () => undefined),
};
jest.mock('@/services/recitation/RecitationLogDatabase', () => ({
  recitationLogDatabase: mockLog,
}));
const mockSettings = {
  recitationHideText: false,
  recitationMistakeHaptics: true,
  recitationCheckMistakes: true,
  recitationCheckTashkeel: false,
  recitationCheckTajweed: false,
  recitationCancelMayCancel: null,
  recitationEngine: 'v1',
  viewMode: 'mushaf', // @ai
};
jest.mock('@/store/mushafSettingsStore', () => ({
  useMushafSettingsStore: {getState: () => mockSettings},
}));
const mockHaptics = {notificationAsync: jest.fn(async () => undefined)};
jest.mock('expo-haptics', () => ({
  notificationAsync: () => mockHaptics.notificationAsync(),
  NotificationFeedbackType: {Warning: 'warning'},
}));

// The 1.0 engine, stood in for: the test sends its messages.
const mockV1 = {
  send: null as ((msg: EngineMessage) => void) | null,
  atSettle: [] as V1MarkMessage[],
  settled: 0,
};
const mockV1Engine = {
  feed: jest.fn(),
  stop: jest.fn(async () => []),
  reset: jest.fn(),
  setHint: jest.fn(),
  setMode: jest.fn(),
  setExpected: jest.fn(),
  setStructural: jest.fn(),
  setPronunciation: jest.fn(),
  correct: jest.fn(async () => []),
  readMelFrames: (from: number) => ({
    first: from,
    frames: 0,
    data: new Float32Array(0),
  }),
  wordFrames: () => null,
  ayahEnteredAt: () => 0,
  wordCount: () => 4,
  getStats: () => ({
    audioSeconds: 0,
    busyMs: 0,
    ortMs: 0,
    maxFeedMs: 0,
    backlog: 0,
    loadMs: 0,
    chunks: 0,
    lastError: null,
  }),
  timeline: () => ({words: new Map(), ayahEntered: new Map(), path: []}),
  settle: jest.fn(async () => {
    mockV1.settled += 1;
    for (const msg of mockV1.atSettle) mockV1.send?.(msg);
  }),
  dispose: jest.fn(async () => undefined),
};
jest.mock('@/services/recitation/v1/assets', () => ({
  getV1Assets: async () => ({
    modelPath: 'file:///m',
    referencePath: 'file:///r',
    verifierPath: 'file:///v',
    tier: 'full',
  }),
  ensureV1Assets: jest.fn(),
  deleteV1Assets: jest.fn(async () => undefined),
  V1_DOWNLOAD_MB: 79,
  v1DownloadMb: () => 79,
}));
jest.mock('@/services/recitation/v1/engine', () => ({
  createTilawaV1Engine: async (
    _assets: unknown,
    onEvent: (msg: EngineMessage) => void,
  ) => {
    mockV1.send = onEvent;
    return mockV1Engine;
  },
}));
const mockPrepareSecondLook = jest.fn();
jest.mock('@/services/recitation/secondLook/checkWord', () => ({
  ...jest.requireActual('@/services/recitation/secondLook/checkWord'),
  prepareSecondLook: () => mockPrepareSecondLook(),
  secondLookModelNow: async () => ({run: jest.fn()}),
}));

type Service = typeof import('../RecitationTrackingService');
type Store = typeof import('@/store/recitationTrackingStore');
let service: Service;
let store: Store['useRecitationTrackingStore'];

const v1Mark = (over: Partial<V1MarkMessage>): V1MarkMessage => ({
  type: 'v1_mark',
  id: 'm1',
  state: 'confirmed',
  errorClass: 'wrong_word',
  surah: 1,
  ayah: 1,
  word: 2,
  totalWords: 4,
  audioTime: 1,
  confidence: 0.8,
  ...over,
});

const wait = (ms = 120) => new Promise(r => setTimeout(r, ms));

/** Seconds of audio from the mic, which also fills the check's ring. */
function hear(seconds: number): void {
  micControl.chunk?.(new Float32Array(Math.round(seconds * 16000)), 16000);
}

beforeEach(() => {
  jest.clearAllMocks();
  resetRecitationControls();
  mockSettings.recitationCheckMistakes = true;
  mockSettings.recitationCheckTashkeel = false;
  mockSettings.recitationCheckTajweed = false;
  // @ai-start
  mockSettings.recitationHideText = false;
  mockSettings.viewMode = 'mushaf';
  // @ai-end
  mockV1.atSettle = [];
  mockV1.settled = 0;
  digitalKhattModule.digitalKhattDataService.getPageForVerse.mockImplementation(
    (() => 1) as never,
  );
  captureAppStateChange();
  jest.isolateModules(() => {
    service = require('../RecitationTrackingService');
    store =
      require('@/store/recitationTrackingStore').useRecitationTrackingStore;
  });
});

afterEach(async () => {
  await service.stopRecitationTracking();
  await service.unloadRecitationModel();
});

describe('follow-along with Tilawa v5', () => {
  it('runs Tilawa v5 when chosen, skips secondLook, and passes pronunciation toggles', async () => {
    mockSettings.recitationCheckTashkeel = true;
    mockSettings.recitationCheckTajweed = true;
    await service.startRecitationTracking(null);
    expect(store.getState().status).toBe('listening');
    expect(mockV1.send).not.toBeNull();
    expect(mockPrepareSecondLook).not.toHaveBeenCalled();
    expect(mockV1Engine.setPronunciation).toHaveBeenCalledWith({
      classes: [...TASHKEEL_CLASSES, ...TAJWEED_CLASSES],
    });
    expect(
      mockRecitation.recitationEngineModule.createRecitationEngine,
    ).not.toHaveBeenCalled();
  });

  it('passes pronunciation: false when both Tashkeel (Beta) and Tajweed (Alpha) are off', async () => {
    await service.startRecitationTracking(null);
    expect(mockV1Engine.setPronunciation).toHaveBeenCalledWith(false);
  });

  it('shows confirmed memorization, tashkeel, and tajweed marks immediately with haptics', async () => {
    await service.startRecitationTracking(null);
    mockV1.send?.(wordProgress(1, 1, 0, 4));
    mockV1.send?.(v1Mark({id: 's1', state: 'suspected', word: 1}));
    expect(store.getState().marks).toEqual([]);

    mockV1.send?.(v1Mark({id: 'yes', word: 2}));
    mockV1.send?.(
      v1Mark({
        id: 't1',
        word: 1,
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
    );
    mockV1.send?.(
      v1Mark({
        id: 'j1',
        word: 3,
        errorClass: 'madd_natural',
        // @ai-start
        madd: {
          held: 1,
          expected: {min: 4, max: 5},
          direction: 'short',
          rule: 'muttasil',
          // @ai-end
        },
      }),
    );
    expect(store.getState().marks).toEqual([
      expect.objectContaining({
        word: 1,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
      expect.objectContaining({
        word: 2,
        kind: 'wrong',
        status: 'mistake',
      }),
      expect.objectContaining({
        word: 3,
        kind: 'tajweed',
        errorClass: 'madd_natural',
        // @ai-start
        madd: {
          held: 1,
          expected: {min: 4, max: 5},
          direction: 'short',
          rule: 'muttasil',
          // @ai-end
        },
      }),
    ]);
    expect(mockHaptics.notificationAsync).toHaveBeenCalledTimes(3);
  });

  it('a stop first lets the engine settle and keeps metadata on summary marks', async () => {
    await service.startRecitationTracking(null);
    mockV1.send?.(wordProgress(1, 1, 0, 4));
    hear(3);
    mockV1.atSettle = [
      v1Mark({id: 'end', word: 3, errorClass: 'omitted_word', audioTime: 2}),
      v1Mark({
        id: 'end-t',
        word: 1,
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
        audioTime: 1.5,
      }),
    ];
    await service.stopRecitationTracking('user');
    expect(mockV1.settled).toBe(1);
    const {summary, marks} = store.getState();
    expect(marks).toEqual([
      expect.objectContaining({word: 1, kind: 'tashkeel'}),
      expect.objectContaining({word: 3, kind: 'missed'}),
    ]);
    expect(summary?.marks).toEqual([
      expect.objectContaining({
        surah: 1,
        ayah: 1,
        word: 2,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
      expect.objectContaining({
        surah: 1,
        ayah: 1,
        word: 4,
        kind: 'missed',
        status: 'mistake',
      }),
    ]);
    const take = mockLog.recordTake.mock.calls[0][0] as {
      words: {result: string}[];
    };
    expect(take.words.map(w => w.result)).toEqual([
      'correct',
      'mistake',
      'mistake',
    ]);
  });

  // @ai-start
  it('flags a skipped ayah, and saves it with the take', async () => {
    await service.startRecitationTracking(null);
    mockV1.send?.(wordProgress(2, 1, 0, 4));
    mockV1.send?.(
      v1Mark({
        errorClass: 'skipped_passage',
        surah: 2,
        ayah: 2,
        word: 0,
        resumedAt: {surah: 2, ayah: 3, word: 0},
      }),
    );
    const flag = expect.objectContaining({
      kind: 'skippedAyah',
      surah: 2,
      ayah: 2,
    });
    expect(store.getState().flags).toEqual([flag]);
    await service.stopRecitationTracking('user');
    const take = mockLog.recordTake.mock.calls[0][0] as {flags: unknown[]};
    expect(take.flags).toEqual([
      {
        kind: 'possible_skipped_ayah',
        surah: 2,
        ayah: 2,
        word: 0,
        source: 'ayah_order',
      },
    ]);
    expect(store.getState().summary?.flags).toEqual([flag]);
  });

  it('records a take as hidden only where the page view hides it', async () => {
    mockSettings.recitationHideText = true;
    mockSettings.viewMode = 'list';
    await service.startRecitationTracking(null);
    await service.stopRecitationTracking('user');
    mockSettings.viewMode = 'mushaf';
    await service.startRecitationTracking(null);
    await service.stopRecitationTracking('user');
    expect(
      mockLog.recordTake.mock.calls.map(
        call => (call[0] as {hidden: boolean}).hidden,
      ),
    ).toEqual([false, true]);
  });

  it('a locked take that idles out settles, and shows its summary on return', async () => {
    const appState = captureAppStateChange();
    const app = AppState as {currentState: string};
    const before = app.currentState;
    jest.useFakeTimers();
    try {
      await service.startRecitationTracking(null);
      mockV1.send?.(wordProgress(1, 1, 0, 4));
      mockV1.atSettle = [v1Mark({id: 'end', errorClass: 'omitted_word'})];
      app.currentState = 'background';
      appState.fire('background');
      for (let ms = 0; ms <= BACKGROUND_IDLE_MS; ms += 500) {
        hear(0.5);
        await jest.advanceTimersByTimeAsync(500);
      }
      await flush();
      expect(mockV1.settled).toBe(1);
      expect(mockLog.recordTake).toHaveBeenCalledWith(
        expect.objectContaining({stopReason: 'idle'}),
      );
      expect(store.getState().summary).toBeNull();
      app.currentState = 'active';
      appState.fire('active');
      expect(store.getState().summary?.marks).toEqual([
        expect.objectContaining({kind: 'missed'}),
      ]);
    } finally {
      app.currentState = before;
      jest.useRealTimers();
      // @ai-end
    }
  });

  it('the take does not settle the engine when the reader left the mushaf', async () => {
    await service.startRecitationTracking(null);
    await service.stopRecitationTracking('mushaf_closed');
    expect(mockV1.settled).toBe(0);
  });

  it('with checking off, its marks go nowhere', async () => {
    mockSettings.recitationCheckMistakes = false;
    try {
      await service.startRecitationTracking(null);
      hear(3);
      mockV1.send?.(v1Mark({}));
      await wait();
      expect(store.getState().marks).toEqual([]);
    } finally {
      mockSettings.recitationCheckMistakes = true;
    }
  });
});
