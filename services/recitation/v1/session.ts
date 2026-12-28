import v1Constants from './constants.json';
import type {V1Engine} from './engine';
import {
  emptyV1Book,
  noteV1Mark,
  noteV1Place,
  shownV1,
  type Place,
  type V1Book,
  type V1Shown,
} from './marks';
import type {WordMark} from '../wordMarks';
import type {V1Mark} from './types';

// One take's Tilawa v5 marks, between the engine and the page. Matching
// tilawa.dev, confirmed marks (memorization + opt-in Tashkeel Beta and Tajweed
// Alpha) show immediately with no second-look model delay, and resolved
// self-corrections update immediately.

export interface V1TakeHost {
  /** The take's engine, while it runs. */
  engine: () => V1Engine | null;
  /** What the page should show now. */
  publish: (shown: V1Shown) => void;
  /** New mistakes just showed. */
  buzz: () => void;
  trace: (line: string) => void;
}

interface V1Take {
  host: V1TakeHost;
  // @ai-start
  /** Its word counts are still needed once the take's session has stopped. */
  engine: V1Engine | null;
  // @ai-end
  book: V1Book;
  /** Marks the reader dismissed this take, by place. */
  dismissed: Set<string>;
  over: boolean;
}

let take: V1Take | null = null;

const placeKey = (p: Place) => `${p.surah}:${p.ayah}:${p.word}`;
/** A shown mark's key: an added mark and a word mark can share a word. */
const shownKey = (p: Place, kind: WordMark['kind']) =>
  `${placeKey(p)}${kind === 'added' ? '+' : ''}`;

function visibleMarks(current: V1Take): V1Shown {
  const engine = current.host.engine() ?? current.engine; // @ai
  const shown = shownV1(current.book, (s, a) => engine?.wordCount(s, a) ?? 0);
  return {
    marks: shown.marks.filter(m => !current.dismissed.has(shownKey(m, m.kind))),
    skippedAyat: shown.skippedAyat,
  };
}

function publish(current: V1Take): V1Shown {
  const shown = visibleMarks(current);
  current.host.publish(shown);
  return shown;
}

/** A take begins: nothing from an earlier one can reach it. */
export function startV1Take(host: V1TakeHost): void {
  if (take) take.over = true;
  take = {
    host,
    engine: host.engine(), // @ai
    book: emptyV1Book(),
    dismissed: new Set(),
    over: false,
  };
}

/** One of the engine's v1_mark messages. */
export function noteV1Message(mark: V1Mark): void {
  const current = take;
  if (!current || current.over) return;
  const isAdded = mark.errorClass === 'added_word';
  const dismissId = `${placeKey(mark)}${isAdded ? '+' : ''}`;
  if (current.dismissed.has(dismissId)) {
    return;
  }
  const before = current.book;
  const beforeShown = visibleMarks(current).marks.filter(
    m => m.status === 'mistake',
  ).length;
  const {book, shownNow} = noteV1Mark(current.book, mark);
  current.book = book;
  if (mark.state !== 'suspected') {
    current.host.trace(
      `v5 ${mark.state} ${mark.errorClass} ${mark.surah}:${mark.ayah} word ${
        mark.word + 1
      }`,
    );
  }
  if (book !== before && mark.state !== 'suspected') {
    const afterShown = publish(current).marks.filter(
      m => m.status === 'mistake',
    ).length;
    if (shownNow && afterShown > beforeShown) {
      current.host.buzz();
    }
  }
}

/** The cursor moved: the restart rule may correct a mark. */
export function noteV1Cursor(at: Place): void {
  const current = take;
  if (!current || current.over || !v1Constants.restart.on) return;
  const next = noteV1Place(current.book, at);
  if (next === current.book) return;
  current.book = next;
  current.host.trace(`v5 re-read past a mark at ${at.surah}:${at.ayah}`);
  publish(current);
}

/**
 * Tilawa v5 confirms directly with no asynchronous second-look checks, so
 * settling completes immediately once the engine finishes flushing.
 */
export async function settleV1Checks(_ms: number): Promise<void> {
  return;
}

/** The reader said they read this word correctly: that mark goes for the take. */
export function dismissV1(place: Place, kind: WordMark['kind']): void {
  const current = take;
  if (!current) return;
  current.dismissed.add(shownKey(place, kind));
  publish(current);
}

/** The take is over: return the final shown marks and skipped ayat. */
export function endV1Take(): V1Shown | null {
  const current = take;
  take = null;
  if (!current) return null;
  current.over = true;
  return visibleMarks(current);
}

/** Whether a Tilawa v5 take is running. */
export function v1TakeActive(): boolean {
  return take !== null && !take.over;
}
