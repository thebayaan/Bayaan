// @ai-generated
/**
 * What the forms that edit one of the reader's own texts look like (a
 * comment, a reflection): its title, the text, Save and Cancel. The form
 * that uses it keeps the draft and saves it.
 *
 * Save needs a changed text of an allowed length. The box has no maxLength:
 * it would cut a text that is already longer short.
 */
import React, {useEffect, useMemo} from 'react';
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
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

interface TextEditFormProps {
  title: string;
  placeholder: string;
  /** The text as QuranReflect has it. */
  original: string;
  draft: string;
  onDraftChange: (draft: string) => void;
  minLength: number;
  maxLength: number;
  saving: boolean;
  /** Save waits, e.g. while the session is being restored. */
  disabled?: boolean;
  onSave: (text: string) => void;
  /** Without it there is no Cancel: the screen has its own way back. */
  onCancel?: () => void;
  /** Whether the draft has changes that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
  /** A tall box, for a longer text. */
  tall?: boolean;
  /** Between the text and Save. */
  children?: React.ReactNode;
}

export const TextEditForm: React.FC<TextEditFormProps> = ({
  title,
  placeholder,
  original,
  draft,
  onDraftChange,
  minLength,
  maxLength,
  saving,
  disabled = false,
  onSave,
  onCancel,
  onDirtyChange,
  tall = false,
  children,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('common');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const text = draft.trim();
  const dirty = text !== original.trim();
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);
  const canSave =
    dirty &&
    text.length >= minLength &&
    text.length <= maxLength &&
    !saving &&
    !disabled;

  return (
    <View style={styles.container}>
      <Text style={styles.title}>{title}</Text>
      <TextInput
        style={[styles.input, tall && styles.tall]}
        value={draft}
        onChangeText={onDraftChange}
        placeholder={placeholder}
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        textAlignVertical="top"
        editable={!saving}
      />
      {children}
      <Pressable
        accessibilityRole="button"
        accessibilityState={{disabled: !canSave}}
        disabled={!canSave}
        onPress={() => (canSave ? onSave(text) : undefined)}
        style={({pressed}) => [
          styles.button,
          !canSave && styles.buttonDisabled,
          pressed && styles.pressed,
        ]}>
        {saving ? (
          <ActivityIndicator size="small" color={theme.colors.background} />
        ) : (
          <Text style={styles.buttonText}>{t('actions.save')}</Text>
        )}
      </Pressable>
      {onCancel && (
        <Pressable
          accessibilityRole="button"
          disabled={saving}
          onPress={onCancel}
          hitSlop={moderateScale(8)}
          style={({pressed}) => [styles.cancel, pressed && styles.pressed]}>
          <Text style={styles.cancelText}>{t('actions.cancel')}</Text>
        </Pressable>
      )}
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
    tall: {
      minHeight: verticalScale(140),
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
