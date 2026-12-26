// @ai-generated
import React, {useMemo, useRef} from 'react';
import {Pressable, ScrollView, StyleProp, Text, ViewStyle} from 'react-native';
import {isRTL} from '@/utils/rtl';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet} from '@/utils/scale';
import {localizeDigits} from '@/i18n/format';
import type {Theme} from '@/utils/themeUtils';

export interface SearchScope<Id extends string = string> {
  id: Id;
  label: string;
  /** Shown after the label when above zero. */
  count?: number;
  /** Dimmed when an active filter excludes this kind. */
  dimmed?: boolean;
}

export type SearchScopePillItem<Id extends string = string> = SearchScope<Id>;

export type SearchScopePillsProps<Id extends string = string> =
  | {
      scopes: readonly SearchScope<Id>[];
      selected: Id;
      items?: undefined;
      selectedId?: undefined;
      onSelect: (id: Id) => void;
      style?: StyleProp<ViewStyle>;
      contentContainerStyle?: StyleProp<ViewStyle>;
    }
  | {
      items: readonly SearchScopePillItem<Id>[];
      selectedId: Id;
      scopes?: undefined;
      selected?: undefined;
      onSelect: (id: Id) => void;
      style?: StyleProp<ViewStyle>;
      contentContainerStyle?: StyleProp<ViewStyle>;
    };

/**
 * The scope pills under a search field: All plus one pill per kind of result,
 * the chosen one filled with the text colour. They run edge to edge and scroll
 * sideways, starting at the right in RTL.
 */
export function SearchScopePills<Id extends string = string>(
  props: SearchScopePillsProps<Id>,
): React.ReactElement {
  const {onSelect, style, contentContainerStyle} = props;
  const rawScopes = props.scopes ?? props.items;
  const selected = (props.scopes ? props.selected : props.selectedId) as Id;
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const scroller = useRef<React.ComponentRef<typeof ScrollView>>(null);
  // In Arabic the row starts at the right. The app lays Arabic out with a
  // `direction: 'rtl'` style, so offset 0 is still the left edge and the
  // row's start is its end; when the pills change width the old offset
  // cut off All. A row that fits fills the width so it hugs the right.
  const backToStart = () => {
    if (isRTL) scroller.current?.scrollToEnd({animated: false});
  };
  // Pills with nothing in them are left out when using `scopes` (All and the
  // chosen one stay); callers passing `items` control visibility directly.
  const shown = props.scopes
    ? rawScopes.filter(
        s => s.id === selected || s.count === undefined || s.count > 0,
      )
    : rawScopes;
  return (
    <ScrollView
      ref={scroller}
      onContentSizeChange={backToStart}
      horizontal
      showsHorizontalScrollIndicator={false}
      keyboardShouldPersistTaps="handled"
      accessibilityRole="tablist"
      style={[styles.scroller, style]}
      contentContainerStyle={[styles.row, contentContainerStyle]}>
      {shown.map(scope => {
        const on = scope.id === selected;
        return (
          <Pressable
            key={scope.id}
            onPress={() => onSelect(scope.id)}
            accessibilityRole="tab"
            accessibilityState={{selected: on, disabled: scope.dimmed}}
            style={[
              styles.pill,
              on && styles.pillOn,
              scope.dimmed && !on && styles.pillDimmed,
            ]}>
            <Text style={[styles.label, on && styles.labelOn]}>
              {scope.label}
            </Text>
            {scope.count ? (
              <Text style={[styles.label, on && styles.labelOn, styles.count]}>
                {localizeDigits(scope.count)}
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
    scroller: {flexGrow: 0},
    row: {
      flexGrow: 1,
      flexDirection: 'row',
      alignItems: 'center',
      gap: '8@ms',
      paddingHorizontal: '20@ms',
      paddingVertical: '8@ms',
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
    pillOn: {backgroundColor: theme.colors.text},
    pillDimmed: {opacity: 0.4},
    label: {
      fontFamily: theme.fonts?.semiBold ?? 'Manrope-SemiBold',
      fontSize: '12.5@ms',
      color: theme.colors.text,
    },
    labelOn: {color: theme.colors.background},
    count: {opacity: 0.55, fontFamily: theme.fonts?.bold ?? 'Manrope-Bold'},
  });
