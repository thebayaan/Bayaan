// @ai-generated
import type {
  ActivityStartResult,
  RecitationActivityState,
} from 'bayaan-widgets';

const mockLog: string[] = [];
const mockStart = jest.fn<
  Promise<ActivityStartResult>,
  [RecitationActivityState, number]
>(async () => 'started');
const mockUpdate = jest.fn<Promise<boolean>, [RecitationActivityState, number]>(
  async () => true,
);
let mockSupported = true;
let mockEnabled = true;

jest.mock('bayaan-widgets', () => ({
  ...jest.requireActual('bayaan-widgets'),
  isLiveActivitySupported: () => mockSupported,
  startRecitationActivity: (s: RecitationActivityState, at: number) => {
    mockLog.push(`start:${s.surah}:${s.ayah}${s.isPaused ? ':paused' : ''}`);
    return mockStart(s, at);
  },
  updateRecitationActivity: (s: RecitationActivityState, at: number) => {
    mockLog.push(`update:${s.surah}:${s.ayah}${s.isPaused ? ':paused' : ''}`);
    return mockUpdate(s, at);
  },
  endRecitationActivities: async () => {
    mockLog.push('end');
  },
}));
jest.mock('../../enabledWidgets', () => ({
  isWidgetEnabled: () => mockEnabled,
}));
jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {tryGetVerseText: () => 'placeholder'},
}));

import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {
  ensureRecitationActivitySync,
  reconcileRecitationActivity,
  resetRecitationActivitySyncForTests,
} from '../syncRecitationActivity';

const idle = useRecitationTrackingStore.getState();

function set(patch: Partial<typeof idle>): void {
  useRecitationTrackingStore.setState(patch);
}

async function settle(): Promise<void> {
  await reconcileRecitationActivity();
  await reconcileRecitationActivity();
}

beforeEach(() => {
  resetRecitationActivitySyncForTests();
  useRecitationTrackingStore.setState(idle, true);
  mockLog.length = 0;
  mockStart.mockClear();
  mockUpdate.mockClear();
  mockSupported = true;
  mockEnabled = true;
});

describe('syncRecitationActivity', () => {
  it('follows a take ayah by ayah and ends with it', async () => {
    ensureRecitationActivitySync();
    set({status: 'loading'});
    set({status: 'listening'});
    await settle();
    set({verseKey: '18:10', wordIndex: 0});
    await settle();
    set({wordIndex: 1});
    set({wordIndex: 2});
    await settle();
    set({verseKey: '18:11', wordIndex: 0, recitedVerseKeys: ['18:10']});
    await settle();
    set({status: 'paused'});
    await settle();
    set({status: 'off', verseKey: null});
    await settle();
    expect(mockLog).toEqual([
      // Whatever a killed process left is cleared first.
      'end',
      'start:18:10',
      'update:18:11',
      'update:18:11:paused',
      'end',
    ]);
  });

  it('starts nothing where the surface is off or unsupported', async () => {
    mockSupported = false;
    ensureRecitationActivitySync();
    set({status: 'listening', verseKey: '18:10'});
    await settle();
    expect(mockLog).toEqual([]);
  });

  it('subscribes once however many takes start', async () => {
    ensureRecitationActivitySync();
    ensureRecitationActivitySync();
    set({status: 'listening', verseKey: '18:10'});
    await settle();
    expect(mockStart).toHaveBeenCalledTimes(1);
  });
});
