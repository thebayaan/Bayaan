// @ai-generated
/**
 * Shared empty, idle, no-recents, and no-results state for every search
 * surface (search-guidelines §2.3 U3, §3.1).
 *
 * Uses the ghost-row inset panel language of `CollectionEmptyPanel` so every
 * search screen shares one calm visual language, and always pairs no-results
 * with a context-specific hint teaching what this field understands.
 */
import React, {useMemo} from 'react';
import {Pressable, StyleProp, Text, View, ViewStyle} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {
  PANEL_ART_GAP,
  PANEL_ART_RADIUS,
  PANEL_ART_SIZE,
  PANEL_MARGIN,
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
  PANEL_ROW_VERTICAL,
  usePanelColor,
} from '@/components/collection/CollectionPanel';

export interface SearchEmptyStateProps {
  /**
   * The typed query that found nothing. When provided (and `heading` is not
   * overridden), renders `Nothing matches “{query}”` (U3).
   */
  query?: string;
  /** Custom heading (used for idle / no-recents / filtered-out states). */
  heading?: string;
  /** Context-specific hint, e.g. "Try a surah, reciter or 2:255". */
  hint?: string;
  /** Optional action button (e.g. "Show all" or "Clear filters"). */
  action?: {label: string; onPress: () => void};
  /** Optional accent colour for the faint ghost thumbnails. */
  accentColor?: string;
  /** Number of faint ghost rows above the message (0–3). Defaults to 2. */
  ghostRows?: 0 | 1 | 2 | 3;
  /** Compact inline layout without outer panel margin (e.g. inside sheets). */
  compact?: boolean;
  style?: StyleProp<ViewStyle>;
}

export const SearchEmptyState: React.FC<SearchEmptyStateProps> = ({
  query,
  heading,
  hint,
  action,
  accentColor,
  ghostRows = 2,
  compact = false,
  style,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('common');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const panelColor = usePanelColor();

  const trimmed = query?.trim() ?? '';
  const resolvedHeading =
    heading ??
    (trimmed
      ? t('search.nothingMatches', {query: trimmed})
      : t('status.noResults'));

  const ghost = Color(theme.colors.text)
    .alpha(theme.isDarkMode ? 0.09 : 0.07)
    .string();
  const art = Color(accentColor ?? theme.colors.text)
    .alpha(accentColor ? (theme.isDarkMode ? 0.22 : 0.16) : 0.07)
    .string();
  const separator = Color(theme.colors.text).alpha(0.1).string();

  const rowCount = compact ? 0 : ghostRows;

  return (
    <View
      style={[
        styles.panel,
        compact ? styles.panelCompact : {backgroundColor: panelColor},
        style,
      ]}>
      {[0.9, 0.55, 0.3].slice(0, rowCount).map((opacity, i) => (
        <View
          key={i}
          style={[styles.ghostRow, {opacity}]}
          importantForAccessibility="no-hide-descendants"
          accessibilityElementsHidden>
          {i > 0 ? (
            <View style={[styles.separator, {backgroundColor: separator}]} />
          ) : null}
          <View style={[styles.ghostArt, {backgroundColor: art}]} />
          <View style={styles.ghostLines}>
            <View
              style={[styles.ghostLine, {width: '56%', backgroundColor: ghost}]}
            />
            <View
              style={[styles.ghostLine, {width: '34%', backgroundColor: ghost}]}
            />
          </View>
        </View>
      ))}
      <View
        style={[styles.message, rowCount === 0 && styles.messageStandalone]}>
        <Text style={styles.heading} accessibilityRole="header">
          {resolvedHeading}
        </Text>
        {hint ? <Text style={styles.hint}>{hint}</Text> : null}
        {action ? (
          <Pressable
            onPress={action.onPress}
            hitSlop={8}
            accessibilityRole="button"
            style={({pressed}) => [
              styles.actionButton,
              pressed && {opacity: 0.7},
            ]}>
            <Text style={styles.actionText}>{action.label}</Text>
          </Pressable>
        ) : null}
      </View>
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    panel: {
      marginHorizontal: PANEL_MARGIN,
      marginTop: '12@ms',
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      overflow: 'hidden',
      paddingBottom: '22@ms',
    },
    panelCompact: {
      marginHorizontal: 0,
      marginTop: '8@ms',
      paddingBottom: '12@ms',
      backgroundColor: 'transparent',
    },
    ghostRow: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: PANEL_ROW_VERTICAL,
      paddingHorizontal: PANEL_ROW_PADDING,
    },
    separator: {
      position: 'absolute',
      top: 0,
      start: PANEL_ROW_PADDING + PANEL_ART_SIZE + PANEL_ART_GAP,
      end: 0,
      height: 0.5,
    },
    ghostArt: {
      width: PANEL_ART_SIZE,
      height: PANEL_ART_SIZE,
      borderRadius: PANEL_ART_RADIUS,
      borderCurve: 'continuous',
      marginEnd: PANEL_ART_GAP,
    },
    ghostLines: {
      flex: 1,
      gap: '8@ms',
    },
    ghostLine: {
      height: '9@ms',
      borderRadius: '4.5@ms',
    },
    message: {
      alignItems: 'center',
      paddingHorizontal: '24@ms',
      paddingTop: '6@ms',
      gap: '6@ms',
    },
    messageStandalone: {
      paddingTop: '18@ms',
    },
    heading: {
      fontFamily: theme.fonts?.bold ?? 'Manrope-Bold',
      fontSize: '16@ms',
      color: theme.colors.text,
      textAlign: 'center',
    },
    hint: {
      fontFamily: theme.fonts?.regular ?? 'Manrope-Regular',
      fontSize: '13.5@ms',
      lineHeight: '19@ms',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    actionButton: {
      marginTop: '8@ms',
      paddingHorizontal: '16@ms',
      paddingVertical: '8@ms',
      borderRadius: '999@ms',
      backgroundColor: theme.colors.text,
    },
    actionText: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '13.5@ms',
      color: theme.colors.background,
    },
  });
