// @ai-generated
/**
 * Shared inset grouped result panel with sentence-case header, hairline
 * separators, and optional "See all N" footer row (search-guidelines §2.3 U5, §3.1).
 */
import React, {useMemo} from 'react';
import {
  Pressable,
  StyleProp,
  StyleSheet,
  Text,
  View,
  ViewStyle,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {
  GROUPED_CARD_RADIUS,
  GROUPED_HEADER_GAP,
  SETTINGS_ROW_INSET,
  groupedCardColor,
  groupedHeaderStyle,
  groupedSeparatorColor,
} from '@/components/settings/SettingsList';

export interface SearchResultGroupProps {
  title: string;
  children: React.ReactNode;
  seeAllLabel?: string;
  onSeeAll?: () => void;
  /** Left inset of the hairline separator (defaults to icon+gap width). */
  separatorInset?: number;
  style?: StyleProp<ViewStyle>;
}

export const SearchResultGroup: React.FC<SearchResultGroupProps> = ({
  title,
  children,
  seeAllLabel,
  onSeeAll,
  separatorInset,
  style,
}) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const items = React.Children.toArray(children).filter(Boolean);

  if (items.length === 0) return null;

  return (
    <View style={[styles.section, style]}>
      <Text style={styles.sectionLabel} accessibilityRole="header">
        {title}
      </Text>
      <View style={styles.card}>
        {items.map((child, i) => (
          <View key={i}>
            {i > 0 ? (
              <View
                style={[
                  styles.separator,
                  separatorInset !== undefined && {marginStart: separatorInset},
                ]}
              />
            ) : null}
            {child}
          </View>
        ))}
        {seeAllLabel && onSeeAll ? (
          <>
            <View
              style={[
                styles.separator,
                separatorInset !== undefined && {marginStart: separatorInset},
              ]}
            />
            <Pressable
              onPress={onSeeAll}
              accessibilityRole="button"
              style={styles.seeAllRow}>
              <Text style={styles.seeAllText}>{seeAllLabel}</Text>
            </Pressable>
          </>
        ) : null}
      </View>
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    section: {
      gap: GROUPED_HEADER_GAP,
    },
    sectionLabel: {
      ...groupedHeaderStyle(theme),
      marginStart: SETTINGS_ROW_INSET,
    },
    card: {
      borderRadius: GROUPED_CARD_RADIUS,
      borderCurve: 'continuous',
      overflow: 'hidden',
      backgroundColor: groupedCardColor(theme),
    },
    separator: {
      height: StyleSheet.hairlineWidth,
      marginStart: '70@ms',
      marginEnd: SETTINGS_ROW_INSET,
      backgroundColor: groupedSeparatorColor(theme),
    },
    seeAllRow: {
      flexDirection: 'row',
      alignItems: 'center',
      minHeight: '50@ms',
      paddingVertical: '9@ms',
      paddingHorizontal: SETTINGS_ROW_INSET,
    },
    seeAllText: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '13.5@ms',
      color: theme.colors.text,
    },
  });
