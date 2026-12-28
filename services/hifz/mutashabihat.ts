// @ai-generated
import type {RecitationStopReason} from '@/services/analytics/events';
import type {AyahRef, HifzProfile} from './types';
import {isMemorizedAyah} from './types';

// The mutashabihat trainer drills the point where two look-alike ayat part
// ways. Pairs come from the app's own similar-ayat data (QUL, scores 0 to 100), kept only when
// both ayat are memorised. Missed pairs come back first.

export const MIN_PAIR_SCORE = 60;

export interface SimilarEntry {
  verseKey: string;
  similar: readonly {matchedVerseKey: string; score: number}[];
}

export interface LookAlikePair {
  /** "a|b" with a before b in mushaf order. */
  id: string;
  a: string;
  b: string;
  score: number;
}

export interface PairResult {
  /** When last drilled (ms). */
  lastAt: number;
  /** The last drill stayed on the right ayah. */
  lastHeld: boolean;
  held: number;
  missed: number;
}

function parse(key: string): AyahRef | null {
  const [surah, ayah] = key.split(':').map(Number);
  return Number.isInteger(surah) && Number.isInteger(ayah)
    ? {surah, ayah}
    : null;
}

function before(a: AyahRef, b: AyahRef): boolean {
  return a.surah < b.surah || (a.surah === b.surah && a.ayah < b.ayah);
}

export function lookAlikePairs(
  entries: readonly SimilarEntry[],
  profile: HifzProfile,
  minScore: number = MIN_PAIR_SCORE,
): LookAlikePair[] {
  const pairs = new Map<string, LookAlikePair>();
  for (const entry of entries) {
    const x = parse(entry.verseKey);
    if (!x || !isMemorizedAyah(profile, x)) continue;
    for (const s of entry.similar) {
      const y = parse(s.matchedVerseKey);
      if (!y || s.score < minScore || !isMemorizedAyah(profile, y)) continue;
      if (x.surah === y.surah && x.ayah === y.ayah) continue;
      const [a, b] = before(x, y)
        ? [entry.verseKey, s.matchedVerseKey]
        : [s.matchedVerseKey, entry.verseKey];
      const id = `${a}|${b}`;
      const known = pairs.get(id);
      if (!known || known.score < s.score) {
        pairs.set(id, {id, a, b, score: s.score});
      }
    }
  }
  return [...pairs.values()].sort((p, q) => q.score - p.score);
}

/**
 * Drill order: pairs missed last time (most recent miss first), then pairs
 * never drilled (closest look-alikes first), then held pairs, longest ago
 * first.
 */
export function drillOrder(
  pairs: readonly LookAlikePair[],
  results: Readonly<Record<string, PairResult>>,
): LookAlikePair[] {
  const rank = (p: LookAlikePair) => {
    const r = results[p.id];
    if (!r) return 1;
    return r.lastHeld ? 2 : 0;
  };
  return [...pairs].sort((p, q) => {
    const d = rank(p) - rank(q);
    if (d !== 0) return d;
    const rp = results[p.id];
    const rq = results[q.id];
    if (!rp || !rq) return q.score - p.score;
    return rank(p) === 0 ? rq.lastAt - rp.lastAt : rp.lastAt - rq.lastAt;
  });
}

export function recordDrill(
  results: Readonly<Record<string, PairResult>>,
  pairId: string,
  held: boolean,
  at: number,
): Record<string, PairResult> {
  const prev = results[pairId];
  return {
    ...results,
    [pairId]: {
      lastAt: at,
      lastHeld: held,
      held: (prev?.held ?? 0) + (held ? 1 : 0),
      missed: (prev?.missed ?? 0) + (held ? 0 : 1),
    },
  };
}

/** Stops the phone made: what was not heard says nothing about the reader. */
const CUT_SHORT: ReadonlySet<RecitationStopReason> = new Set([
  'background',
  'interruption',
  'mic_silent',
]);

/** Whether a drill take says anything: something was heard, to its end. */
export function drillCounts(verdict: {
  outcome: string;
  stopReason?: RecitationStopReason;
}): boolean {
  if (verdict.outcome === 'nothing') return false;
  return !verdict.stopReason || !CUT_SHORT.has(verdict.stopReason);
}

/**
 * Whether a drill of `target` stayed on it: recited it, with no look-alike
 * flag, and without going into the other ayah of the pair.
 */
export function drillHeld(
  target: string,
  other: string,
  verdict: {
    outcome: string;
    flags: readonly {kind: string}[];
    recited: readonly AyahRef[];
  },
): boolean {
  const heard = verdict.recited.map(a => `${a.surah}:${a.ayah}`);
  if (heard.includes(other)) return false;
  if (verdict.flags.some(f => f.kind === 'similarAyah')) return false;
  return heard.includes(target) && verdict.outcome !== 'other';
}
