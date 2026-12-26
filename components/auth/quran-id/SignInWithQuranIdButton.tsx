// @ai-generated
import React, {useState} from 'react';
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {useTranslation} from 'react-i18next';
import {useReducedMotion} from 'react-native-reanimated';
import {useTheme} from '@/hooks/useTheme';
import {QuranIdArt} from './QuranIdArtworkView';
import type {QuranIdArtKey} from './quranIdArt';
import {
  QURAN_ID_BUTTON_HEIGHT,
  QURAN_ID_DISABLED_OPACITY,
  QURAN_ID_FOCUS_RING,
  QURAN_ID_PRESSED_OVERLAY,
  QURAN_ID_PRESSED_SCALE,
  quranIdClearSpace,
  quranIdTapPadding,
  resolveQuranIdVariant,
  type QuranIdButtonSize,
  type QuranIdButtonVariant,
} from './quranIdTokens';

const ART: Record<QuranIdButtonVariant, QuranIdArtKey> = {
  green: 'buttonGreen',
  dark: 'buttonDark',
  white: 'buttonWhite',
  black: 'buttonBlack',
};

interface SignInWithQuranIdButtonProps {
  onPress: () => void | Promise<void>;
  /**
   * green: light surfaces and dark mode (the default). dark: light surfaces
   * where green competes. white: green, dark or busy surfaces. black:
   * monochrome only. The kit says never to put dark or black on a dark
   * surface, so in dark mode they fall back to green and white.
   */
  variant?: QuranIdButtonVariant;
  /** lg 48pt (default), md 40pt, sm 32pt. */
  size?: QuranIdButtonSize;
  disabled?: boolean;
  /** Dims and disables the button and shows a spinner beside the pill. */
  loading?: boolean;
  style?: StyleProp<ViewStyle>;
  testID?: string;
}

/**
 * The official "Sign in with Quran ID" button from the Quran Foundation
 * partner kit. The label is part of the artwork, so it is never set in an app
 * font, translated or restyled; only the press, disabled and loading states
 * are drawn around it. The button keeps the kit's clear space (half the pill
 * height) free on every side through its own margin, so callers should not
 * add spacing of their own around it.
 */
export const SignInWithQuranIdButton: React.FC<
  SignInWithQuranIdButtonProps
> = ({
  onPress,
  variant = 'green',
  size = 'lg',
  disabled = false,
  loading = false,
  style,
  testID = 'sign-in-with-quran-id',
}) => {
  const {t} = useTranslation('common');
  const {theme, isDarkMode} = useTheme();
  // Read once at app start, like the app's other reduced-motion checks; a
  // change in system settings applies after a restart.
  const reduceMotion = useReducedMotion();
  const [focused, setFocused] = useState(false);
  const height = QURAN_ID_BUTTON_HEIGHT[size];
  const art = ART[resolveQuranIdVariant(variant, isDarkMode)];
  const inactive = disabled || loading;
  // Keep the hit area at 44pt without growing the pill. The tap padding sits
  // inside the clear space, so the margin makes up only the rest of it.
  const padding = quranIdTapPadding(size);
  const clearSpace = quranIdClearSpace(size);
  const ringInset = -(QURAN_ID_FOCUS_RING.offset + QURAN_ID_FOCUS_RING.width);

  return (
    <Pressable
      testID={testID}
      onPress={onPress}
      onFocus={() => setFocused(true)}
      onBlur={() => setFocused(false)}
      disabled={inactive}
      accessibilityRole="button"
      // The artwork is English-only, so its accessible name is too, and an
      // Arabic screen reader should read it with an English voice.
      accessibilityLabel={t('quranId.signIn')}
      accessibilityLanguage="en"
      accessibilityState={{disabled: inactive, busy: loading}}
      style={[
        styles.target,
        {
          paddingVertical: padding,
          marginVertical: clearSpace - padding,
          marginHorizontal: clearSpace,
        },
        style,
      ]}>
      {({pressed}) => {
        const showPressed = pressed && !inactive;
        return (
          <View>
            <View
              testID={`${testID}-art`}
              style={[
                inactive && styles.inactive,
                showPressed &&
                  !reduceMotion && {
                    transform: [{scale: QURAN_ID_PRESSED_SCALE}],
                  },
              ]}>
              <QuranIdArt art={art} height={height} />
              {showPressed ? (
                <View
                  testID={`${testID}-pressed`}
                  pointerEvents="none"
                  style={[
                    StyleSheet.absoluteFill,
                    styles.pressedOverlay,
                    {borderRadius: height / 2},
                  ]}
                />
              ) : null}
            </View>
            {focused ? (
              <View
                testID={`${testID}-focus-ring`}
                pointerEvents="none"
                style={[
                  styles.focusRing,
                  {
                    top: ringInset,
                    bottom: ringInset,
                    left: ringInset,
                    right: ringInset,
                    borderRadius: height / 2 - ringInset,
                    borderColor: isDarkMode
                      ? QURAN_ID_FOCUS_RING.dark
                      : QURAN_ID_FOCUS_RING.light,
                  },
                ]}
              />
            ) : null}
            {loading ? (
              <ActivityIndicator
                testID={`${testID}-loading`}
                size="small"
                color={theme.colors.text}
                // Outside the pill's clear space, which nothing may enter.
                style={[styles.spinner, {marginLeft: clearSpace}]}
              />
            ) : null}
          </View>
        );
      }}
    </Pressable>
  );
};

const styles = StyleSheet.create({
  target: {
    alignSelf: 'center',
    alignItems: 'center',
    justifyContent: 'center',
  },
  inactive: {
    opacity: QURAN_ID_DISABLED_OPACITY,
  },
  pressedOverlay: {
    backgroundColor: QURAN_ID_PRESSED_OVERLAY,
  },
  focusRing: {
    position: 'absolute',
    borderWidth: QURAN_ID_FOCUS_RING.width,
  },
  spinner: {
    position: 'absolute',
    top: 0,
    bottom: 0,
    left: '100%',
  },
});
