// @ai-generated
/**
 * Edits one of the reader's own comments, in place of the comments like the
 * report form. It starts with the comment exactly as QuranReflect has it. A
 * failed save keeps the text, and Save can be pressed again (editFailure).
 * The view that opens it keeps the draft too: when the session ends, the
 * sign-in card takes the form's place until the reader is back.
 */
import React, {useCallback, useEffect, useMemo, useRef, useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  Text,
  TextInput,
  View,
} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {
  MAX_COMMENT_LENGTH,
  reflectionInteractions,
  type ReflectionComment,
} from '@/services/reflections/reflectionInteractions';
import {sameAccountSince} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {showEditFailure} from './editFailure';

interface EditCommentFormProps {
  comment: ReflectionComment;
  /** What the reader had written before the form was replaced, if anything. */
  initialDraft: string | null;
  onDraftChange: (draft: string) => void;
  /** The saved comment, or null when it must be reloaded. */
  onSaved: (saved: ReflectionComment | null) => void;
  /** Leaves the form: once saved, or by Cancel. */
  onDone: () => void;
  onCancel: () => void;
  /** Whether it holds changes that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

export const EditCommentForm: React.FC<EditCommentFormProps> = ({
  comment,
  initialDraft,
  onDraftChange,
  onSaved,
  onDone,
  onCancel,
  onDirtyChange,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const [draft, setDraft] = useState(initialDraft ?? comment.body);
  const [saving, setSaving] = useState(false);
  // The save running: blocks a second press before `saving` renders.
  const inFlight = useRef<object | null>(null);
  // Leaving the form ends it for this view: its answer must not close
  // whatever opened since.
  useEffect(
    () => () => {
      inFlight.current = null;
    },
    [],
  );
  const restoring = useBayaanAuthStore(
    state => state.status === 'initializing',
  );
  const body = draft.trim();
  const dirty = body !== comment.body.trim();
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);
  const canSave =
    dirty &&
    body.length > 0 &&
    body.length <= MAX_COMMENT_LENGTH &&
    !saving &&
    !restoring;

  const save = useCallback(async () => {
    if (!canSave || inFlight.current) return;
    const request = {};
    inFlight.current = request;
    const sameAccount = sameAccountSince();
    setSaving(true);
    try {
      const saved = await reflectionInteractions.updateComment(
        comment.id,
        body,
      );
      if (!sameAccount()) return;
      // Saved is saved, even when the form was left meanwhile.
      onSaved(saved);
      if (inFlight.current === request) onDone();
    } catch (error) {
      if (sameAccount() && inFlight.current === request) showEditFailure(error);
    } finally {
      if (inFlight.current === request) {
        inFlight.current = null;
        setSaving(false);
      }
    }
  }, [body, canSave, comment.id, onDone, onSaved]);

  return (
    <View style={styles.container}>
      <Text style={styles.title}>
        {t('reflectionActions.editCommentTitle')}
      </Text>
      {/* No maxLength: it would cut a longer comment short. */}
      <TextInput
        style={styles.input}
        value={draft}
        onChangeText={text => {
          setDraft(text);
          onDraftChange(text);
        }}
        placeholder={t('reflectionActions.commentPlaceholder')}
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        textAlignVertical="top"
        editable={!saving}
      />
      <Pressable
        accessibilityRole="button"
        accessibilityState={{disabled: !canSave}}
        disabled={!canSave}
        onPress={save}
        style={({pressed}) => [
          styles.button,
          !canSave && styles.buttonDisabled,
          pressed && styles.pressed,
        ]}>
        {saving ? (
          <ActivityIndicator size="small" color={theme.colors.background} />
        ) : (
          <Text style={styles.buttonText}>{t('common:actions.save')}</Text>
        )}
      </Pressable>
      <Pressable
        accessibilityRole="button"
        disabled={saving}
        onPress={onCancel}
        hitSlop={moderateScale(8)}
        style={({pressed}) => [styles.cancel, pressed && styles.pressed]}>
        <Text style={styles.cancelText}>{t('common:actions.cancel')}</Text>
      </Pressable>
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      gap: verticalScale(12),
    },
    title: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    input: {
      minHeight: verticalScale(80),
      maxHeight: verticalScale(280),
      padding: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      fontSize: moderateScale(14),
      lineHeight: moderateScale(20),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
    button: {
      alignItems: 'center',
      paddingVertical: verticalScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: theme.colors.text,
    },
    buttonDisabled: {
      opacity: 0.35,
    },
    buttonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    cancel: {
      alignSelf: 'center',
      paddingVertical: verticalScale(6),
    },
    cancelText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    pressed: {
      opacity: 0.7,
    },
  });
