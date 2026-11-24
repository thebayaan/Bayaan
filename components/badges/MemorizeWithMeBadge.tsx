// @ai-generated
// Qariah (#531, option B): the "Memorize with me" chip. It sits beside
// `FollowAlongBadge` and has the same two shapes: `default` (icon 9 + label 8)
// and `small` (an 18 pt circle, icon only). The icon is option A, "Recite
// aloud": a person with two sound waves (owner, 2026-10-27). Approved mock:
// planning/ux/531-memorize-with-me/decision.md.
import React from 'react';
import {View, Text, StyleSheet} from 'react-native';
import Svg, {Circle, Path} from 'react-native-svg';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';

interface MemorizeWithMeBadgeProps {
  size?: 'small' | 'default';
}

/** The "Recite aloud" icon, drawn as a Feather-style stroke icon. */
export function ReciteAloudIcon({color, size}: {color: string; size: number}) {
  return (
    <Svg
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke={color}
      strokeWidth={2}
      strokeLinecap="round"
      strokeLinejoin="round">
      <Circle cx="9" cy="7" r="4" />
      <Path d="M2 21v-2a4 4 0 0 1 4-4h6a4 4 0 0 1 4 4v2" />
      <Path d="M17 8a3 3 0 0 1 0 5" />
      <Path d="M19.5 5.5a7 7 0 0 1 0 10" />
    </Svg>
  );
}

export const MemorizeWithMeBadge: React.FC<MemorizeWithMeBadgeProps> =
  React.memo(({size = 'default'}) => {
    const {theme} = useTheme();
    const {t} = useTranslation('qariah');

    const backgroundColor = Color(theme.colors.text).alpha(0.06).toString();
    const iconColor = theme.colors.textSecondary;

    if (size === 'small') {
      return (
        <View
          testID="memorize-with-me-badge"
          accessibilityLabel={t('a11y.memorize')}
          style={[styles.smallContainer, {backgroundColor}]}>
          <ReciteAloudIcon color={iconColor} size={moderateScale(10)} />
        </View>
      );
    }

    return (
      <View
        testID="memorize-with-me-badge"
        style={[styles.container, {backgroundColor}]}>
        <ReciteAloudIcon color={iconColor} size={moderateScale(9)} />
        <Text
          numberOfLines={1}
          style={[
            styles.label,
            {
              color: theme.colors.textSecondary,
              fontFamily: theme.fonts.medium,
            },
          ]}>
          {t('badges.memorize')}
        </Text>
      </View>
    );
  });

MemorizeWithMeBadge.displayName = 'MemorizeWithMeBadge';

const styles = StyleSheet.create({
  container: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(3),
    paddingHorizontal: moderateScale(6),
    paddingVertical: moderateScale(2),
    borderRadius: moderateScale(6),
    alignSelf: 'flex-start',
    flexShrink: 1,
  },
  smallContainer: {
    width: moderateScale(18),
    height: moderateScale(18),
    borderRadius: moderateScale(9),
    justifyContent: 'center',
    alignItems: 'center',
  },
  label: {
    fontSize: moderateScale(8),
    lineHeight: moderateScale(12),
    flexShrink: 1,
  },
});
