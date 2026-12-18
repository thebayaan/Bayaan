// @ai-generated
import React from 'react';
import {Stack} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useTheme} from '@/hooks/useTheme';

/** The hifz coach: today's plan, its setup, the page map and the trainers. */
export default function HifzLayout(): React.JSX.Element {
  const {theme} = useTheme();
  const {t} = useTranslation('home');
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
      <Stack.Screen name="index" options={{title: t('hifz.title')}} />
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
