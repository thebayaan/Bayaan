// @ai-generated
// services/widgets/live-activity/planRecitationActivity.ts
// The policy of the "Follow my recitation" Live Activity, as pure functions.
// It shows while a follow-along take has found the reader, changes once per
// ayah (never per word), and ends with the take. syncRecitationActivity.ts
// runs the plans.
import type {
  ActivityStartResult,
  RecitationActivityState,
} from 'bayaan-widgets';

/**
 * A locked take stops itself after two minutes with no followed word
 * (BACKGROUND_IDLE_MS in sessionRunner), so an activity that has not heard
 * from the app a minute past that is stale.
 */
export const RECITATION_STALE_MS = 3 * 60 * 1000;
/** A long ayah keeps the same state: push the stale date this often. */
export const RECITATION_REFRESH_MS = 60 * 1000;
/** Characters of the ayah shown. */
export const PREVIEW_CHARS = 60;

/** What the activity needs from the follow-along store. */
export interface RecitationActivityInput {
  status: string;
  verseKey: string | null;
  recitedVerseKeys: readonly string[];
}

/** Quran facts, injected so the policy stays pure. */
export interface RecitationActivitySource {
  surahName: (surah: number) => string | null;
  ayahCount: (surah: number) => number;
  /** The ayah's Hafs text from the app's own data, or null. */
  verseText: (verseKey: string) => string | null;
}

export interface RecitationActivityMemory {
  /** An activity is on screen. */
  live: boolean;
  /** The state last sent. */
  shown: RecitationActivityState | null;
  sentAt: number;
  /** The reader dismissed it or the system refused: not again this take. */
  suppressed: boolean;
}

export const INITIAL_RECITATION_ACTIVITY_MEMORY: RecitationActivityMemory = {
  live: false,
  shown: null,
  sentAt: 0,
  suppressed: false,
};

export type RecitationActivityPlan =
  | {kind: 'start' | 'update'; state: RecitationActivityState; staleAt: number}
  | {kind: 'end'}
  | {kind: 'reset'}
  | {kind: 'none'};

/** The opening of an ayah, cut at a word. */
export function previewOf(text: string | null): string {
  const clean = (text ?? '').replace(/\s+/g, ' ').trim();
  if (clean.length <= PREVIEW_CHARS) return clean;
  const cut = clean.slice(0, PREVIEW_CHARS);
  const space = cut.lastIndexOf(' ');
  return `${space > 0 ? cut.slice(0, space) : cut}…`;
}

/** The state to show, or null when no take has found the reader. */
export function recitationActivityState(
  input: RecitationActivityInput,
  source: RecitationActivitySource,
): RecitationActivityState | null {
  if (input.status !== 'listening' && input.status !== 'paused') return null;
  if (!input.verseKey) return null;
  const [surah, ayah] = input.verseKey.split(':').map(Number);
  if (!Number.isInteger(surah) || !Number.isInteger(ayah)) return null;
  return {
    surahName: source.surahName(surah) ?? String(surah),
    surah,
    ayah,
    ayahCount: source.ayahCount(surah),
    preview: previewOf(source.verseText(input.verseKey)),
    recited: input.recitedVerseKeys.length,
    isPaused: input.status === 'paused',
  };
}

function sameState(
  a: RecitationActivityState | null,
  b: RecitationActivityState,
): boolean {
  return (
    !!a &&
    a.surah === b.surah &&
    a.ayah === b.ayah &&
    a.isPaused === b.isPaused &&
    a.recited === b.recited &&
    a.surahName === b.surahName &&
    a.preview === b.preview &&
    a.ayahCount === b.ayahCount
  );
}

export function planRecitationActivity(
  memory: RecitationActivityMemory,
  desired: RecitationActivityState | null,
  now: number,
): RecitationActivityPlan {
  if (!desired) {
    if (memory.live) return {kind: 'end'};
    // The take is over: the next one may show again.
    return memory.suppressed || memory.shown ? {kind: 'reset'} : {kind: 'none'};
  }
  if (memory.suppressed) return {kind: 'none'};
  const staleAt = now + RECITATION_STALE_MS;
  if (!memory.live) return {kind: 'start', state: desired, staleAt};
  if (!sameState(memory.shown, desired)) {
    return {kind: 'update', state: desired, staleAt};
  }
  if (now - memory.sentAt >= RECITATION_REFRESH_MS) {
    return {kind: 'update', state: desired, staleAt};
  }
  return {kind: 'none'};
}

export function afterRecitationStart(
  memory: RecitationActivityMemory,
  state: RecitationActivityState,
  result: ActivityStartResult,
  now: number,
): RecitationActivityMemory {
  if (result === 'started' || result === 'updated') {
    return {live: true, shown: state, sentAt: now, suppressed: false};
  }
  // Refused while the app was not active: try again on the next change.
  if (result === 'deferred') return memory;
  // Turned off, unsupported or failed: not again this take.
  return {...INITIAL_RECITATION_ACTIVITY_MEMORY, suppressed: true};
}

export function afterRecitationUpdate(
  memory: RecitationActivityMemory,
  state: RecitationActivityState,
  ok: boolean,
  now: number,
): RecitationActivityMemory {
  if (ok) return {...memory, shown: state, sentAt: now};
  // Gone from the screen: the reader swiped it away. Respect that.
  return {...INITIAL_RECITATION_ACTIVITY_MEMORY, suppressed: true};
}
