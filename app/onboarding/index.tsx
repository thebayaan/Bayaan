/**
 * Onboarding — Welcome screen.
 *
 * Qariah's mission pitch + Get Started button. Pure presentational.
 *
 * Sprint 5 pivot (2026-05-05): user-state sync (and the QF sign-in flow that
 * gated it) is deferred to a future sprint. The welcome screen now routes
 * directly to `/onboarding/done`, skipping the sign-in step entirely. The
 * sign-in screen file (`./sign-in.tsx`) and the auth services
 * (`services/auth/`) stay in place so the future sprint can re-enable the
 * flow with a single `router.push` change here. ADR-0003 + the user-state
 * options doc track the deferred work.
 */

import React from 'react';
import {Pressable, StyleSheet, Text, View} from 'react-native';
import {SafeAreaView} from 'react-native-safe-area-context';
import {useRouter} from 'expo-router';
import {moderateScale} from 'react-native-size-matters';
import {useTheme} from '@/hooks/useTheme';

export default function OnboardingWelcome() {
  const {theme} = useTheme();
  const router = useRouter();

  return (
    <SafeAreaView
      style={[styles.container, {backgroundColor: theme.colors.background}]}
      edges={['top', 'bottom']}>
      <View style={styles.content}>
        <Text style={[styles.eyebrow, {color: theme.colors.textSecondary}]}>
          Welcome to Qariah
        </Text>
        <Text style={[styles.title, {color: theme.colors.text}]}>
          Hear the Qurʾan in her voice.
        </Text>
        <Text style={[styles.body, {color: theme.colors.textSecondary}]}>
          The first Qurʾan app celebrating contemporary female reciters —
          bringing voices long unheard to a global audience.
        </Text>
      </View>
      <View style={styles.footer}>
        <Pressable
          onPress={() => router.push('/onboarding/done')}
          style={({pressed}) => [
            styles.cta,
            {backgroundColor: theme.colors.primary},
            pressed && styles.ctaPressed,
          ]}
          accessibilityRole="button"
          accessibilityLabel="Get started">
          <Text style={[styles.ctaText, {color: theme.colors.background}]}>
            Get started
          </Text>
        </Pressable>
      </View>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    justifyContent: 'space-between',
    paddingHorizontal: moderateScale(28),
  },
  content: {
    flex: 1,
    justifyContent: 'center',
    gap: moderateScale(16),
  },
  eyebrow: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-SemiBold',
    letterSpacing: 0.6,
    textTransform: 'uppercase',
  },
  title: {
    fontSize: moderateScale(34),
    fontFamily: 'Manrope-Bold',
    lineHeight: moderateScale(42),
  },
  body: {
    fontSize: moderateScale(16),
    fontFamily: 'Manrope-Regular',
    lineHeight: moderateScale(24),
    marginTop: moderateScale(8),
  },
  footer: {
    paddingBottom: moderateScale(12),
  },
  cta: {
    paddingVertical: moderateScale(16),
    borderRadius: moderateScale(14),
    alignItems: 'center',
  },
  ctaPressed: {
    opacity: 0.85,
  },
  ctaText: {
    fontSize: moderateScale(16),
    fontFamily: 'Manrope-SemiBold',
  },
});
