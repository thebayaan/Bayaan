// @ai-generated
import {SheetManager} from 'react-native-actions-sheet';
import {router} from 'expo-router';
import {
  AYAH_IDENTIFY_IDLE,
  useAyahIdentifyStore,
} from '@/store/ayahIdentifyStore';
import {useQuickIdentifyStore} from '@/store/quickIdentifyStore';

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn(() => Promise.resolve())},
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

import {
  FOUND_HOLD_MS,
  FOUND_LINGER_MS,
  cancelQuickIdentify,
  cardFor,
  resetQuickIdentifyForTests,
  startQuickIdentify,
} from '../quickIdentify';

describe('quick Which ayah?', () => {
  beforeEach(() => {
    jest.useFakeTimers();
    jest.clearAllMocks();
    mockAvailable = true;
    mockNeedsDownload = false;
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
    expect(SheetManager.show).toHaveBeenCalledWith('which-ayah');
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
