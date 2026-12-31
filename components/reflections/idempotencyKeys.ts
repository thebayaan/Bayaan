// @ai-generated
/**
 * One Idempotency-Key per text the reader posts. The same text keeps its
 * key however often it is sent again, so the backend replays the first
 * attempt's result, or answers that it is still checking it, instead of
 * posting twice.
 *
 * A text keeps its key from the moment it is sent, for the rest of the app
 * session, in memory, by the account sending it, where it is posted
 * (`scope`: a post's comments, an ayah) and its text: sending it again
 * after an edit back to it, or from a form opened again while the first
 * send still runs, uses the same key. A saved draft brings its key back
 * after a restart (reflectionDraftsStore). The backend holds such a key per
 * account too and never writes with it twice; after a refusal it lets the
 * same key write again.
 *
 * A new text gets a new key, and so does one whose key was forgotten: the
 * reader saw it go through, chose to write it again after the backend said
 * its outcome can no longer be told, or deleted the comment. One that went
 * through after its form closed keeps its key, on purpose: the reader never
 * saw it, and sending it again shows that result. So the same text is not
 * posted a second time there even when the reader means to; telling the two
 * apart is not worth the risk of posting twice by accident.
 *
 * A key is held with the time it was first sent: the backend forgets it after
 * a while, and would then write with it again (isKeyRemembered).
 */
import {lastSignedInAccount} from '@/services/reflections/accountSwitch';
import {newIdempotencyKey} from '@/services/reflections/reflectionInteractions';

/**
 * The backend remembers an Idempotency-Key for 7 days, and a text sent again
 * later would be posted again. A day's margin for a phone's clock.
 */
const KEY_REMEMBERED_MS = 6 * 24 * 60 * 60 * 1000;

/** Whether a key first sent at `sentAt` (epoch ms) still replays. */
export function isKeyRemembered(sentAt: number): boolean {
  return Date.now() - sentAt <= KEY_REMEMBERED_MS;
}

interface HeldKey {
  key: string;
  /** When it was first sent, epoch ms. */
  at: number;
}

/** Keys of texts sent and not settled, by account, scope and text. */
const heldKeys = new Map<string, HeldKey>();

function heldId(scope: string, text: string): string {
  return [lastSignedInAccount() ?? '', scope, text].join('\u0000');
}

/** The key to send `text` with; it is held from now on. */
export function idempotencyKeyFor(scope: string, text: string): string {
  const id = heldId(scope, text);
  const held = heldKeys.get(id);
  if (held && isKeyRemembered(held.at)) return held.key;
  const key = newIdempotencyKey();
  heldKeys.set(id, {key, at: Date.now()});
  return key;
}

/**
 * Whether `text` was sent with a key that is of no use any more: the backend
 * has forgotten it, or what it posted may be removed (doubtIdempotencyKey).
 */
export function isHeldKeySpent(scope: string, text: string): boolean {
  const held = heldKeys.get(heldId(scope, text));
  return held !== undefined && !isKeyRemembered(held.at);
}

/**
 * The reader removed a post that may be the one sent with this key. Sent
 * again, the key could only report that one as posted, and a new key could
 * post twice: the reader is asked first (isHeldKeyInDoubt).
 */
export function doubtIdempotencyKey(scope: string, text: string): void {
  const held = heldKeys.get(heldId(scope, text));
  if (held) held.at = 0;
}

export function isHeldKeyInDoubt(scope: string, text: string): boolean {
  return heldKeys.get(heldId(scope, text))?.at === 0;
}

/** Holds the key `text` was sent with before the app was restarted. */
export function holdIdempotencyKey(
  scope: string,
  text: string,
  key: string,
  sentAt: number,
): void {
  const id = heldId(scope, text);
  if (!heldKeys.has(id)) heldKeys.set(id, {key, at: sentAt});
}

/** The next send of `text` gets a new key. */
export function forgetIdempotencyKey(scope: string, text: string): void {
  heldKeys.delete(heldId(scope, text));
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
}
