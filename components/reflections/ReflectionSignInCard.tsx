// @ai-generated
/**
 * In place of comments or the reflection form when the reader is signed out
 * (`signed_out`) or their session lacks the QuranReflect scopes
 * (`scope_required`): a short reason and the Quran ID sign-in button.
 */
import React, {useCallback, useMemo, useState} from 'react';
import {Text, View} from 'react-native';
import Color from 'color';
import {SignInWithQuranIdButton} from '@/components/auth/quran-id/SignInWithQuranIdButton';
import {useTheme} from '@/hooks/useTheme';
import {
  signInWithQuranId,
  type SignInReason,
} from '@/services/reflections/reflectSignIn';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

interface ReflectionSignInCardProps {
  reason: SignInReason;
  /** The sentence for each reason, already translated. */
  messages: Record<SignInReason, string>;
  onSignedIn?: () => void;
}

export const ReflectionSignInCard: React.FC<ReflectionSignInCardProps> = ({
  reason,
  messages,
  onSignedIn,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const [busy, setBusy] = useState(false);

  const signIn = useCallback(async () => {
    setBusy(true);
    try {
      if (await signInWithQuranId()) onSignedIn?.();
    } finally {
      setBusy(false);
    }
  }, [onSignedIn]);

  return (
    <View style={styles.card}>
      <Text style={styles.message}>{messages[reason]}</Text>
      <SignInWithQuranIdButton size="md" onPress={signIn} loading={busy} />
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      gap: verticalScale(12),
      padding: moderateScale(14),
      borderRadius: moderateScale(14),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    message: {
      fontSize: moderateScale(13),
      lineHeight: moderateScale(19),
      fontFamily: 'Manrope-Regular',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
  });
