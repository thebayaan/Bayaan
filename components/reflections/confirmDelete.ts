// @ai-generated
/**
 * Asks, then deletes one of the reader's own comments or reflections on
 * QuranReflect. A delete whose answer was lost is sent once more:
 * QuranReflect then says whether it is gone. One that is already gone (e.g.
 * deleted on QuranReflect's website) counts as deleted.
 */
import {Alert} from 'react-native';
import i18n from '@/i18n';
import {
  currentAccount,
  sameAccountSince,
} from '@/services/reflections/accountSwitch';
import {
  ReflectActionError,
  writeMayHaveLanded,
} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';

interface DeleteRequest {
  title: string;
  message?: string;
  /** The toast's title when it could not be deleted. */
  failedTitle: string;
  send: () => Promise<void>;
  /**
   * It is gone, which holds for the next account too: `sameReader` is false
   * once another account signed in since.
   */
  onDeleted: (sameReader: boolean) => void;
}

export function confirmDelete({
  title,
  message,
  failedTitle,
  send,
  onDeleted,
}: DeleteRequest): void {
  Alert.alert(
    title,
    message,
    [
      {text: i18n.t('common:actions.cancel'), style: 'cancel'},
      {
        text: i18n.t('common:actions.delete'),
        style: 'destructive',
        onPress: () => {
          const sameAccount = sameAccountSince();
          send()
            .catch(async error => {
              // Its answer was lost: deleting again tells (`not_found`
              // when it was deleted). Not once the reader signed out:
              // that would only ask them to sign in.
              if (
                !writeMayHaveLanded(error) ||
                !sameAccount() ||
                currentAccount() === null
              ) {
                throw error;
              }
              try {
                await send();
              } catch (retryError) {
                throw retryError instanceof ReflectActionError &&
                  retryError.needsSignIn
                  ? error
                  : retryError;
              }
            })
            .then(
              () => onDeleted(sameAccount()),
              error => {
                if (
                  error instanceof ReflectActionError &&
                  error.code === 'not_found'
                ) {
                  onDeleted(sameAccount());
                  return;
                }
                if (!sameAccount()) return;
                showReflectActionFailure(error, failedTitle);
              },
            );
        },
      },
    ],
    {cancelable: true},
  );
}
