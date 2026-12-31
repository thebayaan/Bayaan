// @ai-generated
/** "Block this user": a confirm, then a block in the reader's own list. */
import {Alert} from 'react-native';
import i18n from '@/i18n';
import {
  blocksRead,
  MAX_BLOCKED_AUTHORS,
  useReflectionBlocksStore,
  type ReflectionAuthorRef,
} from '@/store/reflectionBlocksStore';
import {showToast} from '@/utils/toastUtils';

/** Asks first; resolves true when the author was blocked. */
export function confirmBlockAuthor(
  author: ReflectionAuthorRef,
): Promise<boolean> {
  return new Promise(resolve => {
    Alert.alert(
      i18n.t('sheets:reflectionActions.blockTitle', {name: author.name}),
      i18n.t('sheets:reflectionActions.blockMessage'),
      [
        {
          text: i18n.t('common:actions.cancel'),
          style: 'cancel',
          onPress: () => resolve(false),
        },
        {
          text: i18n.t('sheets:reflectionActions.blockConfirm'),
          style: 'destructive',
          onPress: async () => {
            if (!(await blocksRead())) {
              showToast(
                i18n.t('sheets:reflectionActions.blockFailed'),
                undefined,
                'error',
              );
              resolve(false);
              return;
            }
            if (!useReflectionBlocksStore.getState().block(author)) {
              Alert.alert(
                i18n.t('sheets:reflectionActions.blockListFullTitle'),
                i18n.t('sheets:reflectionActions.blockListFullMessage', {
                  max: MAX_BLOCKED_AUTHORS,
                }),
              );
              resolve(false);
              return;
            }
            showToast(
              i18n.t('sheets:reflectionActions.blocked', {name: author.name}),
            );
            resolve(true);
          },
        },
      ],
      {cancelable: true, onDismiss: () => resolve(false)},
    );
  });
}
