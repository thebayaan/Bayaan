// @ai-generated
import React from 'react';
import {
  Platform,
  StyleSheet,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {LinearGradient} from 'expo-linear-gradient';
import MaskedView from '@react-native-masked-view/masked-view';
import {BlurView} from 'expo-blur';
import Color from 'color';
import {VariableBlurView} from '@/modules/bayaan-variable-blur';
import {useTheme} from '@/hooks/useTheme';

/**
 * A blur that is strongest at the top and fades out toward the bottom, with
 * no tint and no edge, for content scrolling under a title row. iOS uses the
 * system's variable blur; a build without that native module gets a masked
 * blur, and Android a fade of the background colour.
 */
export function ProgressiveBlur({
  style,
  maxBlurRadius = 12,
  startOffset = 0.35,
}: {
  style?: StyleProp<ViewStyle>;
  maxBlurRadius?: number;
  startOffset?: number;
}) {
  const {theme} = useTheme();

  if (Platform.OS === 'ios' && VariableBlurView) {
    return (
      <VariableBlurView
        // A fresh native view on a theme change: the system effect resets
        // its filters and tint when the appearance flips.
        key={theme.isDarkMode ? 'dark' : 'light'}
        pointerEvents="none"
        style={style}
        maxBlurRadius={maxBlurRadius}
        startOffset={startOffset}
      />
    );
  }

  const background = theme.colors.background;
  const clear = Color(background).alpha(0).string();
  const stops = [0, startOffset, 1] as const;

  if (Platform.OS === 'ios') {
    return (
      <MaskedView
        pointerEvents="none"
        style={style}
        maskElement={
          <LinearGradient
            style={StyleSheet.absoluteFill}
            colors={['black', 'black', 'transparent']}
            locations={stops}
          />
        }>
        <BlurView
          style={StyleSheet.absoluteFill}
          intensity={30}
          tint={theme.isDarkMode ? 'dark' : 'light'}
        />
      </MaskedView>
    );
  }

  return (
    <View pointerEvents="none" style={style}>
      <LinearGradient
        style={StyleSheet.absoluteFill}
        colors={[background, Color(background).alpha(0.85).string(), clear]}
        locations={stops}
      />
    </View>
  );
}
