// @ai-generated
/**
 * Shared horizontal scope pills ("All" + one pill per result group/kind)
 * (search-guidelines §2.3 U5, §3.1; RFC-024 §1 & §4).
 *
 * Selected pill uses text-colour fill; pills for kinds currently hidden by
 * an active attribute filter render dimmed.
 */
import React, {useMemo} from 'react';
import {Pressable, ScrollView, StyleProp, Text, ViewStyle} from 'react-native';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {localizeDigits} from '@/i18n/format';

export interface SearchScopePillItem<Id extends string = string> {
  id: Id;
  label: string;
  count?: number;
  /** Dimmed when an active attribute filter excludes this kind (RFC-024 §4). */
  dimmed?: boolean;
}

export interface SearchScopePillsProps<Id extends string = string> {
  items: readonly SearchScopePillItem<Id>[];
  selectedId: Id;
  onSelect: (id: Id) => void;
  style?: StyleProp<ViewStyle>;
  contentContainerStyle?: StyleProp<ViewStyle>;
}

export function SearchScopePills<Id extends string = string>({
  items,
  selectedId,
  onSelect,
  style,
  contentContainerStyle,
}: SearchScopePillsProps<Id>): React.ReactElement {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);

  return (
    <ScrollView
      horizontal
      showsHorizontalScrollIndicator={false}
      keyboardShouldPersistTaps="handled"
      accessibilityRole="tablist"
      style={style}
      contentContainerStyle={[styles.row, contentContainerStyle]}>
      {items.map(item => {
        const selected = item.id === selectedId;
        return (
          <Pressable
            key={item.id}
            onPress={() => onSelect(item.id)}
            accessibilityRole="tab"
            accessibilityState={{selected, disabled: item.dimmed}}
            style={[
              styles.pill,
              selected && styles.pillSelected,
              item.dimmed && !selected && styles.pillDimmed,
            ]}>
            <Text style={[styles.label, selected && styles.labelSelected]}>
              {item.label}
            </Text>
            {item.count !== undefined ? (
              <Text
                style={[
                  styles.label,
                  styles.count,
                  selected && styles.labelSelected,
                ]}>
                {localizeDigits(item.count)}
              </Text>
            ) : null}
          </Pressable>
        );
      })}
    </ScrollView>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '6@ms',
      paddingHorizontal: '16@ms',
    },
    pill: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '5@ms',
      paddingHorizontal: '12@ms',
      paddingVertical: '6@ms',
      borderRadius: '999@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
    },
    pillSelected: {
      backgroundColor: theme.colors.text,
    },
    pillDimmed: {
      opacity: 0.4,
    },
    label: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.text,
    },
    labelSelected: {
      color: theme.colors.background,
    },
    count: {
      fontFamily: theme.fonts?.medium ?? 'Manrope-Medium',
      opacity: 0.6,
    },
  });
