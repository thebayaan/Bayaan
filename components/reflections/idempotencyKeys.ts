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
 * All that is known about a sent text is held with its key, and not in the
 * form that sent it, so it holds for every form, and for one account only:
 * - `open`: a send may have posted it. A refusal closes only its own send.
 * - `listed`: what was there before it was first sent, so an older post with
 *   the same text is not taken for it.
 * - `made`: the post it made, once an answer said so.
 * - `doubt`: the reader removed a post that may be the one it made. The key
 *   could then only report that one as posted, and a new key could post
 *   twice, so the reader is asked first. The same goes for a key so old that
 *   the backend has forgotten it.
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

/** A post of the reader's own, as QuranReflect has it. */
export interface PostRef {
  id: string;
  /** ISO-8601, by QuranReflect's clock. */
  createdAt: string;
}

export interface HeldKey {
  readonly key: string;
  /** When it was first sent, epoch ms. */
  readonly at: number;
  open: boolean;
  /** Null when nothing was listed yet. */
  listed: readonly PostRef[] | null;
  made: string | null;
  doubt: boolean;
  /** The removed posts that raised the doubt. */
  removed: string[];
}

/** By account, scope and text. */
const heldKeys = new Map<string, HeldKey>();

function heldId(scope: string, text: string): string {
  return [lastSignedInAccount() ?? '', scope, text].join('\u0000');
}

function hold(id: string, key: string, at: number): HeldKey {
  const held: HeldKey = {
    key,
    at,
    open: false,
    listed: null,
    made: null,
    doubt: false,
    removed: [],
  };
  heldKeys.set(id, held);
  return held;
}

export function heldKeyOf(scope: string, text: string): HeldKey | undefined {
  return heldKeys.get(heldId(scope, text));
}

/** Whether sending `text` again needs the reader's word first. */
export function isKeyUncertain(scope: string, text: string): boolean {
  const held = heldKeyOf(scope, text);
  return !!held?.open && (held.doubt || !isKeyRemembered(held.at));
}

/**
 * Starts a send of `text`; its key is held from now on. `listed`: what is
 * listed now. The result closes the send again when it was refused.
 */
export function startSend(
  scope: string,
  text: string,
  listed: readonly PostRef[] | null,
): {held: HeldKey; refused: () => void} {
  const id = heldId(scope, text);
  let held = heldKeys.get(id);
  if (!held || !isKeyRemembered(held.at)) {
    held = hold(id, newIdempotencyKey(), Date.now());
  }
  const current = held;
  const wasOpen = current.open;
  if (!wasOpen) current.listed = listed;
  current.open = true;
  return {
    held: current,
    refused: () => {
      if (wasOpen) return;
      current.open = false;
      current.doubt = false;
    },
  };
}

/** Holds the key `text` was sent with before the app was restarted. */
export function holdIdempotencyKey(
  scope: string,
  text: string,
  {key, at, doubt = false}: {key: string; at: number; doubt?: boolean},
): void {
  if (heldKeyOf(scope, text)) return;
  const held = hold(heldId(scope, text), key, at);
  held.open = true;
  held.doubt = doubt;
}

/** The next send of `text` gets a new key. */
export function forgetIdempotencyKey(scope: string, text: string): void {
  heldKeys.delete(heldId(scope, text));
}

/** The reader removed `post`, which may be the one this key made. */
export function doubtHeldKey(held: HeldKey, post: PostRef): void {
  held.doubt = true;
  held.removed.push(post.id);
}

/** Whether the post an answer reports (null: it names none) is removed. */
export function isRemovedSince(held: HeldKey, id: string | null): boolean {
  return held.doubt && (id === null || held.removed.includes(id));
}

/**
 * Whether `post` was there before the text was first sent. One listed then
 * was; so was one older than any of those, by QuranReflect's own clock.
 */
export function isOlderThanSend(held: HeldKey, post: PostRef): boolean {
  const created = Date.parse(post.createdAt);
  return !!held.listed?.some(
    item => item.id === post.id || created < Date.parse(item.createdAt),
  );
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
}
