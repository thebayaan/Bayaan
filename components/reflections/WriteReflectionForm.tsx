// @ai-generated
/**
 * "Write a reflection" on one ayah: posted publicly on QuranReflect as the
 * signed-in reader. QuranReflect detects the reflection's language itself
 * (its API takes none) and reviews every new reflection before it appears,
 * so the form ends with that notice instead of showing the post.
 *
 * A reflection is sent once per press, with an Idempotency-Key that stays
 * the same until the text changes or it went through. After a timeout it
 * may have been posted: the draft stays, the form says so, and posting it
 * again replays the first attempt instead of posting it twice. While the
 * session is still being restored, the form waits.
 */
import React, {useCallback, useMemo, useRef, useState} from 'react';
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
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import type {QfReflectSurface} from '@/services/analytics/qf/qfEventCatalog';
import {qfReflectCreated} from '@/services/analytics/qf/qfReflectEvents';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {showToast} from '@/utils/toastUtils';
import {ReflectionSignInCard} from './ReflectionSignInCard';
import {useIdempotencyKey} from './useIdempotencyKey';

interface WriteReflectionFormProps {
  /** The Hafs verse the reflection is about, e.g. "2:255". */
  verseKey: string;
  /** The verse as the reader sees it named. */
  label: string;
  /** Where the form is, for the Quran Foundation event. */
  surface: QfReflectSurface;
  onDone: () => void;
}

export const WriteReflectionForm: React.FC<WriteReflectionFormProps> = ({
  verseKey,
  label,
  surface,
  onDone,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const status = useBayaanAuthStore(state => state.status);
  const signedIn = status === 'authenticated';
  const [draft, setDraft] = useState('');
  const [sending, setSending] = useState(false);
  const [sent, setSent] = useState(false);
  const [signIn, setSignIn] = useState<SignInReason | null>(null);
  /** The text whose post timed out: it may be on QuranReflect already. */
  const [unconfirmed, setUnconfirmed] = useState<string | null>(null);
  // Blocks a second press before `sending` renders.
  const inFlight = useRef(false);
  const writeKey = useIdempotencyKey();
  const length = draft.trim().length;
  const tooShort = length < MIN_REFLECTION_LENGTH;
  const canSend = !tooShort && length <= MAX_REFLECTION_LENGTH && !sending;

  const signInMessages = useMemo(
    () => ({
      signed_out: t('reflectionActions.writeSignIn'),
      scope_required: t('reflectionActions.writeSignInAgain'),
    }),
    [t],
  );

  const send = useCallback(async () => {
    if (!canSend || inFlight.current) return;
    inFlight.current = true;
    setSending(true);
    const text = draft.trim();
    try {
      const post = await reflectionInteractions.createReflection(
        verseKey,
        text,
        writeKey.keyFor(text),
      );
      writeKey.posted();
      setUnconfirmed(null);
      setSent(true);
      // Only once QuranReflect accepted the post, and only with its id.
      if (post.id) qfReflectCreated(post.id, verseKey, text, surface);
    } catch (error) {
      if (error instanceof ReflectActionError && error.needsSignIn) {
        setSignIn(error.code as SignInReason);
      } else if (
        error instanceof ReflectActionError &&
        error.code === 'timeout'
      ) {
        // The draft and its key stay: posting it again is safe.
        setUnconfirmed(text);
        showToast(
          t('reflectionActions.writeUnconfirmed'),
          t('reflectionActions.writeMaybeSent'),
          'error',
        );
      } else {
        showReflectActionFailure(error, t('reflectionActions.writeFailed'));
      }
    } finally {
      inFlight.current = false;
      setSending(false);
    }
  }, [canSend, draft, surface, t, verseKey, writeKey]);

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
        value={draft}
        onChangeText={setDraft}
        placeholder={t('reflectionActions.writePlaceholder')}
        placeholderTextColor={theme.colors.textSecondary}
        multiline
        maxLength={MAX_REFLECTION_LENGTH}
        textAlignVertical="top"
        editable={!sending}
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
      {unconfirmed !== null && unconfirmed === draft.trim() && (
        <Text style={styles.notice} accessibilityLiveRegion="polite">
          {t('reflectionActions.writeMaybeSent')}
        </Text>
      )}
      <Pressable
        accessibilityRole="button"
        accessibilityState={{disabled: !canSend}}
        disabled={!canSend}
        onPress={send}
        style={({pressed}) => [
          styles.button,
          !canSend && styles.buttonDisabled,
          pressed && styles.pressed,
        ]}>
        {sending ? (
          <ActivityIndicator size="small" color={theme.colors.background} />
        ) : (
          <Text style={styles.buttonText}>{t('reflectionActions.post')}</Text>
        )}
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
  });
