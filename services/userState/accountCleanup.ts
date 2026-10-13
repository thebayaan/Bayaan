// @ai
/**
 * M4 (TECH_DEBT #244) — remove the signed-out account's data from the device.
 *
 * Before M4, sign-out cleared only the tokens. The next account on the device
 * then:
 *   - saw the previous account's private QF notes and pulled reflections,
 *   - sent the previous account's queued writes (reading sessions,
 *     preferences) with its own token,
 *   - got no notes restore and no v1 restore, because the done flags were
 *     per device, not per account.
 *
 * This module removes that data. It keeps the device's local data: a note
 * with no QF link (made while signed out, or a push that did not finish),
 * highlights, bookmarks and the player stores. A note with only a `pending:`
 * post id is kept too: its publish did not finish, so QF may not have it.
 *
 * The QF-linked notes are on QF, so the next sign-in of the same account
 * gets them back through the notes restore and the posts pull. A local edit
 * that did not reach QF (TECH_DEBT #244 M6, held) is lost.
 *
 * Each step catches its own error, so one failure does not stop the others,
 * and sign-out always completes. Failures go to Sentry.
 */

import AsyncStorage from '@react-native-async-storage/async-storage';
import * as Sentry from '@sentry/react-native';
import type {VerseNote} from '@/types/verse-annotations';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {clearAccountSyncState} from './db';
import {isPendingPostId} from './notesSync';
import {NOTES_RESTORED_AT_KEY} from './notesRestore';
import {V1_RESTORE_FLAG_KEY} from './v1Restore';

export interface AccountCleanupResult {
  /** Number of local notes removed (QF-linked notes only). */
  notesRemoved: number;
  /** Steps that failed: 'sync-state', 'notes' or 'restore-flags'. */
  failedSteps: string[];
}

/** True when the note is linked to the QF account (a QF note or a real post). */
export function isAccountLinkedNote(
  note: Pick<VerseNote, 'qfNoteId' | 'qfPostId'>,
): boolean {
  if (note.qfNoteId) return true;
  return Boolean(note.qfPostId) && !isPendingPostId(note.qfPostId);
}

async function removeAccountLinkedNotes(): Promise<number> {
  const notes = await verseAnnotationService.getAllNotes();
  const touchedKeys = new Set<string>();
  let removed = 0;
  for (const note of notes) {
    if (!isAccountLinkedNote(note)) continue;
    await verseAnnotationService.deleteNoteById(note.id);
    removed += 1;
    touchedKeys.add(note.verseKey);
    for (const key of note.verseKeys ?? []) touchedKeys.add(key);
  }
  // Keep the Mushaf overlay true: a verse loses its note marker only when no
  // note is left on it.
  const store = useVerseAnnotationsStore.getState();
  for (const key of touchedKeys) {
    const remaining = await verseAnnotationService.getNotesCountForVerse(key);
    if (remaining === 0) store.removeNote(key);
  }
  return removed;
}

function report(step: string, e: unknown, failedSteps: string[]): void {
  failedSteps.push(step);
  if (__DEV__) console.warn(`[accountCleanup] ${step} failed:`, e);
  Sentry.captureException(e, {tags: {scope: 'sign-out-cleanup', step}});
}

/** Removes the signed-out account's data. Never throws. */
export async function clearAccountDataOnSignOut(): Promise<AccountCleanupResult> {
  const failedSteps: string[] = [];
  let notesRemoved = 0;

  try {
    await clearAccountSyncState();
  } catch (e) {
    report('sync-state', e, failedSteps);
  }

  try {
    notesRemoved = await removeAccountLinkedNotes();
  } catch (e) {
    report('notes', e, failedSteps);
  }

  try {
    await AsyncStorage.multiRemove([
      NOTES_RESTORED_AT_KEY,
      V1_RESTORE_FLAG_KEY,
    ]);
  } catch (e) {
    report('restore-flags', e, failedSteps);
  }

  return {notesRemoved, failedSteps};
}
