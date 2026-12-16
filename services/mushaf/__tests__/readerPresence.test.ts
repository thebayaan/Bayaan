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

it('forwards focus, visible pages and unmount once to both trackers', () => {
  const reading = {
    setReaderFocused: jest.fn(),
    showPages: jest.fn(),
    stop: jest.fn(),
    setAppActive: jest.fn(),
    flush: jest.fn(),
    reset: jest.fn(),
  };
  jest.spyOn(qfAnalytics, 'reading', 'get').mockReturnValue(reading);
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
