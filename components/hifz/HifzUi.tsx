// @ai-generated
import React from 'react';
import {Pressable, ScrollView, Text, View, type ViewStyle} from 'react-native';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

// Shared pieces of the hifz screens: a scrolling page, quiet cards, buttons
// and steppers. Neutral tints only: no red, nothing that scores the reader.

export function HifzPage({
  children,
}: {
  children: React.ReactNode;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  return (
    <ScrollView
      style={styles.page}
      contentContainerStyle={styles.pageContent}
      contentInsetAdjustmentBehavior="automatic">
      {children}
    </ScrollView>
  );
}

export function HifzCard({
  title,
  children,
  style,
}: {
  title?: string;
  children: React.ReactNode;
  style?: ViewStyle;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  return (
    <View style={[styles.card, style]}>
      {title ? (
        <Text style={styles.cardTitle} accessibilityRole="header">
          {title}
        </Text>
      ) : null}
      {children}
    </View>
  );
}

export function HifzButton({
  label,
  onPress,
  kind = 'primary',
  disabled,
}: {
  label: string;
  onPress: () => void;
  kind?: 'primary' | 'secondary';
  disabled?: boolean;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  const primary = kind === 'primary';
  return (
    <Pressable
      style={({pressed}) => [
        primary ? styles.primaryButton : styles.secondaryButton,
        (pressed || disabled) && styles.dimmed,
      ]}
      onPress={onPress}
      disabled={disabled}
      accessibilityRole="button"
      accessibilityState={{disabled: !!disabled}}>
      <Text
        style={primary ? styles.primaryButtonText : styles.secondaryButtonText}>
        {label}
      </Text>
    </Pressable>
  );
}

/** A tappable row with a label and an optional value at its end. */
export function HifzRow({
  label,
  value,
  onPress,
  selected,
}: {
  label: string;
  value?: string;
  onPress?: () => void;
  selected?: boolean;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  return (
    <Pressable
      style={({pressed}) => [styles.row, pressed && styles.dimmed]}
      onPress={onPress}
      disabled={!onPress}
      accessibilityRole={selected === undefined ? 'button' : 'checkbox'}
      accessibilityState={
        selected === undefined ? undefined : {checked: selected}
      }>
      <Text style={styles.rowLabel}>{label}</Text>
      {value !== undefined ? (
        <Text style={styles.rowValue}>{value}</Text>
      ) : null}
      {selected !== undefined ? (
        <Text style={[styles.rowValue, !selected && styles.hidden]}>✓</Text>
      ) : null}
    </Pressable>
  );
}

/** A number with − and + buttons. */
export function HifzStepper({
  label,
  value,
  display,
  onChange,
  min,
  max,
  step = 1,
  decreaseLabel,
  increaseLabel,
}: {
  label: string;
  value: number;
  display: string;
  onChange: (value: number) => void;
  min: number;
  max: number;
  step?: number;
  decreaseLabel: string;
  increaseLabel: string;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  return (
    <View style={styles.row}>
      <Text style={styles.rowLabel}>{label}</Text>
      <View style={styles.stepper}>
        <Pressable
          style={styles.stepButton}
          onPress={() => onChange(Math.max(min, value - step))}
          disabled={value <= min}
          accessibilityRole="button"
          accessibilityLabel={decreaseLabel}>
          <Text style={[styles.stepText, value <= min && styles.faint]}>−</Text>
        </Pressable>
        <Text
          style={styles.stepValue}
          accessibilityLabel={`${label} ${display}`}>
          {display}
        </Text>
        <Pressable
          style={styles.stepButton}
          onPress={() => onChange(Math.min(max, value + step))}
          disabled={value >= max}
          accessibilityRole="button"
          accessibilityLabel={increaseLabel}>
          <Text style={[styles.stepText, value >= max && styles.faint]}>+</Text>
        </Pressable>
      </View>
    </View>
  );
}

/** Small page chips that open a page. */
export function PageChips({
  pages,
  label,
  onOpen,
}: {
  pages: readonly number[];
  label: (page: number) => string;
  onOpen: (page: number) => void;
}): React.JSX.Element {
  const {theme} = useTheme();
  const styles = hifzStyles(theme);
  return (
    <View style={styles.chips}>
      {pages.map(page => (
        <Pressable
          key={page}
          style={({pressed}) => [styles.chip, pressed && styles.dimmed]}
          onPress={() => onOpen(page)}
          accessibilityRole="button">
          <Text style={styles.chipText}>{label(page)}</Text>
        </Pressable>
      ))}
    </View>
  );
}

export const hifzStyles = (theme: Theme) =>
  ScaledSheet.create({
    page: {flex: 1, backgroundColor: theme.colors.background},
    pageContent: {
      padding: moderateScale(16),
      paddingBottom: moderateScale(48),
      gap: moderateScale(14),
    },
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(14),
      padding: moderateScale(14),
      gap: moderateScale(10),
    },
    cardTitle: {
      fontSize: moderateScale(16),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
    },
    body: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      lineHeight: moderateScale(20),
    },
    strong: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    footnote: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      lineHeight: moderateScale(18),
      textAlign: 'center',
    },
    sectionTitle: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      textTransform: 'uppercase',
      marginTop: moderateScale(6),
    },
    primaryButton: {
      backgroundColor: theme.colors.text,
      paddingVertical: moderateScale(12),
      borderRadius: moderateScale(12),
      alignItems: 'center',
    },
    primaryButtonText: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    secondaryButton: {
      paddingVertical: moderateScale(10),
      alignItems: 'center',
    },
    secondaryButtonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingVertical: moderateScale(10),
      gap: moderateScale(10),
    },
    rowLabel: {
      flex: 1,
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
    },
    rowValue: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
    hidden: {opacity: 0},
    faint: {opacity: 0.3},
    dimmed: {opacity: 0.6},
    stepper: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(4),
    },
    stepButton: {
      width: moderateScale(34),
      height: moderateScale(34),
      borderRadius: moderateScale(17),
      alignItems: 'center',
      justifyContent: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    stepText: {
      fontSize: moderateScale(18),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    stepValue: {
      minWidth: moderateScale(44),
      textAlign: 'center',
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    chips: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: moderateScale(8),
    },
    chip: {
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(7),
      borderRadius: moderateScale(16),
      backgroundColor: Color(theme.colors.text).alpha(0.07).toString(),
    },
    chipSelected: {
      backgroundColor: theme.colors.text,
    },
    chipText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.text,
    },
    chipTextSelected: {
      color: theme.colors.background,
    },
  });
