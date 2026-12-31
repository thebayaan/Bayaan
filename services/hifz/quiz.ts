// @ai-generated
import type {PracticeTarget} from '@/services/recitation/practice/types';
import {pick} from './random';
import {
  PAGE_COUNT,
  isMemorizedAyah,
  isMemorizedPage,
  type AyahRef,
  type HifzProfile,
  type QuranIndex,
} from './types';

// Voice-answered tests a teacher would give. Each is scored only on what the
// engine is reliable at: the right ayah, in order, nothing skipped.

export type QuizKind = 'next' | 'continue' | 'whichSurah' | 'bridge';

export const QUIZ_KINDS: readonly QuizKind[] = [
  'next',
  'continue',
  'whichSurah',
  'bridge',
];

export interface QuizQuestion {
  kind: QuizKind;
  /** What the reader sees: an ayah, or only its first words. */
  prompt: {verseKey: string; words?: number};
  /** What the reader recites, for the practice take. */
  target: PracticeTarget;
  /** The ayat that answer it, shown afterwards. */
  answer: string[];
}

const key = (a: AyahRef) => `${a.surah}:${a.ayah}`;

/** Every memorised ayah, in mushaf order. */
export function memorizedAyat(
  profile: HifzProfile,
  index: QuranIndex,
): AyahRef[] {
  const out: AyahRef[] = [];
  for (let surah = 1; surah <= 114; surah++) {
    const count = index.ayahCount(surah);
    for (let ayah = 1; ayah <= count; ayah++) {
      if (isMemorizedAyah(profile, {surah, ayah})) out.push({surah, ayah});
    }
  }
  return out;
}

function passage(surah: number, ayah: number, ayahEnd: number): PracticeTarget {
  return {expected: {surah, ayah, ayahEnd}, mode: 'correction'};
}

/**
 * A question of `kind` from the memorised ayat, or null when there is none
 * (too little memorised for that kind).
 */
export function makeQuestion(
  kind: QuizKind,
  profile: HifzProfile,
  index: QuranIndex,
  rand: () => number,
): QuizQuestion | null {
  const held = memorizedAyat(profile, index);
  const isHeld = (a: AyahRef) => isMemorizedAyah(profile, a);
  switch (kind) {
    case 'next': {
      const from = held.filter(
        a =>
          a.ayah < index.ayahCount(a.surah) &&
          isHeld({surah: a.surah, ayah: a.ayah + 1}),
      );
      if (from.length === 0) return null;
      const a = pick(from, rand);
      const next = {surah: a.surah, ayah: a.ayah + 1};
      return {
        kind,
        prompt: {verseKey: key(a)},
        target: passage(next.surah, next.ayah, next.ayah),
        answer: [key(next)],
      };
    }
    case 'continue': {
      const from = held.filter(
        a =>
          a.ayah + 2 <= index.ayahCount(a.surah) &&
          isHeld({surah: a.surah, ayah: a.ayah + 2}),
      );
      if (from.length === 0) return null;
      const a = pick(from, rand);
      return {
        kind,
        prompt: {verseKey: key(a), words: 3},
        target: passage(a.surah, a.ayah, a.ayah + 2),
        answer: [0, 1, 2].map(i => key({surah: a.surah, ayah: a.ayah + i})),
      };
    }
    case 'whichSurah': {
      const from = held.filter(
        a => a.ayah >= 3 && isHeld({surah: a.surah, ayah: 1}),
      );
      if (from.length === 0) return null;
      const a = pick(from, rand);
      const opening = [key({surah: a.surah, ayah: 1})];
      if (index.ayahCount(a.surah) >= 2) {
        opening.push(key({surah: a.surah, ayah: 2}));
      }
      return {
        kind,
        prompt: {verseKey: key(a)},
        target: {expected: null, mode: 'tracking', accept: opening},
        answer: [opening[0]],
      };
    }
    case 'bridge': {
      const pages: number[] = [];
      for (let p = 1; p < PAGE_COUNT; p++) {
        if (
          isMemorizedPage(profile, p, index) &&
          isMemorizedPage(profile, p + 1, index)
        ) {
          pages.push(p);
        }
      }
      if (pages.length === 0) return null;
      const page = pick(pages, rand);
      const last = index.ayatOn(page).at(-1);
      const first = index.ayatOn(page + 1)[0];
      if (!last || !first) return null;
      return {
        kind,
        prompt: {verseKey: key(last)},
        target: passage(first.surah, first.ayah, first.ayah),
        answer: [key(first)],
      };
    }
  }
}

/** Which kinds have at least one question for this profile. */
export function availableKinds(
  profile: HifzProfile,
  index: QuranIndex,
): QuizKind[] {
  return QUIZ_KINDS.filter(
    kind => makeQuestion(kind, profile, index, () => 0) !== null,
  );
}
