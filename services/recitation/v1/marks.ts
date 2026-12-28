import type {WordMark} from '../wordMarks';
import type {V1CheckAnswer} from './checkMark';
import v1Constants from './constants.json';
import {errorClassToMarkKind, isPronunciationClass} from './pronunciation';
import type {V1MaddDetail, V1Mark, V1MarkClass} from './types';

// Tilawa v5's possible mistakes, from first suspicion to what the page shows. Pure,
// so tests and benchmarks replay exactly what the app does.
//
// Matching tilawa.dev (direct v5 confirmation — no secondLook delay):
// - suspected: noted, nothing shows.
// - confirmed: shown immediately!
// - resolved: the reader corrected themselves. A shown mark becomes corrected;
//   one not shown yet is dropped.
// - uncertain: Tilawa could not tell. Dropped unless already shown.
//
// The restart rule: a shown wrong, left-out, tashkeel, or tajweed mark becomes
// corrected when the reader goes back before it in its ayah and reads on past
// it with no new mark there.

export type V1Status =
  | 'suspected'
  | 'checking'
  | 'shown'
  | 'corrected'
  | 'cancelled'
  | 'dropped';

export interface Place {
  surah: number;
  ayah: number;
  word: number;
}

export interface V1Entry {
  id: string;
  errorClass: V1MarkClass;
  place: Place;
  totalWords: number;
  status: V1Status;
  /** Audio seconds of the first state seen. */
  since: number;
  /** Audio seconds it was confirmed. */
  confirmedAt?: number;
  /** An added word: the word after the gap. */
  gapRight?: Place;
  /** A skipped passage: where the reader went on. */
  resumedAt?: Place;
  /** The restart rule: the reader went back before it since it showed. */
  wentBack?: boolean;
  /** Expected phonetic sequence (for short_vowel omission text). */
  expected?: string;
  /** Observed phonetic sequence (never shown verbatim as Quran text). */
  observed?: string;
  /** Measured vs expected harakat for `madd_natural`. */
  madd?: V1MaddDetail;
}

export type V1Book = ReadonlyMap<string, V1Entry>;

export function emptyV1Book(): V1Book {
  return new Map();
}

const order = (a: Place, b: Place) =>
  a.surah - b.surah || a.ayah - b.ayah || a.word - b.word;

const placeKey = (p: Place) => `${p.surah}:${p.ayah}:${p.word}`;

function withEntry(book: V1Book, entry: V1Entry): V1Book {
  const next = new Map(book);
  next.set(entry.id, entry);
  return next;
}

/**
 * One of Tilawa v5's checker states.
 * Confirmed marks become `'shown'` immediately (matching tilawa.dev), with
 * `shownNow: true` so the caller can publish and trigger mistake haptics.
 */
export function noteV1Mark(
  book: V1Book,
  mark: V1Mark,
): {book: V1Book; toCheck: V1Entry | null; shownNow: boolean} {
  const known = book.get(mark.id);
  const place = {surah: mark.surah, ayah: mark.ayah, word: mark.word};
  const detail = {
    ...(mark.expected !== undefined
      ? {expected: mark.expected}
      : known?.expected !== undefined
        ? {expected: known.expected}
        : {}),
    ...(mark.observed !== undefined
      ? {observed: mark.observed}
      : known?.observed !== undefined
        ? {observed: known.observed}
        : {}),
    ...(mark.madd !== undefined
      ? {madd: mark.madd}
      : known?.madd !== undefined
        ? {madd: known.madd}
        : {}),
    // @ai-start
    ...(mark.resumedAt !== undefined
      ? {resumedAt: mark.resumedAt}
      : known?.resumedAt !== undefined
        ? {resumedAt: known.resumedAt}
        : {}),
    // @ai-end
  };
  switch (mark.state) {
    case 'suspected':
      if (known) return {book, toCheck: null, shownNow: false};
      return {
        book: withEntry(book, {
          id: mark.id,
          errorClass: mark.errorClass,
          place,
          totalWords: mark.totalWords,
          status: 'suspected',
          since: mark.audioTime,
          ...detail,
        }),
        toCheck: null,
        shownNow: false,
      };
    case 'confirmed': {
      if (known && known.status !== 'suspected') {
        return {book, toCheck: null, shownNow: false};
      }
      const entry: V1Entry = {
        id: mark.id,
        errorClass: mark.errorClass,
        place,
        totalWords: mark.totalWords,
        status: 'shown',
        since: known?.since ?? mark.audioTime,
        confirmedAt: mark.audioTime,
        ...detail,
      };
      return {book: withEntry(book, entry), toCheck: null, shownNow: true};
    }
    case 'resolved':
      if (!known) return {book, toCheck: null, shownNow: false};
      if (known.status === 'shown') {
        return {
          book: withEntry(book, {...known, status: 'corrected'}),
          toCheck: null,
          shownNow: false,
        };
      }
      if (known.status === 'suspected' || known.status === 'checking') {
        return {
          book: withEntry(book, {...known, status: 'dropped'}),
          toCheck: null,
          shownNow: false,
        };
      }
      return {book, toCheck: null, shownNow: false};
    case 'uncertain':
      if (known?.status === 'suspected' || known?.status === 'checking') {
        return {
          book: withEntry(book, {...known, status: 'dropped'}),
          toCheck: null,
          shownNow: false,
        };
      }
      return {book, toCheck: null, shownNow: false};
  }
}

/** Kept for compatibility with legacy second-look check callers/tests. */
export function answerV1Check(
  book: V1Book,
  id: string,
  answer: V1CheckAnswer,
): V1Book {
  const entry = book.get(id);
  if (entry?.status !== 'checking') return book;
  if (answer.outcome === 'cancelled') {
    return withEntry(book, {...entry, status: 'cancelled'});
  }
  return withEntry(book, {
    ...entry,
    status: 'shown',
    ...(answer.outcome === 'kept' && answer.gapRight
      ? {gapRight: answer.gapRight}
      : {}),
    ...(answer.outcome === 'kept' && answer.resumedAt
      ? {resumedAt: answer.resumedAt}
      : {}),
  });
}

/** Marks the restart rule applies to: wrong, omitted, or pronunciation/tajweed notes on a word. */
const restartable = (e: V1Entry) =>
  e.status === 'shown' &&
  (e.errorClass === 'wrong_word' ||
    e.errorClass === 'omitted_word' ||
    isPronunciationClass(e.errorClass));

/**
 * The cursor moved to `at`: the restart rule. A shown mark whose ayah the
 * reader went back in (before the word), and then read past, becomes
 * corrected, unless a newer mark stands on the same word.
 */
export function noteV1Place(book: V1Book, at: Place): V1Book {
  let next: Map<string, V1Entry> | null = null;
  const set = (e: V1Entry) => {
    next ??= new Map(book);
    next.set(e.id, e);
  };
  for (const e of book.values()) {
    if (!restartable(e)) continue;
    const sameAyah = e.place.surah === at.surah && e.place.ayah === at.ayah;
    if (!sameAyah) continue;
    if (at.word < e.place.word) {
      if (!e.wentBack) set({...e, wentBack: true});
    } else if (at.word > e.place.word && e.wentBack) {
      const newer = [...book.values()].some(
        o =>
          o.id !== e.id &&
          placeKey(o.place) === placeKey(e.place) &&
          (o.status === 'checking' || o.status === 'shown') &&
          !o.wentBack &&
          (o.confirmedAt ?? o.since) > (e.confirmedAt ?? e.since),
      );
      if (!newer) set({...e, status: 'corrected', wentBack: false});
    }
  }
  return next ?? book;
}

/** Display priority when multiple non-added marks land on the same word. */
function kindPriority(kind: WordMark['kind']): number {
  switch (kind) {
    case 'wrong':
    case 'missed':
      return 3;
    case 'tashkeel':
      return 2;
    case 'tajweed':
      return 1;
    case 'added':
      return 0;
  }
}

/** Whole ayat between a skip's first left-out word and where the reader went on. */
function wholeAyatSkipped(from: Place, to: Place): number {
  if (from.surah !== to.surah) return Infinity;
  const firstWhole = from.word === 0 ? from.ayah : from.ayah + 1;
  return Math.max(0, to.ayah - firstWhole);
}

/** At most this many words of one skipped passage are marked one by one. */
const MAX_SKIPPED_WORDS = 20;

export interface V1Shown {
  marks: WordMark[];
  /** Whole ayat a shown skip left out ("surah:ayah"). */
  skippedAyat: string[];
}

/**
 * What the page shows: one non-added mark per word (active mistake over
 * corrected; memorization > tashkeel > tajweed), plus any added-word caret
 * before the word, and the whole ayat skipped passages left out.
 * @param wordCount - Words in an ayah, for a skip that runs past its own ayah
 */
export function shownV1(
  book: V1Book,
  wordCount: (surah: number, ayah: number) => number,
): V1Shown {
  const byKey = new Map<string, WordMark>();
  const ayat = new Set<string>();
  const put = (place: Place, totalWords: number, e: V1Entry) => {
    const kind = errorClassToMarkKind(e.errorClass);
    const key = `${placeKey(place)}${kind === 'added' ? '+' : ''}`;
    const status = e.status === 'shown' ? 'mistake' : 'corrected';
    const old = byKey.get(key);
    if (old) {
      if (old.status === 'mistake' && status !== 'mistake') return;
      if (
        old.status === status &&
        kindPriority(old.kind) >= kindPriority(kind)
      ) {
        return;
      }
    }
    byKey.set(key, {
      ...place,
      totalWords,
      kind,
      status,
      since: e.since * 1000,
      errorClass: e.errorClass,
      ...(e.expected !== undefined ? {expected: e.expected} : {}),
      ...(e.observed !== undefined ? {observed: e.observed} : {}),
      ...(e.madd !== undefined ? {madd: e.madd} : {}),
    });
  };
  for (const e of book.values()) {
    if (e.status !== 'shown' && e.status !== 'corrected') continue;
    if (e.errorClass === 'added_word') {
      const at = e.gapRight ?? e.place;
      put(
        at,
        at.ayah === e.place.ayah ? e.totalWords : wordCount(at.surah, at.ayah),
        e,
      );
      continue;
    }
    if (e.errorClass !== 'skipped_passage' || !e.resumedAt) {
      put(e.place, e.totalWords, e);
      continue;
    }
    // A skip: each word left out, or whole ayat as ayat. One over more whole ayat
    // than a reader skips by mistake is the reader moving elsewhere: nothing shows.
    if (wholeAyatSkipped(e.place, e.resumedAt) > v1Constants.skipped.maxAyat) {
      continue;
    }
    let at: Place = {...e.place};
    let marked = 0;
    while (order(at, e.resumedAt) < 0 && marked < MAX_SKIPPED_WORDS) {
      const total = wordCount(at.surah, at.ayah);
      if (total <= 0) break;
      const wholeAyah =
        at.word === 0 &&
        (at.ayah !== e.resumedAt.ayah || at.surah !== e.resumedAt.surah);
      if (wholeAyah) {
        // @ai-start
        // One the reader went back and recited is not skipped any more.
        if (e.status === 'shown') ayat.add(`${at.surah}:${at.ayah}`);
        // @ai-end
        at = {surah: at.surah, ayah: at.ayah + 1, word: 0};
        continue;
      }
      put(at, total, e);
      marked += 1;
      at =
        at.word + 1 < total
          ? {...at, word: at.word + 1}
          : {surah: at.surah, ayah: at.ayah + 1, word: 0};
    }
  }
  const marks = [...byKey.values()].sort(
    (a, b) =>
      order(a, b) ||
      (a.kind === 'added' ? 1 : 0) - (b.kind === 'added' ? 1 : 0),
  );
  return {marks, skippedAyat: [...ayat]};
}

/** Every entry still waiting for a check (always empty in direct v5 mode). */
export function checkingV1(book: V1Book): V1Entry[] {
  return [...book.values()].filter(e => e.status === 'checking');
}
