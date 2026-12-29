// @ai-generated
/**
 * Quran Foundation events for QuranReflect actions, with the names and
 * property formats of Tadabbur's catalog (tadabor_backend
 * `config/analytics.php`), so both apps' events read the same. Each is sent
 * only once QuranReflect confirmed the action (a press on Edit, when it
 * happens), through `qfAction` (the same consent checks as every other
 * event). QuranReflect IDs go out as digit strings; an ID that is not one
 * sends nothing, as the relay would refuse it.
 */
import type {
  MyReflection,
  ReflectionRange,
} from '@/services/reflections/reflectionInteractions';
import {qfAction} from './qfAction';
import type {QfReflectEditSurface, QfReflectSurface} from './qfEventCatalog';

const REFLECT_ID = /^[1-9]\d{0,19}$/;
/** The relay refuses an event with more ranges than this. */
const MAX_RANGES = 20;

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

/** The reader pressed Edit on one of their own reflections. */
export function qfReflectEditClicked(
  postId: string,
  surface: QfReflectEditSurface,
): void {
  const reflection_id = reflectId(postId);
  if (!reflection_id) return;
  qfAction('user_reflection_edit_clicked', {
    reflection_id,
    origin: 'composer',
    surface,
  });
}

/** `2:255`, or `2:255-2:257` for several verses. */
function rangeKey({surah, from, to}: ReflectionRange): string {
  return from === to ? `${surah}:${from}` : `${surah}:${from}-${surah}:${to}`;
}

/**
 * An edit of the reader's own reflection QuranReflect saved. Unlike a new
 * one, it may have been written elsewhere: for a group only, or on no verse
 * or several.
 */
export function qfReflectUpdated(
  reflection: Pick<MyReflection, 'id' | 'visibility' | 'ranges'>,
  surface: QfReflectEditSurface,
): void {
  const reflection_id = reflectId(reflection.id);
  if (!reflection_id) return;
  const {ranges} = reflection;
  qfAction('user_reflection_updated', {
    reflection_id,
    visibility: reflection.visibility === 'members' ? 'private' : 'public',
    ...(ranges.length > 0 && ranges.length <= MAX_RANGES
      ? {ranges: ranges.map(rangeKey).join(',')}
      : {}),
    surface,
  });
}
