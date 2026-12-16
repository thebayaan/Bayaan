import {qfAnalytics} from '@/services/analytics/qf';
import {qfActivityDayTracker} from '@/services/sync/qfActivityDayTracker';

interface ReaderPresence {
  setReaderFocused(focused: boolean): void;
  showPages(pages: readonly number[]): void;
  stop(): void;
}

// The facade replaces its inactive timer at startup.
function notify(send: (observer: ReaderPresence) => void): void {
  for (const observer of [qfActivityDayTracker, qfAnalytics.reading]) {
    try {
      send(observer);
    } catch (error) {
      if (__DEV__) console.warn('[ReaderPresence] Tracker failed', error);
    }
  }
}

export const readerPresence: ReaderPresence = {
  setReaderFocused: focused =>
    notify(observer => observer.setReaderFocused(focused)),
  showPages: pages => notify(observer => observer.showPages(pages)),
  stop: () => notify(observer => observer.stop()),
};
