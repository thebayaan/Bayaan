// @ai-generated
import React from 'react';
import {Pressable} from 'react-native';
import {Stack, useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {BackIcon} from '@/components/ActionIcons';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useTheme} from '@/hooks/useTheme';
import {flipX} from '@/utils/rtl';
import {moderateScale} from '@/utils/scale';

/** The hifz coach: today's plan, its setup, the page map and the trainers. */
export default function HifzLayout(): React.JSX.Element {
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common']);
  const router = useRouter();
  return (
    <Stack
      screenOptions={{
        headerShown: true,
        headerTintColor: theme.colors.text,
        headerShadowVisible: false,
        headerBackButtonDisplayMode: 'minimal',
        ...(USE_GLASS
          ? {
              headerTransparent: true,
              headerStyle: {backgroundColor: 'transparent'},
            }
          : {headerStyle: {backgroundColor: theme.colors.background}}),
        contentStyle: {backgroundColor: theme.colors.background},
      }}>
      <Stack.Screen
        name="index"
        options={{
          title: t('hifz.title'),
          // The first screen of this stack gets no system back button, so
          // draw one, as the adhkar stack does.
          headerLeft: ({canGoBack}) =>
            canGoBack ? (
              <Pressable
                onPress={() => router.back()}
                hitSlop={8}
                accessibilityRole="button"
                accessibilityLabel={t('common:actions.back')}
                style={{padding: moderateScale(4)}}>
                <BackIcon
                  size={moderateScale(24)}
                  color={theme.colors.text}
                  style={flipX}
                />
              </Pressable>
            ) : null,
        }}
      />
      <Stack.Screen name="setup" options={{title: t('hifz.setup.title')}} />
      <Stack.Screen name="heatmap" options={{title: t('hifz.heatmap.title')}} />
      <Stack.Screen name="quiz" options={{title: t('hifz.quiz.title')}} />
      <Stack.Screen
        name="mutashabihat"
        options={{title: t('hifz.trainer.title')}}
      />
      <Stack.Screen name="history" options={{title: t('hifz.history.title')}} />
    </Stack>
  );
}
