jest.mock('@/services/sync/qfActivityDayTracker', () => ({
  qfActivityDayTracker: {
    setReaderFocused: jest.fn(),
    showPages: jest.fn(),
    stop: jest.fn(),
  },
}));
jest.mock('@/services/analytics/qf', () => ({
  qfAnalytics: {
    get reading() {
      return {};
    },
  },
}));

import {qfAnalytics} from '@/services/analytics/qf';
import {qfActivityDayTracker} from '@/services/sync/qfActivityDayTracker';
import {readerPresence} from '../readerPresence';

const reading = {
  setReaderFocused: jest.fn(),
  showPages: jest.fn(),
  stop: jest.fn(),
  setAppActive: jest.fn(),
  flush: jest.fn(),
  reset: jest.fn(),
};

beforeEach(() => {
  jest.clearAllMocks();
  jest.spyOn(qfAnalytics, 'reading', 'get').mockReturnValue(reading);
});

it('isolates each reader subscriber when a tracker throws', () => {
  jest.mocked(qfActivityDayTracker.showPages).mockImplementationOnce(() => {
    throw new Error('activity failed');
  });
  reading.showPages.mockImplementationOnce(() => {
    throw new Error('analytics failed');
  });
  expect(() => readerPresence.showPages([7])).not.toThrow();
  expect(reading.showPages).toHaveBeenCalledWith([7]);
});

it('forwards focus, visible pages and unmount once to both trackers', () => {
  readerPresence.setReaderFocused(true);
  readerPresence.showPages([1]);
  readerPresence.showPages([2, 3]);
  readerPresence.setReaderFocused(false);
  readerPresence.stop();

  for (const tracker of [qfActivityDayTracker, reading]) {
    expect(jest.mocked(tracker.setReaderFocused).mock.calls).toEqual([
      [true],
      [false],
    ]);
    expect(jest.mocked(tracker.showPages).mock.calls).toEqual([
      [[1]],
      [[2, 3]],
    ]);
    expect(tracker.stop).toHaveBeenCalledTimes(1);
  }
});
