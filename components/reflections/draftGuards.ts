// @ai-generated
/**
 * Guards for what the reader wrote:
 *
 * - A post or comment whose outcome is unknown (no answer, the backend
 *   failed upstream, or the first attempt is still being checked) may
 *   already be on QuranReflect. The backend holds its Idempotency-Key: a
 *   resend with it replays the first result, says the attempt is still
 *   being checked (`in_progress`), or, once its outcome can no longer be
 *   told, says so (`outcome_unknown`) without ever writing again. Its text
 *   stays locked: "Send again" sends the same text with the same key, so it
 *   can never post twice; editing it asks first, since an edited text is a
 *   new post if the first one was saved.
 * - After `outcome_unknown`, sending the same key again can never tell
 *   more, so only checking (reloading the comments) or "Edit anyway" is
 *   offered; editing then starts a new key, even for the same text.
 * - Leaving a form with a draft asks before the draft is thrown away.
 */
import {Alert} from 'react-native';
import i18n from '@/i18n';
import {ReflectActionError} from '@/services/reflections/reflectionInteractions';

/**
 * Whether a failed post or comment may have been saved anyway: no answer
 * came back (`timeout`, `network`, an unreadable answer), the backend
 * failed upstream (5xx, such as QF_REFLECT_UPSTREAM_UNAVAILABLE), or the
 * first attempt with this Idempotency-Key is still running (`in_progress`)
 * or its outcome can no longer be told (`outcome_unknown`). Refusals (a bad
 * request, a missing scope, a rate limit, QuranReflect refusing the token)
 * are answered before anything is written.
 */
export function writeMayHaveLanded(error: unknown): boolean {
  if (!(error instanceof ReflectActionError)) return true;
  switch (error.code) {
    case 'timeout':
    case 'network':
    case 'in_progress':
    case 'outcome_unknown':
      return true;
    case 'unavailable':
      return error.status !== 401;
    default:
      return false;
  }
}

/** Whether the backend can no longer tell this write's outcome. */
export function writeOutcomeUnknown(error: unknown): boolean {
  return (
    error instanceof ReflectActionError && error.code === 'outcome_unknown'
  );
}

/**
 * Asks before unlocking an unconfirmed text for editing. `final`: its
 * outcome can no longer be told, so even the same text sent again is a new
 * post if the first one was saved.
 */
export function confirmEditUnconfirmed(
  onEdit: () => void,
  final = false,
): void {
  Alert.alert(
    i18n.t('sheets:reflectionActions.editUnconfirmedTitle'),
    i18n.t(
      final
        ? 'sheets:reflectionActions.editOutcomeUnknownMessage'
        : 'sheets:reflectionActions.editUnconfirmedMessage',
    ),
    [
      {text: i18n.t('common:actions.cancel'), style: 'cancel'},
      {
        text: i18n.t('common:actions.edit'),
        style: 'destructive',
        onPress: onEdit,
      },
    ],
    {cancelable: true},
  );
}

/** Asks before a draft is thrown away. */
export function confirmDiscardDraft(onDiscard: () => void): void {
  Alert.alert(
    i18n.t('sheets:reflectionActions.discardDraftTitle'),
    undefined,
    [
      {text: i18n.t('sheets:reflectionActions.keepEditing'), style: 'cancel'},
      {
        text: i18n.t('sheets:reflectionActions.discard'),
        style: 'destructive',
        onPress: onDiscard,
      },
    ],
    {cancelable: true},
  );
}
