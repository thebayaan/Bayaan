// @ai-generated
/**
 * Says why an edit was not saved. An edit sets the whole new text, so one
 * whose answer was lost is safe to send again: the form stays as it is, and
 * the reader presses Save again.
 */
import i18n from '@/i18n';
import {writeMayHaveLanded} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {showToast} from '@/utils/toastUtils';

export function showEditFailure(error: unknown): void {
  if (writeMayHaveLanded(error)) {
    showToast(
      i18n.t('sheets:reflectionActions.saveUnconfirmed'),
      i18n.t('sheets:reflectionActions.saveMaybeDone'),
      'error',
    );
    return;
  }
  showReflectActionFailure(
    error,
    i18n.t('sheets:reflectionActions.saveFailed'),
  );
}
