// @ai-generated
/**
 * Quran Foundation events for QuranReflect actions, with the names and
 * property formats of Tadabbur's catalog (tadabor_backend
 * `config/analytics.php`), so both apps' events read the same. Each is sent
 * only once QuranReflect confirmed the action, through `qfAction` (the same
 * consent checks as every other event). QuranReflect IDs go out as digit
 * strings; an ID that is not one sends nothing, as the relay would refuse it.
 */
import {qfAction} from './qfAction';
import type {QfReflectSurface} from './qfEventCatalog';

const REFLECT_ID = /^[1-9]\d{0,19}$/;

function reflectId(id: string): string | undefined {
  return REFLECT_ID.test(id) ? id : undefined;
}

/**
 * Posts and comments whose created event went out: a send replayed with its
 * Idempotency-Key answers with the same one again.
 */
const createdSent = new Set<string>();

function firstTime(kind: 'comment' | 'reflection', id: string): boolean {
  const entry = `${kind}:${id}`;
  if (createdSent.has(entry)) return false;
  createdSent.add(entry);
  return true;
}

/** A like or unlike QuranReflect saved. */
export function qfReflectLike(
  liked: boolean,
  reflection: {id: string; type?: 'reflection' | 'lesson'},
  surface: QfReflectSurface,
): void {
  const reflection_id = reflectId(reflection.id);
  if (!reflection_id) return;
  qfAction(liked ? 'post_like_clicked' : 'post_unlike_clicked', {
    reflection_id,
    post_type: reflection.type === 'lesson' ? 'lesson' : 'reflection',
    surface,
  });
}

/**
 * A post's comments opened. Tadabbur sends this event when a comment's
 * replies open; Bayaan shows no replies, so it names the post only, with
 * its comment count.
 */
export function qfReflectCommentsOpened(reflection: {
  id: string;
  commentsCount: number;
}): void {
  const reflection_id = reflectId(reflection.id);
  if (!reflection_id) return;
  qfAction('reflection_replies_expanded', {
    reflection_id,
    reply_count: Math.max(0, Math.floor(reflection.commentsCount)),
  });
}

/**
 * A comment QuranReflect accepted, sent once per comment. Bayaan comments
 * are never replies.
 */
export function qfReflectCommentCreated(
  commentId: string,
  postId: string,
): void {
  const comment_id = reflectId(commentId);
  const reflection_id = reflectId(postId);
  if (!comment_id || !reflection_id) return;
  if (!firstTime('comment', comment_id)) return;
  qfAction('user_reflection_comment_created', {
    comment_id,
    reflection_id,
    is_reply: false,
  });
}

/**
 * A reflection QuranReflect accepted, written in Bayaan on one verse; sent
 * once per reflection.
 * `ranges` is Tadabbur's form for one verse, `2:255`; the length counts
 * characters (code points) as Tadabbur's `mb_strlen` does.
 */
export function qfReflectCreated(
  postId: string,
  verseKey: string,
  body: string,
  surface: QfReflectSurface,
): void {
  const reflection_id = reflectId(postId);
  if (!reflection_id || !firstTime('reflection', reflection_id)) return;
  qfAction('user_reflection_created', {
    reflection_id,
    visibility: 'public',
    origin: 'composer',
    ranges: verseKey,
    length_chars: [...body].length,
    surface,
  });
}
