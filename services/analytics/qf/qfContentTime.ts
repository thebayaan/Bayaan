// @ai-generated
/**
 * Reading time on the study screens and the other content outside the
 * mushaf reader (`tafsir_reading_time`, `translation_reading_time` …): the
 * method of `quran_reading_time` (standard §5). A one-second tick credits one
 * second to the content in front while the app is in the foreground and the
 * content has loaded; the seconds are sent every 5 counted seconds and when
 * counting stops (the content closes or changes, something covers it, the
 * app leaves the foreground). There is no idle timeout.
 *
 * One second, one piece of content: of the screens shown, only the one in
 * front counts. Each screen says when it is in front (its sheet on top of
 * the sheet stack, its navigation screen focused with nothing over it); of
 * several in front, the one shown last wins. Listening is separate and can
 * overlap with reading.
 */
import {READING_FLUSH_MS, READING_TICK_MS} from './qfReadingTimer';
import type {QfEventProps} from './qfEventCatalog';

export type QfContentTimeEvent =
  | 'tafsir_reading_time'
  | 'translation_reading_time'
  | 'reflections_reading_time'
  | 'lessons_reading_time'
  | 'wbw_reading_time'
  | 'word_study_reading_time'
  | 'irab_books_reading_time'
  | 'root_search_reading_time'
  | 'related_verses_reading_time'
  | 'shared_phrases_reading_time'
  | 'surah_info_reading_time'
  | 'adhkar_reading_time'
  | 'quran_reading_time';

/** An event's parameters without the seconds, which the timer adds. */
export type QfContentProps<N extends QfContentTimeEvent> = Omit<
  QfEventProps[N],
  'duration_seconds'
>;

/** What a screen shows: an event and its parameters. */
export type QfContent = {
  [N in QfContentTimeEvent]: {name: N; props: QfContentProps<N>};
}[QfContentTimeEvent];

// @ai-start
/** A language code the relay takes: `en`, `ar`, `pt-br`. */
const LANGUAGE_CODE = /^[a-z]{2,3}(?:-[a-z0-9]{2,8})?$/;
const MAX_LANGUAGES = 20;

/**
 * Reading time of the QuranReflect posts listed for a verse: lesson time when
 * every one is a lesson (the Lessons tab), else reflection time (the
 * Reflections tab, or a list a fork's provider mixes both in, whose time
 * cannot be split between rows). A post whose language QuranReflect
 * does not map comes with `language: ""`: only valid codes are named, and
 * with none (the relay requires one) nothing is counted.
 */
export function reflectionsContent(
  ayahKey: string,
  posts: readonly {type?: string; language?: string}[],
): QfContent | null {
  const languages = [
    ...new Set(posts.map(post => (post.language ?? '').toLowerCase())),
  ]
    .filter(code => LANGUAGE_CODE.test(code))
    .sort()
    .slice(0, MAX_LANGUAGES);
  if (posts.length === 0 || languages.length === 0) return null;
  return {
    name: posts.every(post => post.type === 'lesson')
      ? 'lessons_reading_time'
      : 'reflections_reading_time',
    props: {ayah_key: ayahKey, languages},
  };
}
// @ai-end

export interface QfContentTimeDeps {
  track<N extends QfContentTimeEvent>(name: N, props: QfEventProps[N]): void;
}

export type QfContentHandle = number;

export interface QfContentTime {
  /**
   * A screen is showing content. null: still loading (or empty), so nothing
   * counts (§5.1). `isFront`: nothing covers it now.
   */
  show(content: QfContent | null, isFront: () => boolean): QfContentHandle;
  /** The content changed (another verse, another tafsir) or loaded. */
  update(handle: QfContentHandle, content: QfContent | null): void;
  /** The screen closed. */
  hide(handle: QfContentHandle): void;
  setAppActive(active: boolean): void;
  /** Send the seconds counted so far. */
  flush(): void;
  /** Opt-out or a new owner: forget the seconds counted so far. */
  reset(): void;
}

interface Shown {
  content: QfContent | null;
  isFront: () => boolean;
}

interface Bucket {
  key: string;
  name: QfContentTimeEvent;
  props: object;
  seconds: number;
}

export function createQfContentTime(deps: QfContentTimeDeps): QfContentTime {
  const shown = new Map<QfContentHandle, Shown>();
  let nextHandle = 1;
  let appActive = true;
  let timer: ReturnType<typeof setInterval> | null = null;
  let bucket: Bucket | null = null;
  /** Ticks counted since the last send. */
  let ticks = 0;

  function front(): Shown | null {
    // The last shown first: a screen opened over another is in front.
    const entries = [...shown.values()];
    for (let index = entries.length - 1; index >= 0; index -= 1) {
      const entry = entries[index];
      let inFront = false;
      try {
        inFront = entry.isFront();
      } catch {
        inFront = false;
      }
      if (inFront) return entry;
    }
    return null;
  }

  function send(): void {
    ticks = 0;
    if (!bucket || bucket.seconds < 1) return;
    const {name, props, seconds} = bucket;
    bucket.seconds = 0;
    deps.track(name, {...props, duration_seconds: seconds} as never);
  }

  function tick(): void {
    const content = front()?.content;
    if (!content) {
      // Covered, closed or loading: what was counted goes now.
      send();
      bucket = null;
      return;
    }
    const key = `${content.name}:${JSON.stringify(content.props)}`;
    if (bucket?.key !== key) {
      send();
      bucket = {key, name: content.name, props: content.props, seconds: 0};
    }
    bucket.seconds += 1;
    ticks += 1;
    if (ticks * READING_TICK_MS >= READING_FLUSH_MS) send();
  }

  function syncTimer(): void {
    const run = appActive && shown.size > 0;
    if (run && timer === null) timer = setInterval(tick, READING_TICK_MS);
    if (!run && timer !== null) {
      clearInterval(timer);
      timer = null;
      send();
      bucket = null;
    }
  }

  return {
    show(content, isFront) {
      const handle = nextHandle;
      nextHandle += 1;
      shown.set(handle, {content, isFront});
      syncTimer();
      return handle;
    },
    update(handle, content) {
      const entry = shown.get(handle);
      if (entry) entry.content = content;
    },
    hide(handle) {
      if (!shown.delete(handle)) return;
      // Its seconds go at once, not with the next screen's.
      send();
      bucket = null;
      syncTimer();
    },
    setAppActive(active) {
      appActive = active;
      syncTimer();
    },
    flush: send,
    reset() {
      bucket = null;
      ticks = 0;
      // Do not credit a partial tick from the previous owner.
      if (timer !== null) {
        clearInterval(timer);
        timer = null;
      }
      syncTimer();
    },
  };
}
