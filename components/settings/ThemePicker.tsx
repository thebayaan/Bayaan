import React, {useMemo, useCallback} from 'react';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {View, Text, Pressable} from 'react-native'; // @ai
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {ThemeMode, Theme} from '@/utils/themeUtils';
import Color from 'color';
import {SunIcon, MoonIcon, AutoThemeIcon} from '@/components/Icons';
import * as Haptics from 'expo-haptics';
// @ai-start
import {useTranslation} from 'react-i18next';
// @ai-end

// @ai-start
const THEME_OPTIONS: {
  mode: ThemeMode;
  icon: 'sun' | 'moon' | 'auto';
}[] = [
  {mode: 'light', icon: 'sun'},
  {mode: 'dark', icon: 'moon'},
  {mode: 'system', icon: 'auto'},
];
// @ai-end

const IconMap = {
  sun: SunIcon,
  moon: MoonIcon,
  auto: AutoThemeIcon,
};

// @ai-start
export const ThemePicker: React.FC = () => {
  const {theme, themeMode, setThemeMode} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation('settings');

  const handleSelect = useCallback(
    (mode: ThemeMode) => {
      if (mode === themeMode) return;
      Haptics.impactAsync(Haptics.ImpactFeedbackStyle.Light);
      // The store also tells the native side (see themeStore). Doing it here
      // as well pinned Light whenever System was picked.
      setThemeMode(mode);
      qfAction('theme_changed', {kind: 'app', theme: mode}); // @ai
    },
    [themeMode, setThemeMode],
  );

  return (
    <View style={styles.container}>
      {THEME_OPTIONS.map(option => {
        const isActive = themeMode === option.mode;
        const Icon = IconMap[option.icon];
        const iconColor = isActive
          ? theme.colors.text
          : Color(theme.colors.text).alpha(0.35).toString();

        return (
          <Pressable
            key={option.mode}
            style={({pressed}) => [
              styles.option,
              isActive && styles.optionActive,
              pressed && !isActive && styles.optionPressed,
            ]}
            onPress={() => handleSelect(option.mode)}>
            <Icon size={moderateScale(20)} color={iconColor} />
            <Text style={[styles.label, isActive && styles.labelActive]}>
              {t(`themePicker.${option.mode}`)}
            </Text>
          </Pressable>
        );
      })}
    </View>
  );
};
// @ai-end

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flexDirection: 'row',
      gap: moderateScale(8),
    },
    option: {
      flex: 1,
      alignItems: 'center',
      justifyContent: 'center',
      paddingVertical: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      gap: moderateScale(6),
    },
    optionActive: {
      backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
      borderColor: Color(theme.colors.text).alpha(0.15).toString(),
    },
    optionPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    label: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.35).toString(),
    },
    labelActive: {
      color: Color(theme.colors.text).alpha(0.85).toString(),
      fontFamily: 'Manrope-SemiBold',
    },
  });
