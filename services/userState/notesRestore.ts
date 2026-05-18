/**
 * Sprint 18 — first-sign-in QF Notes restore.
 *
 * Pulls the signed-in user's existing QF Notes into the local SQLite
 * cache, so a user who already has notes on QF (via quran.com or
 * another QF-backed app) sees them in Qariah without having to
 * re-create them.
 *
 * Idempotent — gated by AsyncStorage key `@qariah:notesRestoredAt`.
 * Re-running the same user on the same device is a no-op. Different
 * users on the same device: the flag is preserved (we don't want a
 * sign-in-sign-out cycle to re-pull and duplicate). For the
 * cross-user case the per-note `qf_note_id` dedupe protects against
 * duplicate inserts regardless.
 *
 * Pattern parallels Sprint 11's `v1Restore.ts` — pure functions, side
 * effects scoped to the DB + AsyncStorage. UI hook lives in
 * `services/userState/UserStateContext.tsx`.
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import * as Auth from '@/services/auth/qfOAuth';
import * as qfNotes from './notes';
import type {QfNote} from './notes';

export const NOTES_RESTORED_AT_KEY = '@qariah:notesRestoredAt';

export type NotesRestoreResult =
  | {kind: 'restored'; count: number}
  | {kind: 'already-done'}
  | {kind: 'no-auth'}
  | {kind: 'empty'}
  | {kind: 'error'; detail: string};

/**
 * Parse a QF range string (e.g. `"2:255-2:257"`) into ordered verse keys.
 * For single-verse notes (start === end) returns a one-element array.
 * Cross-surah ranges (rare) just yield the start and end as two keys
 * (we don't enumerate verses across surah boundaries — the data model
 * doesn't model that and v1 didn't either).
 */
function parseQfRange(range: string): string[] {
  const [start, end] = range.split('-');
  if (!start || !end) return [start ?? range];
  const [sSurah, sAyah] = start.split(':').map(Number);
  const [eSurah, eAyah] = end.split(':').map(Number);
  if (!Number.isFinite(sSurah) || !Number.isFinite(sAyah)) return [range];
  if (sSurah !== eSurah || !Number.isFinite(eAyah)) {
    // Cross-surah or malformed → keep both endpoints, don't enumerate.
    return start === end ? [start] : [start, end];
  }
  const keys: string[] = [];
  for (let v = sAyah; v <= eAyah; v++) {
    keys.push(`${sSurah}:${v}`);
  }
  return keys;
}

async function ingestOne(qf: QfNote): Promise<'inserted' | 'skipped'> {
  // Dedupe against any local row already synced to this QF id.
  const existing = await verseAnnotationService.getNoteByQfNoteId(qf.id);
  if (existing) return 'skipped';

  // QF guarantees at least one range per note. Use the first range as the
  // canonical anchor — Sprint 18 stores only one (verseKey, verseKeys?)
  // tuple per local row, so multi-range QF notes (rare) collapse to their
  // first range. If this becomes a real-world miss case we widen later.
  const firstRange = qf.ranges[0];
  if (!firstRange) return 'skipped';
  const keys = parseQfRange(firstRange);
  const verseKey = keys[0];
  const [surahStr, ayahStr] = verseKey.split(':');
  const surahNumber = Number(surahStr);
  const ayahNumber = Number(ayahStr);
  if (!Number.isFinite(surahNumber) || !Number.isFinite(ayahNumber)) {
    return 'skipped';
  }
  const isRange = keys.length > 1;

  const localNote = await verseAnnotationService.addNote(
    verseKey,
    surahNumber,
    ayahNumber,
    qf.body,
    isRange ? keys : undefined,
    undefined, // rewayah — QF doesn't track this; use app default
  );

  await verseAnnotationService.patchNoteQfIds(localNote.id, {
    qfNoteId: qf.id,
    qfPostId: null,
  });

  // Hydrate the in-memory verseAnnotationsStore so the Mushaf overlay
  // shows the new notes immediately.
  const store = useVerseAnnotationsStore.getState();
  for (const k of keys) store.addNote(k);

  return 'inserted';
}

/**
 * Idempotent first-sign-in restore. Safe to call after every auth
 * transition into 'authenticated' — the flag short-circuits subsequent
 * runs.
 */
export async function restoreQfNotesOnce(): Promise<NotesRestoreResult> {
  if (!(await Auth.isSignedIn())) {
    return {kind: 'no-auth'};
  }

  const done = await AsyncStorage.getItem(NOTES_RESTORED_AT_KEY);
  if (done) return {kind: 'already-done'};

  try {
    const list = await qfNotes.listNotes();
    if (list.length === 0) {
      await AsyncStorage.setItem(
        NOTES_RESTORED_AT_KEY,
        String(Date.now()),
      );
      return {kind: 'empty'};
    }

    let inserted = 0;
    for (const qf of list) {
      try {
        const outcome = await ingestOne(qf);
        if (outcome === 'inserted') inserted += 1;
      } catch (err) {
        // Continue on per-note error — don't let one bad row block restore.
        if (__DEV__) {
          console.warn('[notesRestore] ingest failed for note', qf.id, err);
        }
      }
    }

    await AsyncStorage.setItem(NOTES_RESTORED_AT_KEY, String(Date.now()));
    return {kind: 'restored', count: inserted};
  } catch (err) {
    const detail = err instanceof Error ? err.message : String(err);
    return {kind: 'error', detail};
  }
}

/** Test-only: clear the done flag so the next call re-runs the restore. */
export async function clearNotesRestoredFlag(): Promise<void> {
  await AsyncStorage.removeItem(NOTES_RESTORED_AT_KEY);
}
