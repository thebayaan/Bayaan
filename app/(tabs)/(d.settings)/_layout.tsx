import {Stack} from 'expo-router';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {MaxWidthContainer} from '@/components/layout/MaxWidthContainer';

export default function SettingsLayout() {
  const {theme} = useTheme();

  return (
    <MaxWidthContainer>
      <Stack
      screenOptions={{
        headerShown: true,
        freezeOnBlur: true,
        headerTintColor: theme.colors.text,
        ...(USE_GLASS
          ? {
              headerTransparent: true,
              headerStyle: {backgroundColor: 'transparent'},
            }
          : {
              headerStyle: {backgroundColor: theme.colors.background},
            }),
        headerTitleStyle: {
          fontFamily: 'Manrope-SemiBold',
          color: theme.colors.text,
        },
        headerShadowVisible: false,
        headerBackButtonDisplayMode: 'minimal',
      }}>
      <Stack.Screen name="index" options={{headerShown: false}} />
      <Stack.Screen name="storage" options={{title: 'Storage'}} />
      <Stack.Screen name="about" options={{title: 'About Qariah'}} />
      <Stack.Screen name="credits" options={{title: 'Credits'}} />
      <Stack.Screen
        name="mushaf-settings"
        options={{title: 'Mushaf Settings'}}
      />
      <Stack.Screen
        name="default-reciter"
        options={{title: 'Default Reciter'}}
      />
      <Stack.Screen name="reciter-choice" options={{title: 'Reciter Choice'}} />
      <Stack.Screen
        name="translations"
        options={{title: 'Translations & Tafaseer'}}
      />
      <Stack.Screen name="reading-theme" options={{title: 'Reading Theme'}} />
      <Stack.Screen name="whats-new" options={{title: "What's New"}} />
      <Stack.Screen name="sign-in" options={{title: 'Sign in'}} />
      <Stack.Screen name="data" options={{title: 'Your Data'}} />
      </Stack>
    </MaxWidthContainer>
  );
}
