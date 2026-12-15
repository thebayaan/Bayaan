// @ai-generated
/**
 * RFC-018 — what the inline reflection card and the popup's reflection rows
 * share: which links may open, the open link's spoken label, and the Lesson
 * chip.
 */
import React from 'react';
import {Text, View, type StyleProp, type ViewStyle} from 'react-native';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {latinLetterSpacing} from '@/utils/rtl';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import type {CommunityReflection} from '@/types/CommunityReflection';

/**
 * Only https links may reach Linking.openURL, from the card and the popup
 * alike: the URL comes from a provider, so this blocks http:, intent://,
 * javascript:, file: and the like.
 */
export function isWebReflectionUrl(url: string): boolean {
  return /^https:\/\//i.test(url);
}

/**
 * The translation key of the open link's spoken label (with `{{author}}`).
 * Both the `reader` and `sheets` namespaces define it.
 */
export function openReflectionLabelKey(
  reflection: CommunityReflection,
): 'communityReflections.openLessonLabel' | 'communityReflections.openLabel' {
  return reflection.type === 'lesson'
    ? 'communityReflections.openLessonLabel'
    : 'communityReflections.openLabel';
}

/** The "Lesson" chip on a lesson; `label` is the translated word. */
export function LessonChip({
  label,
  style,
}: {
  label: string;
  style?: StyleProp<ViewStyle>;
}) {
  const {theme} = useTheme();
  const styles = React.useMemo(() => createStyles(theme), [theme]);
  return (
    <View style={[styles.chip, style]}>
      <Text style={styles.text}>{label}</Text>
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    chip: {
      paddingHorizontal: moderateScale(7),
      paddingVertical: moderateScale(2),
      borderRadius: moderateScale(6),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    text: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
    },
  });
