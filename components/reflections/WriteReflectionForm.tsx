// @ai-generated
/**
 * "Write a reflection" on one ayah: posted publicly on QuranReflect as the
 * signed-in reader. QuranReflect detects the reflection's language itself
 * (its API takes none) and reviews every new reflection before it appears,
 * so the form ends with that notice instead of showing the post.
 *
 * It is sent through useGuardedWrite: a reflection whose outcome is unknown
 * locks, with "Send again" and "Edit anyway", or only the latter once its
 * outcome can no longer be told. While the session is still being restored,
 * the form waits. When another account signs in, the form shows that
 * account's own draft, or starts empty, and the answer to a post the
 * previous account sent is dropped.
 *
 * What the reader types is saved on the device (useReflectionDraft) until it
 * is posted or they discard it, so it is there again after the app was
 * killed. Leaving the form asks; the screen that shows it then discards the
 * draft (discardReflectionDraft).
 */
import React, {useEffect, useMemo, useState} from 'react';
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
import {formatNumber} from '@/i18n/format';
import {
  MAX_REFLECTION_LENGTH,
  MIN_REFLECTION_LENGTH,
  ReflectActionError,
  reflectionInteractions,
} from '@/services/reflections/reflectionInteractions';
import {
  showReflectActionFailure,
  type SignInReason,
} from '@/services/reflections/reflectSignIn';
import {useAccountSwitch} from '@/services/reflections/accountSwitch';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {QfReflectSurface} from '@/services/analytics/qf/qfEventCatalog';
import {qfReflectCreated} from '@/services/analytics/qf/qfReflectEvents';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {ReflectionSignInCard} from './ReflectionSignInCard';
import {useGuardedWrite} from './useGuardedWrite';
import {useReflectionDraft} from './useReflectionDraft';

interface WriteReflectionFormProps {
  /** The Hafs verse the reflection is about, e.g. "2:255". */
  verseKey: string;
  /** The verse as the reader sees it named. */
  label: string;
  /** Where the form is, for the Quran Foundation event. */
  surface: QfReflectSurface;
  onDone: () => void;
  /** Whether the form holds a draft that leaving would throw away. */
  onDirtyChange?: (dirty: boolean) => void;
}

export const WriteReflectionForm: React.FC<WriteReflectionFormProps> = ({
  verseKey,
  label,
  surface,
  onDone,
  onDirtyChange,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const status = useBayaanAuthStore(state => state.status);
  const signedIn = status === 'authenticated';
  const draft = useReflectionDraft(verseKey);
  const [signIn, setSignIn] = useState<SignInReason | null>(null);
  const write = useGuardedWrite<{id: string | null}>({
    scope: `reflection:${verseKey}`,
    messages: {
      title: t('reflectionActions.writeUnconfirmed'),
      maybeSent: t('reflectionActions.writeMaybeSent'),
      stillChecking: t('reflectionActions.writeStillChecking'),
      outcomeUnknown: t('reflectionActions.writeOutcomeUnknown'),
    },
    restored: draft.restored,
    // Unlocked: from now on a draft like any other.
    onEdit: draft.setText,
    send: (text, key) =>
      draft.post(key, () =>
        reflectionInteractions.createReflection(verseKey, text, key),
      ),
    onSent: (post, {text}) => {
      // Only once QuranReflect accepted the post, and only with its id.
      if (post.id) qfReflectCreated(post.id, verseKey, text, surface);
    },
    onFailed: error => {
      if (error instanceof ReflectActionError && error.needsSignIn) {
        setSignIn(error.code as SignInReason);
        return;
      }
      showReflectActionFailure(error, t('reflectionActions.writeFailed'));
    },
  });
  const {sending, unconfirmed} = write;
  const locked = unconfirmed !== null;
  const sent = write.phase === 'sent';
  useAccountSwitch(() => setSignIn(null));
  // The locked text is the one that was sent, whatever became of its draft.
  const shown = unconfirmed?.text ?? draft.text;
  const text = shown.trim();
  const length = text.length;
  const tooShort = length < MIN_REFLECTION_LENGTH;
  const canSend =
    !tooShort &&
    length <= MAX_REFLECTION_LENGTH &&
    !sending &&
    !unconfirmed?.final;
  const dirty = length > 0 && !sent;
  useEffect(() => {
    onDirtyChange?.(dirty);
  }, [dirty, onDirtyChange]);

  const signInMessages = useMemo(
    () => ({
      signed_out: t('reflectionActions.writeSignIn'),
      scope_required: t('reflectionActions.writeSignInAgain'),
    }),
    [t],
  );

  if (status === 'initializing') {
    return (
      <View style={styles.container}>
        <ActivityIndicator size="small" color={theme.colors.text} />
      </View>
    );
  }

  const reason: SignInReason | null = !signedIn ? 'signed_out' : signIn;
  if (reason) {
    return (
      <ReflectionSignInCard
        reason={reason}
        messages={signInMessages}
        onSignedIn={() => setSignIn(null)}
      />
    );
  }

  if (sent) {
    return (
      <View style={styles.container}>
        <Text style={styles.sent}>{t('reflectionActions.writeSent')}</Text>
        <Pressable
          accessibilityRole="button"
          onPress={onDone}
          style={({pressed}) => [styles.button, pressed && styles.pressed]}>
          <Text style={styles.buttonText}>{t('common:actions.done')}</Text>
        </Pressable>
      </View>
    );
  }

  return (
    <View style={styles.container}>
      <Text style={styles.title}>
        {t('reflectionActions.writeTitle', {verse: label})}
      </Text>
      <TextInput
        style={styles.input}
        value={shown}
        onChangeText={draft.setText}
        placeholder={t('reflectionActions.writePlaceholder')}
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        maxLength={MAX_REFLECTION_LENGTH}
        textAlignVertical="top"
        editable={!sending && !locked}
        autoFocus
      />
      <View style={styles.meta}>
        <Text style={styles.hint}>
          {tooShort ? t('reflectionActions.writeTooShort') : ''}
        </Text>
        <Text style={styles.hint}>
          {t('reflectionActions.characters', {
            current: formatNumber(length),
            max: formatNumber(MAX_REFLECTION_LENGTH),
          })}
        </Text>
      </View>
      <Text style={styles.notice}>{t('reflectionActions.writeNotice')}</Text>
      {unconfirmed && (
        <Text style={styles.notice} accessibilityLiveRegion="polite">
          {t(
            unconfirmed.final
              ? 'reflectionActions.writeOutcomeUnknown'
              : 'reflectionActions.writeMaybeSent',
          )}
        </Text>
      )}
      {!unconfirmed?.final && (
        <Pressable
          accessibilityRole="button"
          accessibilityState={{disabled: !canSend}}
          disabled={!canSend}
          onPress={() => (canSend ? write.send(text) : undefined)}
          style={({pressed}) => [
            styles.button,
            !canSend && styles.buttonDisabled,
            pressed && styles.pressed,
          ]}>
          {sending ? (
            <ActivityIndicator size="small" color={theme.colors.background} />
          ) : (
            <Text style={styles.buttonText}>
              {t(
                locked
                  ? 'reflectionActions.sendAgain'
                  : 'reflectionActions.post',
              )}
            </Text>
          )}
        </Pressable>
      )}
      {locked && (
        <Pressable
          accessibilityRole="button"
          disabled={sending}
          onPress={write.editAnyway}
          hitSlop={moderateScale(8)}
          style={({pressed}) => [styles.secondary, pressed && styles.pressed]}>
          <Text style={styles.secondaryText}>
            {t('reflectionActions.editAnyway')}
          </Text>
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
      minHeight: verticalScale(140),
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
    meta: {
      flexDirection: 'row',
      justifyContent: 'space-between',
    },
    hint: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    notice: {
      fontSize: moderateScale(12.5),
      lineHeight: moderateScale(18),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    sent: {
      fontSize: moderateScale(14),
      lineHeight: moderateScale(21),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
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
    pressed: {
      opacity: 0.7,
    },
    secondary: {
      alignSelf: 'center',
      paddingVertical: verticalScale(6),
    },
    secondaryText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
