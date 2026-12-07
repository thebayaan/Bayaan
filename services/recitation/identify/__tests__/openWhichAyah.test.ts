// @ai-generated
import {SheetManager} from 'react-native-actions-sheet';
import {
  useAyahIdentifyStore,
  AYAH_IDENTIFY_IDLE,
} from '@/store/ayahIdentifyStore';

jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn(() => Promise.resolve())},
}));

let mockAvailable = true;
jest.mock('../../recitationAvailability', () => ({
  get RECITATION_AVAILABLE() {
    return mockAvailable;
  },
}));

import {openWhichAyah} from '../openWhichAyah';

describe('openWhichAyah', () => {
  beforeEach(() => {
    jest.clearAllMocks();
    mockAvailable = true;
    useAyahIdentifyStore.setState(AYAH_IDENTIFY_IDLE);
  });

  it('opens the sheet', () => {
    expect(openWhichAyah()).toBe(true);
    expect(SheetManager.show).toHaveBeenCalledWith('which-ayah');
  });

  it('does nothing while Which ayah? is already listening', () => {
    useAyahIdentifyStore.setState({status: 'listening'});
    expect(openWhichAyah()).toBe(false);
    expect(SheetManager.show).not.toHaveBeenCalled();
  });

  it('does nothing where recitation is not available', () => {
    mockAvailable = false;
    expect(openWhichAyah()).toBe(false);
    expect(SheetManager.show).not.toHaveBeenCalled();
  });
});
