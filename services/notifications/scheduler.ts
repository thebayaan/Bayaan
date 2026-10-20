// @ai-generated
// Qariah (Sprint 48, S48.6): which notification to send, and the candidates.
import type {Reciter} from '@/data/reciterData';
import {listRecitations, type RecitationEntry} from './catalogDiff';
import type {
  NotificationCandidate,
  NotificationTextKey,
  NotificationTrigger,
  NotificationType,
  NotificationTypePrefs,
  RecitationKey,
} from './types';

/** The order when two types compete for the one notice of a day (the plan: 1, 5, 2, 3, 4). */
export const NOTIFICATION_PRIORITY: readonly NotificationType[] = [
  'followed_recitation',
  'whats_new',
  'new_recitation',
  'kahf_friday',
  'continue_listening',
];

/** More new recitations of one type than this give one summary notice. */
export const RECITATION_SUMMARY_THRESHOLD = 3;

/** The surah of the Friday reminder. */
export const KAHF_SURAH = 18;

/** Each Friday at 09:00 local time (expo-notifications weekday 6 = Friday). */
export const KAHF_FRIDAY_TRIGGER: NotificationTrigger = {
  kind: 'weekly',
  weekday: 6,
  hour: 9,
  minute: 0,
};

/** "Continue listening" comes this many days after the last play. */
export const CONTINUE_LISTENING_DELAY_DAYS = 3;

/** The local calendar day of `date` as `YYYY-MM-DD` (the unit of the daily limit). */
export function localDay(date: Date = new Date()): string {
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${date.getFullYear()}-${month}-${day}`;
}

export interface PickNotificationInput {
  candidates: readonly NotificationCandidate[];
  prefs: NotificationTypePrefs;
  permissionGranted: boolean;
  /**
   * The user is in the `local_notifications_holdout` arm. Pass `true` when the
   * arm is not known yet: a holdout user must never get a notice.
   */
  holdout: boolean;
  /** `localDay()` of now. */
  todayLocal: string;
  /** The day of the last posted notice (`useNotificationPrefsStore`). */
  lastNotifiedDay: string | null;
}

/**
 * At most ONE candidate for the day: the first candidate of the first type in
 * `NOTIFICATION_PRIORITY` whose toggle is on. Nothing for a holdout user,
 * without permission, or when a notice already went out today. Among
 * candidates of one type, the first one wins (the builders put the newest
 * first).
 */
export function pickNotification(
  input: PickNotificationInput,
): NotificationCandidate | null {
  const {candidates, prefs, permissionGranted, holdout} = input;
  if (holdout || !permissionGranted) return null;
  if (input.lastNotifiedDay === input.todayLocal) return null;
  for (const type of NOTIFICATION_PRIORITY) {
    // Strict: a missing value is OFF.
    if (prefs[type] !== true) continue;
    const candidate = candidates.find(c => c.type === type);
    if (candidate) return candidate;
  }
  return null;
}

// ---------------------------------------------------------------------------
// The recitation candidates

type RecitationType = 'followed_recitation' | 'new_recitation';

const RECITATION_TEXT: Record<
  RecitationType,
  {
    title: NotificationTextKey;
    body: NotificationTextKey;
    bodyRange: NotificationTextKey;
    summaryTitle: NotificationTextKey;
    summaryBody: NotificationTextKey;
  }
> = {
  followed_recitation: {
    title: 'qariah:notifications.followedRecitation.title',
    body: 'qariah:notifications.followedRecitation.body',
    bodyRange: 'qariah:notifications.followedRecitation.bodyRange',
    summaryTitle: 'qariah:notifications.followedRecitationSummary.title',
    summaryBody: 'qariah:notifications.followedRecitationSummary.body',
  },
  new_recitation: {
    title: 'qariah:notifications.newRecitation.title',
    body: 'qariah:notifications.newRecitation.body',
    bodyRange: 'qariah:notifications.newRecitation.bodyRange',
    summaryTitle: 'qariah:notifications.newRecitationSummary.title',
    summaryBody: 'qariah:notifications.newRecitationSummary.body',
  },
};

export interface BuildRecitationCandidatesInput {
  /** From `diffCatalog`. */
  newKeys: readonly RecitationKey[];
  /** The catalog that `newKeys` came from. */
  reciters: readonly Reciter[];
  /** `useFavoriteRecitersStore.getState().favoriteReciterIds` ("follow" = favorite). */
  favoriteReciterIds: readonly string[];
  /** The reciter name in the app language. Default: the catalog `name`. */
  formatReciterName?: (reciter: Reciter) => string;
  /** The surah name in the app language. Default: the surah number. */
  formatSurahName?: (surah: number) => string;
}

// Plain comparisons, not `localeCompare`: the order must not depend on the ICU
// data of the JS engine (as `getNewlyAddedRecitations`).
function compareText(a: string, b: string): number {
  return a < b ? -1 : a > b ? 1 : 0;
}

/** Newest first: `addedAt` (a missing date last), then reciter name, rewayah id, surah. */
function newestFirst(a: RecitationEntry, b: RecitationEntry): number {
  if (a.addedAt !== b.addedAt) {
    if (a.addedAt === undefined) return 1;
    if (b.addedAt === undefined) return -1;
    return compareText(b.addedAt, a.addedAt);
  }
  return (
    compareText(a.reciter.name, b.reciter.name) ||
    compareText(a.rewayah.id, b.rewayah.id) ||
    a.surah - b.surah
  );
}

/**
 * The candidates for the new recitations. A recitation of a favorite reciter
 * gives a `followed_recitation` candidate and nothing else; each other one, a
 * `new_recitation` candidate. When a type has more than
 * `RECITATION_SUMMARY_THRESHOLD` recitations, it gives ONE summary candidate
 * (the count and the reciter of the newest one) that opens the Listen tab.
 * Newest first within each type. A key that is not in `reciters` is skipped.
 */
export function buildRecitationCandidates(
  input: BuildRecitationCandidatesInput,
): NotificationCandidate[] {
  const {
    newKeys,
    reciters,
    favoriteReciterIds,
    formatReciterName = reciter => reciter.name,
    formatSurahName = surah => String(surah),
  } = input;
  if (newKeys.length === 0) return [];

  const wanted = new Set(newKeys);
  const favorites = new Set(favoriteReciterIds);
  const entries = listRecitations(reciters)
    .filter(entry => wanted.has(entry.key))
    .sort(newestFirst);

  const byType: Record<RecitationType, RecitationEntry[]> = {
    followed_recitation: [],
    new_recitation: [],
  };
  for (const entry of entries) {
    byType[
      favorites.has(entry.reciter.id) ? 'followed_recitation' : 'new_recitation'
    ].push(entry);
  }

  const out: NotificationCandidate[] = [];
  for (const type of ['followed_recitation', 'new_recitation'] as const) {
    const group = byType[type];
    if (group.length === 0) continue;
    const text = RECITATION_TEXT[type];

    if (group.length > RECITATION_SUMMARY_THRESHOLD) {
      const newest = group[0];
      const reciterName = formatReciterName(newest.reciter);
      const count = group.length;
      out.push({
        type,
        title:
          type === 'followed_recitation'
            ? {key: text.summaryTitle}
            : {key: text.summaryTitle, params: {count}},
        body:
          type === 'followed_recitation'
            ? {key: text.summaryBody, params: {count, reciterName}}
            : {key: text.summaryBody, params: {reciterName}},
        target: {kind: 'listen'},
        dedupeKey: `${type}:summary:${count}:${newest.key}`,
      });
      continue;
    }

    for (const entry of group) {
      const surahName = formatSurahName(entry.surah);
      out.push({
        type,
        title: {
          key: text.title,
          params: {reciterName: formatReciterName(entry.reciter)},
        },
        body: entry.range
          ? {
              key: text.bodyRange,
              params: {surahName, from: entry.range.from, to: entry.range.to},
            }
          : {key: text.body, params: {surahName}},
        target: {
          kind: 'recitation',
          reciterId: entry.reciter.id,
          reciterSlug: entry.reciter.slug ?? null,
          rewayahId: entry.rewayah.id,
          surah: entry.surah,
        },
        dedupeKey: `${type}:${entry.key}`,
      });
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// The scheduled types

/** The Friday Al-Kahf reminder. A tap opens the recitations of surah 18. */
export function kahfFridayCandidate(): NotificationCandidate {
  return {
    type: 'kahf_friday',
    title: {key: 'qariah:notifications.kahfFriday.title'},
    body: {key: 'qariah:notifications.kahfFriday.body'},
    target: {kind: 'surah', surah: KAHF_SURAH},
    dedupeKey: 'kahf_friday',
  };
}

/** "Continue listening". A tap restores the last session. */
export function continueListeningCandidate(): NotificationCandidate {
  return {
    type: 'continue_listening',
    title: {key: 'qariah:notifications.continueListening.title'},
    body: {key: 'qariah:notifications.continueListening.body'},
    target: {kind: 'continue_listening'},
    dedupeKey: 'continue_listening',
  };
}

/**
 * `CONTINUE_LISTENING_DELAY_DAYS` calendar days after the last play, at the
 * same local time of day. It adds calendar days, not 72 hours, so a change to
 * or from summer time does not move the time of day.
 */
export function continueListeningTrigger(
  lastPlayAt: Date | number,
): NotificationTrigger {
  const at = new Date(lastPlayAt);
  at.setDate(at.getDate() + CONTINUE_LISTENING_DELAY_DAYS);
  return {kind: 'date', at: at.getTime()};
}
