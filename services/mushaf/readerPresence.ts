import {qfAnalytics} from '@/services/analytics/qf';
import {qfActivityDayTracker} from '@/services/sync/qfActivityDayTracker';

interface ReaderPresence {
  setReaderFocused(focused: boolean): void;
  showPages(pages: readonly number[]): void;
  stop(): void;
}

// The facade replaces its inactive timer at startup.
function observers(): readonly ReaderPresence[] {
  return [qfActivityDayTracker, qfAnalytics.reading];
}

export const readerPresence: ReaderPresence = {
  setReaderFocused: focused =>
    observers().forEach(observer => observer.setReaderFocused(focused)),
  showPages: pages =>
    observers().forEach(observer => observer.showPages(pages)),
  stop: () => observers().forEach(observer => observer.stop()),
};
