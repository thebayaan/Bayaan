// @ai-generated
import {AppState} from 'react-native';
import {showSheet} from '@/components/sheets/sheetControl';
import {router} from 'expo-router';
import {
  AYAH_IDENTIFY_IDLE,
  useAyahIdentifyStore,
} from '@/store/ayahIdentifyStore';
import {useQuickIdentifyStore} from '@/store/quickIdentifyStore';

jest.mock('@/components/sheets/sheetControl', () => ({
  showSheet: jest.fn(() => Promise.resolve()),
}));
jest.mock('expo-router', () => ({router: {push: jest.fn()}}));

const mockStart = jest.fn(() => Promise.resolve());
const mockStop = jest.fn(() => Promise.resolve());
jest.mock('../AyahIdentifyService', () => ({
  startAyahIdentify: () => mockStart(),
  stopAyahIdentify: () => mockStop(),
}));

let mockNeedsDownload = false;
jest.mock('../../engineHost', () => ({
  recitationModelNeedsDownload: async () => mockNeedsDownload,
}));

let mockAvailable = true;
jest.mock('../../recitationAvailability', () => ({
  get RECITATION_AVAILABLE() {
    return mockAvailable;
  },
}));

jest.mock('@/services/hifz/quranIndex', () => ({
  quranIndex: () => ({pageOf: () => 562}),
}));

const mockEndActivities = jest.fn((..._args: unknown[]) => Promise.resolve());
jest.mock('bayaan-widgets', () => ({
  endWhichAyahActivities: (...args: unknown[]) => mockEndActivities(...args),
}));

let mockMicAllowed = true;
jest.mock('../../micStream', () => ({
  micPermissionGranted: async () => mockMicAllowed,
}));

jest.mock('@/services/mushaf/DigitalKhattDataService', () => ({
  digitalKhattDataService: {tryGetVerseText: () => 'placeholder words'},
}));

let mockAppState = 'active';
Object.defineProperty(AppState, 'currentState', {
  get: () => mockAppState,
  configurable: true,
});

import {
  FOUND_HOLD_MS,
  FOUND_LINGER_MS,
  cancelQuickIdentify,
  cardFor,
  resetQuickIdentifyForTests,
  startQuickIdentify,
} from '../quickIdentify';

/** Lets the start's awaits run, so it is following the identify store. */
async function flush(): Promise<void> {
  for (let i = 0; i < 10; i++) await Promise.resolve();
}

describe('quick Which ayah?', () => {
  beforeEach(() => {
    jest.useFakeTimers();
    jest.clearAllMocks();
    mockAvailable = true;
    mockNeedsDownload = false;
    mockMicAllowed = true;
    mockAppState = 'active';
    resetQuickIdentifyForTests();
    useAyahIdentifyStore.setState(AYAH_IDENTIFY_IDLE);
  });
  afterEach(() => jest.useRealTimers());

  it('shows the listening card and starts listening', async () => {
    expect(await startQuickIdentify()).toBe(true);
    expect(mockStart).toHaveBeenCalled();
    expect(useQuickIdentifyStore.getState()).toEqual({
      phase: 'listening',
      downloading: null,
    });
  });

  it('shows the ayah, then opens it in the Mushaf', async () => {
    await startQuickIdentify();
    useAyahIdentifyStore.setState({
      status: 'found',
      match: {surah: 67, ayah: 1},
      twins: [],
    });
    expect(useQuickIdentifyStore.getState()).toEqual({
      phase: 'found',
      ayah: {surah: 67, ayah: 1},
      twins: 0,
    });
    expect(router.push).not.toHaveBeenCalled();
    jest.advanceTimersByTime(FOUND_HOLD_MS);
    expect(mockStop).toHaveBeenCalled();
    expect(router.push).toHaveBeenCalledWith({
      pathname: '/mushaf',
      params: {surah: '67', ayah: '1', page: '562'},
    });
    jest.advanceTimersByTime(FOUND_LINGER_MS);
    expect(useQuickIdentifyStore.getState().phase).toBe('off');
  });

  it('opens only once while the recitation goes on', async () => {
    await startQuickIdentify();
    useAyahIdentifyStore.setState({
      status: 'found',
      match: {surah: 67, ayah: 1},
    });
    useAyahIdentifyStore.setState({current: {surah: 67, ayah: 2}});
    jest.advanceTimersByTime(FOUND_HOLD_MS);
    expect(router.push).toHaveBeenCalledTimes(1);
  });

  it('keeps a failed card until closed', async () => {
    await startQuickIdentify();
    useAyahIdentifyStore.setState({status: 'notFound'});
    expect(useQuickIdentifyStore.getState()).toEqual({
      phase: 'failed',
      reason: 'notFound',
    });
    cancelQuickIdentify();
    expect(useQuickIdentifyStore.getState().phase).toBe('off');
  });

  it('asks first, in the sheet, before the model is downloaded', async () => {
    mockNeedsDownload = true;
    expect(await startQuickIdentify()).toBe(true);
    expect(showSheet).toHaveBeenCalledWith('which-ayah');
    expect(mockStart).not.toHaveBeenCalled();
  });

  it('does nothing while Which ayah? is already listening', async () => {
    useAyahIdentifyStore.setState({status: 'listening'});
    expect(await startQuickIdentify()).toBe(false);
    expect(mockStart).not.toHaveBeenCalled();
  });

  it('does nothing where recitation is not available', async () => {
    mockAvailable = false;
    expect(await startQuickIdentify()).toBe(false);
  });

  describe('from the control, without opening the app', () => {
    beforeEach(() => {
      mockAppState = 'background';
    });

    it('listens in the background, then names the ayah in the Live Activity', async () => {
      const started = startQuickIdentify({background: true});
      await flush();
      useAyahIdentifyStore.setState({status: 'listening'});
      expect(await started).toBe(true);
      expect(mockStart).toHaveBeenCalled();
      useAyahIdentifyStore.setState({
        status: 'found',
        match: {surah: 67, ayah: 1},
        twins: ['x:1'],
      });
      expect(mockEndActivities).toHaveBeenCalledWith(
        expect.objectContaining({
          phase: 'found',
          surah: 67,
          ayah: 1,
          twins: 1,
          preview: 'placeholder words',
        }),
        expect.any(Number),
      );
      expect(mockStop).toHaveBeenCalled();
      jest.advanceTimersByTime(FOUND_HOLD_MS + FOUND_LINGER_MS);
      expect(router.push).not.toHaveBeenCalled();
      expect(useQuickIdentifyStore.getState().phase).toBe('off');
    });

    it('opens the Mushaf when the reader came into the app meanwhile', async () => {
      const started = startQuickIdentify({background: true});
      await flush();
      useAyahIdentifyStore.setState({status: 'listening'});
      await started;
      mockAppState = 'active';
      useAyahIdentifyStore.setState({
        status: 'found',
        match: {surah: 67, ayah: 1},
      });
      expect(mockEndActivities).toHaveBeenCalledWith(undefined, undefined);
      jest.advanceTimersByTime(FOUND_HOLD_MS);
      expect(router.push).toHaveBeenCalled();
    });

    it('says so in the Live Activity when nothing was placed', async () => {
      const started = startQuickIdentify({background: true});
      await flush();
      useAyahIdentifyStore.setState({status: 'notFound'});
      await started;
      expect(mockEndActivities).toHaveBeenCalledWith(
        expect.objectContaining({phase: 'notFound'}),
        expect.any(Number),
      );
      expect(useQuickIdentifyStore.getState().phase).toBe('off');
      // The failed state is cleared, so the next press listens again.
      expect(mockStop).toHaveBeenCalled();
    });

    it('asks to open Bayaan when the model or the mic permission is missing', async () => {
      mockNeedsDownload = true;
      expect(await startQuickIdentify({background: true})).toBe(false);
      mockNeedsDownload = false;
      mockMicAllowed = false;
      expect(await startQuickIdentify({background: true})).toBe(false);
      expect(mockStart).not.toHaveBeenCalled();
      expect(showSheet).not.toHaveBeenCalled();
      expect(mockEndActivities).toHaveBeenCalledTimes(2);
      expect(mockEndActivities).toHaveBeenLastCalledWith(
        expect.objectContaining({phase: 'openApp'}),
        expect.any(Number),
      );
    });
  });

  it('maps an error to its reason', () => {
    expect(
      cardFor({
        ...AYAH_IDENTIFY_IDLE,
        status: 'error',
        error: {code: 'permission', detail: ''},
      }),
    ).toEqual({phase: 'failed', reason: 'permission'});
  });
});
