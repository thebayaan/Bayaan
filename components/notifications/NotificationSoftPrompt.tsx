// @ai-generated
/**
 * The iOS notification card (Qariah, Sprint 48, S48.6, Task 16).
 *
 * After the first completed play, a small card at the bottom of the screen
 * asks before the system dialog: "Get a notice when a reciter you follow adds
 * a recitation", with "Allow" and "Not now". The rules are in
 * `services/notifications/softPrompt.ts`; this component only shows the card
 * and passes the answer.
 *
 * `components/QariahRootEffects.tsx` renders it. That is outside the theme
 * provider and the layout direction of the app, so the card reads the theme
 * from the store (`useTheme`) and sets the direction itself (`appDirection`).
 * A React Native `Modal`, not a gorhom sheet: the root effects are outside
 * `GestureHandlerRootView`.
 *
 * Android renders nothing: Android 13+ asks at the first launch.
 */
import React, {useCallback, useEffect, useMemo} from 'react';
import {Modal, Platform, Pressable, Text, View} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {moderateScale, ScaledSheet} from 'react-native-size-matters';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import type {Theme} from '@/utils/themeUtils';
import {appDirection} from '@/utils/rtl';
import {
  answerSoftPrompt,
  confirmSoftPromptShown,
  startSoftPrompt,
  useSoftPromptStore,
} from '@/services/notifications/softPrompt';

export function NotificationSoftPrompt(): React.JSX.Element | null {
  const visible = useSoftPromptStore(s => s.visible);
  const {theme} = useTheme();
  const {t} = useTranslation(['qariah']);
  const styles = useMemo(() => createStyles(theme), [theme]);

  // Once in a process; an unmount does not stop it (the root mounts once).
  useEffect(() => {
    startSoftPrompt();
  }, []);

  const onAllow = useCallback(() => {
    void answerSoftPrompt('allow');
  }, []);
  const onNotNow = useCallback(() => {
    void answerSoftPrompt('not_now');
  }, []);

  if (Platform.OS !== 'ios') return null;

  return (
    <Modal
      visible={visible}
      transparent
      animationType="fade"
      // The card counts as shown (and the prompted event goes out) only here.
      onShow={confirmSoftPromptShown}
      onRequestClose={onNotNow}
      testID="notification-soft-prompt">
      <View style={[styles.backdrop, {direction: appDirection}]}>
        <View style={styles.card}>
          <View style={styles.row}>
            <View style={styles.iconCircle}>
              <Feather
                name="bell"
                size={moderateScale(18)}
                color={theme.colors.text}
              />
            </View>
            <Text style={styles.body}>
              {t('qariah:notifications.softPrompt.body')}
            </Text>
          </View>
          <View style={styles.actions}>
            <Pressable
              testID="notification-soft-prompt-not-now"
              accessibilityRole="button"
              onPress={onNotNow}
              style={({pressed}) => [
                styles.secondaryButton,
                pressed && styles.pressed,
              ]}>
              <Text style={styles.secondaryText}>
                {t('qariah:common.notNow')}
              </Text>
            </Pressable>
            <Pressable
              testID="notification-soft-prompt-allow"
              accessibilityRole="button"
              onPress={onAllow}
              style={({pressed}) => [
                styles.primaryButton,
                pressed && styles.pressed,
              ]}>
              <Text style={styles.primaryText}>
                {t('qariah:notifications.softPrompt.allow')}
              </Text>
            </Pressable>
          </View>
        </View>
      </View>
    </Modal>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    backdrop: {
      flex: 1,
      justifyContent: 'flex-end',
      backgroundColor: 'rgba(0, 0, 0, 0.35)',
      paddingHorizontal: moderateScale(16),
      paddingBottom: moderateScale(40),
    },
    card: {
      backgroundColor: theme.colors.background,
      borderRadius: moderateScale(16),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.08).toString(),
      padding: moderateScale(16),
      shadowColor: '#000000',
      shadowOpacity: 0.15,
      shadowRadius: moderateScale(12),
      shadowOffset: {width: 0, height: moderateScale(4)},
    },
    row: {
      flexDirection: 'row',
      alignItems: 'center',
    },
    iconCircle: {
      width: moderateScale(36),
      height: moderateScale(36),
      borderRadius: moderateScale(18),
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.07).toString(),
      marginRight: moderateScale(12),
    },
    body: {
      flex: 1,
      textAlign: 'left',
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
      lineHeight: moderateScale(20),
    },
    actions: {
      flexDirection: 'row',
      justifyContent: 'flex-end',
      marginTop: moderateScale(14),
    },
    secondaryButton: {
      paddingVertical: moderateScale(9),
      paddingHorizontal: moderateScale(14),
      marginRight: moderateScale(8),
      borderRadius: moderateScale(10),
    },
    secondaryText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    primaryButton: {
      paddingVertical: moderateScale(9),
      paddingHorizontal: moderateScale(18),
      borderRadius: moderateScale(10),
      backgroundColor: theme.colors.text,
    },
    primaryText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    pressed: {
      opacity: 0.8,
    },
  });
