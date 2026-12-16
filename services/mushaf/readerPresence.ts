import {qfAnalytics} from '@/services/analytics/qf';
import {guarded} from '@/services/analytics/qf/guarded';
import {qfActivityDayTracker} from '@/services/sync/qfActivityDayTracker';

interface ReaderPresence {
  setReaderFocused(focused: boolean): void;
  showPages(pages: readonly number[]): void;
  stop(): void;
}

// The facade replaces its inactive timer at startup.
function notify(send: (observer: ReaderPresence) => void): void {
  for (const observer of [qfActivityDayTracker, qfAnalytics.reading]) {
    guarded(() => send(observer));
  }
}

export const readerPresence: ReaderPresence = {
  setReaderFocused: focused =>
    notify(observer => observer.setReaderFocused(focused)),
  showPages: pages => notify(observer => observer.showPages(pages)),
  stop: () => notify(observer => observer.stop()),
};
