// @ai-generated
import React from 'react';
import {View} from 'react-native';
import {Image} from 'expo-image';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {ADHKAR_CATEGORY_IMAGES} from '@/constants/adhkarImages';

/**
 * An adhkar collection's artwork, as its card in Adhkar shows it (light and
 * dark versions). Collections without one get a quiet sun on the panel tint.
 */
export function AdhkarArt({
  superId,
  size,
  radius,
}: {
  superId: string;
  size: number;
  radius: number;
}) {
  const {theme} = useTheme();
  const set = ADHKAR_CATEGORY_IMAGES[superId];
  if (set) {
    return (
      <Image
        source={theme.isDarkMode ? set.dark : set.light}
        style={{width: size, height: size, borderRadius: radius}}
        contentFit="cover"
        accessibilityIgnoresInvertColors
      />
    );
  }
  return (
    <View
      style={{
        width: size,
        height: size,
        borderRadius: radius,
        borderCurve: 'continuous',
        backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
        alignItems: 'center',
        justifyContent: 'center',
      }}>
      <Feather name="sun" size={size * 0.4} color={theme.colors.text} />
    </View>
  );
}
