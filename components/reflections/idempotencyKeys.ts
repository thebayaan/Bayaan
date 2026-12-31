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
 * - `sending`, `sent`: the sends that still run, and whether one that ended
 *   may have posted it. A refusal settles only its own send.
 * - `listed`: what was there before it was first sent, so an older post with
 *   the same text is not taken for it.
 * - `made`: the post it made, once an answer said so.
 * - `doubt`: the reader removed a post that may be the one it made. The key
 *   could then only report that one as posted, and a new key could post
 *   twice, so the reader is asked first, until an answer names another one. The same goes for a key so old that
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
  /** When it was first sent and may have been posted, epoch ms. */
  at: number;
  /** How many sends run. */
  sending: number;
  /** One that ended may have posted it. */
  sent: boolean;
  /** Null when nothing was listed yet. */
  listed: readonly PostRef[] | null;
  made: string | null;
  doubt: boolean;
  /** The removed posts that raised the doubt. */
  removed: string[];
}

/** By account, scope and text. */
const heldKeys = new Map<string, HeldKey>();

function heldId(
  scope: string,
  text: string,
  accountId = lastSignedInAccount(),
): string {
  return [accountId ?? '', scope, text].join('\u0000');
}

function hold(id: string, key: string, at: number): HeldKey {
  const held: HeldKey = {
    key,
    at,
    sending: 0,
    sent: false,
    listed: null,
    made: null,
    doubt: false,
    removed: [],
  };
  heldKeys.set(id, held);
  return held;
}

/** `accountId`: default the reader's own. */
export function heldKeyOf(
  scope: string,
  text: string,
  accountId?: string | null,
): HeldKey | undefined {
  return heldKeys.get(heldId(scope, text, accountId));
}

/** Whether a send with this key may have posted the text, or still may. */
export function mayBePosted(held: HeldKey): boolean {
  return held.sent || held.sending > 0;
}

/**
 * Call when a send starts, and the result while it still runs: whether
 * another send of the text may have posted it meanwhile, or still may.
 */
export function watchOtherSends(held: HeldKey): () => boolean {
  const {sent} = held;
  return () => held.sending > 1 || (held.sent && !sent);
}

/** Whether sending `text` again needs the reader's word first. */
export function isKeyUncertain(scope: string, text: string): boolean {
  const held = heldKeyOf(scope, text);
  return (
    !!held && mayBePosted(held) && (held.doubt || !isKeyRemembered(held.at))
  );
}

/**
 * Starts a send of `text`; its key is held from now on. `listed`: what is
 * listed now. Call `settle` with its answer: whether it may have posted it.
 */
export function startSend(
  scope: string,
  text: string,
  listed: readonly PostRef[] | null,
): {held: HeldKey; settle: (mayHaveLanded: boolean) => void} {
  const id = heldId(scope, text);
  const known = heldKeys.get(id);
  const held =
    known && isKeyRemembered(known.at)
      ? known
      : hold(id, newIdempotencyKey(), Date.now());
  // Refused so far: what counts is what is there before this send.
  if (!mayBePosted(held)) {
    held.at = Date.now();
    held.listed = listed;
  }
  held.sending += 1;
  return {
    held,
    settle: mayHaveLanded => {
      held.sending -= 1;
      if (mayHaveLanded) held.sent = true;
      else if (!mayBePosted(held)) held.doubt = false;
    },
  };
}

/** An answer named the post this key made, so nothing is unclear any more. */
export function namePost(held: HeldKey, id: string): void {
  held.made = id;
  held.doubt = false;
}

/** Holds the key `text` was sent with before the app was restarted. */
export function holdIdempotencyKey(
  scope: string,
  text: string,
  {key, at, doubt = false}: {key: string; at: number; doubt?: boolean},
  accountId?: string | null,
): void {
  if (heldKeyOf(scope, text, accountId)) return;
  const held = hold(heldId(scope, text, accountId), key, at);
  held.sent = true;
  held.doubt = doubt;
}

/** The next send of `text` gets a new key. */
export function forgetIdempotencyKey(
  scope: string,
  text: string,
  accountId?: string | null,
): void {
  heldKeys.delete(heldId(scope, text, accountId));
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

/**
 * The reader removed or rewrote `post`, a post of theirs with this text.
 * - `settled`: it is the one the key made, or no send may have posted the
 *   text. The key is forgotten, so the text can be posted anew.
 * - `another`: it says nothing about the text sent since, which keeps its key.
 * - `unclear`: it may be the one; no answer named the post and nothing listed
 *   tells. The reader is asked before the text goes out again.
 */
export function settleRemoved(
  scope: string,
  text: string,
  post: PostRef,
  accountId?: string | null,
): 'settled' | 'another' | 'unclear' {
  const held = heldKeyOf(scope, text, accountId);
  if (!held) return 'settled';
  const settled = !mayBePosted(held) || held.made === post.id;
  if (!settled && (held.made !== null || isOlderThanSend(held, post))) {
    return 'another';
  }
  // Also when settled: a send still running reports the removed post.
  held.doubt = true;
  held.removed.push(post.id);
  if (!settled) return 'unclear';
  forgetIdempotencyKey(scope, text, accountId);
  return 'settled';
}

/** Forgets every held key (tests). */
export function forgetHeldIdempotencyKeys(): void {
  heldKeys.clear();
}
