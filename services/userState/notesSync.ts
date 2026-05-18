/**
 * Sprint 18 / Slice B — orchestration between local notes (SQLite via
 * `VerseAnnotationDatabaseService`) and QF Notes (via `notes.ts` SDK
 * wrapper).
 *
 * `notes.ts` is the thin SDK adapter; `notesSync.ts` is the
 * local-DB-aware glue that decides whether to push to QF based on
 * auth state and patches the local row with returned QF ids.
 *
 * Callers (`components/sheets/verse-actions/NoteContent.tsx`,
 * `components/sheets/VerseNoteSheet.tsx`, plus the upcoming delete-sync
 * call from any "delete note" handler) should reach for these helpers
 * rather than calling `notes.ts` directly — that keeps the local-first
 * vs server-first decision in one place.
 */

import type {VerseNote} from '@/types/verse-annotations';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import * as qfNotes from './notes';
import * as Auth from '@/services/auth/qfOAuth';

function buildRanges(note: Pick<VerseNote, 'verseKey' | 'verseKeys'>): string[] {
  if (note.verseKeys && note.verseKeys.length > 0) {
    return [qfNotes.verseKeysToRange(note.verseKeys)];
  }
  return [qfNotes.verseKeyToRange(note.verseKey)];
}

/**
 * Push a freshly-created (or unsynced) local note up to QF. Optionally
 * publish in the same pass. Patches the local row with returned ids.
 *
 * Silently no-ops when the user is signed out (notes stay local-only,
 * matching Bayaan upstream behavior).
 *
 * Errors from QF surface to the caller — the local note is already
 * created either way, so a failure here doesn't lose the user's content.
 */
export async function pushLocalNoteToQf(
  localNote: VerseNote,
  opts: {publish: boolean},
): Promise<{qfNoteId: string | null; qfPostId: string | null}> {
  const signedIn = await Auth.isSignedIn();
  if (!signedIn) {
    return {qfNoteId: null, qfPostId: null};
  }

  const qf = await qfNotes.createNote({
    body: localNote.content,
    ranges: buildRanges(localNote),
  });

  let qfPostId: string | null = null;
  if (opts.publish) {
    qfPostId = await qfNotes.publishNote(qf.id);
  }

  await verseAnnotationService.patchNoteQfIds(localNote.id, {
    qfNoteId: qf.id,
    qfPostId,
  });

  return {qfNoteId: qf.id, qfPostId};
}

/**
 * Toggle publish state on an already-synced note. Returns the new
 * `qfPostId` (string after publish, null after unpublish).
 *
 * Pre-conditions:
 *  - User must be signed in.
 *  - `localNote.qfNoteId` must be set (the note has been pushed to QF).
 *    Throws if not — callers should pushLocalNoteToQf first.
 */
export async function setNotePublishState(
  localNote: VerseNote,
  publish: boolean,
): Promise<string | null> {
  if (!localNote.qfNoteId) {
    throw new Error(
      'setNotePublishState: note has not been synced to QF yet; call pushLocalNoteToQf first.',
    );
  }

  if (publish) {
    if (localNote.qfPostId) {
      // Already published; no-op.
      return localNote.qfPostId;
    }
    const postId = await qfNotes.publishNote(localNote.qfNoteId);
    await verseAnnotationService.patchNoteQfIds(localNote.id, {
      qfPostId: postId,
    });
    return postId;
  }

  // Unpublish path.
  if (!localNote.qfPostId) {
    // Already private; no-op.
    return null;
  }
  await qfNotes.unpublishNote(localNote.qfPostId);
  await verseAnnotationService.patchNoteQfIds(localNote.id, {qfPostId: null});
  return null;
}

/**
 * Delete-side sync — when the user removes a local note, also delete
 * the QF note (which cascades the Post if any) if it was synced.
 *
 * Silently no-ops for unsynced notes (local-only, signed-out case).
 * Errors from QF are swallowed — the local delete is authoritative;
 * orphaned QF rows are recoverable via the next list-and-reconcile
 * pass (out of scope for Sprint 18).
 */
export async function syncDeleteToQf(
  localNote: VerseNote,
): Promise<void> {
  if (!localNote.qfNoteId) return;
  const signedIn = await Auth.isSignedIn();
  if (!signedIn) return;
  try {
    await qfNotes.deleteNote(localNote.qfNoteId);
  } catch {
    // Best-effort. Next reconcile pass (Sprint 19+) catches drift.
  }
}
