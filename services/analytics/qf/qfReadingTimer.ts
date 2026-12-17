// @ai-generated
/**
 * Quran reading time on the mushaf (`quran_reading_time`, standard §5). A
 * one-second tick credits one second to the pages on screen while the app is
 * in the foreground, the reader is the focused screen and the pages' text has
 * loaded. Seconds are kept per bucket (pages, mode, rewayah, script) and sent
 * every 5 seconds, and when counting stops (app leaves the foreground, the
 * reader is covered or closed). There is no idle timeout.
 */
import type {QfEventProps, QfReadingMode} from './qfEventCatalog';

export const READING_TICK_MS = 1_000;
export const READING_FLUSH_MS = 5_000;

type ReadingProps = QfEventProps['quran_reading_time'];

export interface QfReaderSettings {
  readingMode: QfReadingMode;
  rewayahId: string;
  mushafRenderer: string;
}

export interface QfReadingTimerDeps {
  track(props: ReadingProps): void;
  /** Hafs verse keys on a page, in order; empty while it loads. */
  getVerseKeysForPage(page: number): string[];
  getSettings(): QfReaderSettings;
}

export interface QfReadingTimer {
  /** The pages now on screen (two in facing-pages mode). */
  showPages(pages: readonly number[]): void;
  setReaderFocused(focused: boolean): void;
  setAppActive(active: boolean): void;
  /** The reader closed: send what was counted. */
  stop(): void;
  /** Send pending seconds now. */
  flush(): void;
  /** Discard pending seconds and the partial tick on opt-out or owner change. */
  reset(): void;
}

/**
 * Ordered verse keys as comma-separated same-surah ranges:
 * `['1:6','1:7','2:1']` → `1:6-1:7,2:1-2:1`.
 */
export function verseKeysToRanges(verseKeys: readonly string[]): string {
  const ranges: string[] = [];
  let first: string | null = null;
  let last: string | null = null;
  const surahOf = (key: string) => key.split(':')[0];
  for (const key of verseKeys) {
    if (first && last && surahOf(key) === surahOf(first)) {
      last = key;
      continue;
    }
    if (first && last) ranges.push(`${first}-${last}`);
    first = key;
    last = key;
  }
  if (first && last) ranges.push(`${first}-${last}`);
  return ranges.join(',');
}

export function createQfReadingTimer(deps: QfReadingTimerDeps): QfReadingTimer {
  let pages: number[] = [];
  let verseKeys: string[] = [];
  let readerFocused = true;
  let appActive = true;
  let tickTimer: ReturnType<typeof setInterval> | null = null;
  /** Ticks since the last flush; every 5th sends (one timer, one order). */
  let ticksSinceFlush = 0;
  const buckets = new Map<string, ReadingProps>();

  const counting = () => appActive && readerFocused && pages.length > 0;

  /** The open pages' verses; loaded lazily while the mushaf data loads. */
  function currentVerseKeys(): string[] {
    if (verseKeys.length > 0) return verseKeys;
    const keys: string[] = [];
    let complete = true;
    for (const page of pages) {
      try {
        const pageKeys = deps.getVerseKeysForPage(page);
        if (pageKeys.length === 0) complete = false;
        keys.push(...pageKeys);
      } catch {
        // Data still loading: this page counts nothing yet.
        complete = false;
      }
    }
    // Kept only once every shown page has loaded, so a page that loads
    // later in a spread joins the ranges.
    if (complete) verseKeys = keys;
    return keys;
  }

  function tick(): void {
    if (!counting()) return;
    ticksSinceFlush += 1;
    credit();
    if (ticksSinceFlush * READING_TICK_MS >= READING_FLUSH_MS) flush();
  }

  function credit(): void {
    const keys = currentVerseKeys();
    // Content that is loading or empty counts nothing (§5.1).
    if (keys.length === 0) return;
    const settings = deps.getSettings();
    const bucket: Omit<ReadingProps, 'duration_seconds'> = {
      page_number: Math.min(...pages),
      surah_number: Number(keys[0].split(':')[0]),
      ranges: verseKeysToRanges(keys),
      reading_mode: settings.readingMode,
      rewayah_id: settings.rewayahId,
      mushaf_renderer: settings.mushafRenderer,
    };
    const key = JSON.stringify(bucket);
    const existing = buckets.get(key);
    if (existing) existing.duration_seconds += 1;
    else buckets.set(key, {...bucket, duration_seconds: 1});
  }

  function flush(): void {
    ticksSinceFlush = 0;
    // One event per bucket that gathered at least one second.
    const pending = [...buckets.values()];
    buckets.clear();
    for (const props of pending) {
      if (props.duration_seconds >= 1) deps.track(props);
    }
  }

  function stopTimers(): void {
    if (tickTimer !== null) clearInterval(tickTimer);
    tickTimer = null;
  }

  function update(change: () => void): void {
    const was = counting();
    change();
    const now = counting();
    if (was && !now) {
      stopTimers();
      flush();
    } else if (!was && now) {
      tickTimer = setInterval(tick, READING_TICK_MS);
    }
  }

  return {
    showPages(next) {
      if (
        next.length === pages.length &&
        next.every((page, index) => page === pages[index])
      )
        return;
      update(() => {
        pages = [...next];
        verseKeys = [];
      });
    },
    setReaderFocused(focused) {
      update(() => {
        readerFocused = focused;
      });
    },
    setAppActive(active) {
      update(() => {
        appActive = active;
      });
    },
    stop() {
      update(() => {
        pages = [];
        verseKeys = [];
      });
      flush();
    },
    flush,
    reset() {
      buckets.clear();
      ticksSinceFlush = 0;
      // Do not credit a partial tick from the previous owner.
      stopTimers();
      if (counting()) tickTimer = setInterval(tick, READING_TICK_MS);
    },
  };
}
