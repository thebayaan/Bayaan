// @ai-generated
/**
 * The word-by-word edition lifecycle: the reader follows the chosen meanings
 * edition (even before its database opens), "in use" is word-by-word mode
 * or use this session, and one version signal tells the views and the
 * picker when the words may have changed.
 */
const mockSetTranslationEdition = jest.fn<void, [string]>();
const mockInitialize = jest.fn(async () => undefined);
// As WBWDataService: each open, reload and edition change calls the listener.
let mockInvalidated: (() => void) | null = null;
jest.mock('../WBWDataService', () => ({
  wbwDataService: {
    setInvalidationListener: (listener: (() => void) | null) => {
      mockInvalidated = listener;
    },
    setTranslationEdition: (id: string) => {
      mockSetTranslationEdition(id);
      mockInvalidated?.();
    },
    initialize: async () => {
      await mockInitialize();
      mockInvalidated?.();
    },
    reloadSynced: async () => mockInvalidated?.(),
  },
}));

import {
  getWbwDataVersion,
  isWordByWordInUse,
  noteWordByWordUsed,
  onWordByWordInUse,
  reloadInstalledWordByWord,
  resetWbwEditionControllerForTesting,
  startWbwEditionController,
  subscribeWbwData,
  wordByWordDataChanged,
} from '../wbwEditionController';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';

beforeEach(() => {
  resetWbwEditionControllerForTesting();
  mockSetTranslationEdition.mockReset();
  mockInitialize.mockReset().mockResolvedValue(undefined);
  useMushafSettingsStore.setState({wbwTranslationId: '59', showWBW: false});
});

it('follows the selection once, even when the database fails to open', async () => {
  mockInitialize.mockRejectedValue(new Error('not opened'));
  useMushafSettingsStore.setState({wbwTranslationId: '104'});
  await expect(startWbwEditionController()).rejects.toThrow('not opened');
  await expect(startWbwEditionController()).rejects.toThrow('not opened');
  expect(mockSetTranslationEdition.mock.calls).toEqual([['104']]);

  const version = getWbwDataVersion();
  useMushafSettingsStore.getState().setWbwTranslationId('1011');
  expect(mockSetTranslationEdition).toHaveBeenLastCalledWith('1011');
  expect(mockSetTranslationEdition).toHaveBeenCalledTimes(2);
  expect(getWbwDataVersion()).toBeGreaterThan(version);
});

it('signals the views when the database opens, after an install and on a new manifest', async () => {
  const listener = jest.fn();
  subscribeWbwData(listener);
  await startWbwEditionController();
  const opened = listener.mock.calls.length;
  expect(opened).toBeGreaterThan(0);
  await reloadInstalledWordByWord();
  expect(listener).toHaveBeenCalledTimes(opened + 1);
  wordByWordDataChanged();
  expect(listener).toHaveBeenCalledTimes(opened + 2);
});

it('installs a newly chosen edition at once while word by word is in use', async () => {
  await startWbwEditionController();
  const listener = jest.fn();
  onWordByWordInUse(listener);

  useMushafSettingsStore.setState({wbwTranslationId: '131'});
  expect(listener).not.toHaveBeenCalled();

  useMushafSettingsStore.setState({showWBW: true});
  expect(listener).toHaveBeenCalledTimes(1);
  useMushafSettingsStore.setState({wbwTranslationId: '59'});
  expect(listener).toHaveBeenCalledTimes(2);
});

it('is in use with word-by-word mode on or once used this session', async () => {
  await startWbwEditionController();
  const listener = jest.fn();
  onWordByWordInUse(listener);
  expect(isWordByWordInUse()).toBe(false);

  useMushafSettingsStore.setState({showWBW: true});
  expect(isWordByWordInUse()).toBe(true);
  expect(listener).toHaveBeenCalledTimes(1);
  useMushafSettingsStore.setState({showWBW: false});
  expect(isWordByWordInUse()).toBe(false);

  noteWordByWordUsed();
  expect(isWordByWordInUse()).toBe(true);
  expect(listener).toHaveBeenCalledTimes(2);
});
