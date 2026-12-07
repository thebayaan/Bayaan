// @ai-generated
import React, {useRef} from 'react';
import {Pressable, ScrollView, Text} from 'react-native';
import {isRTL} from '@/utils/rtl';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet} from '@/utils/scale';
import {localizeDigits} from '@/i18n/format';
import type {Theme} from '@/utils/themeUtils';

export interface SearchScope<Id extends string> {
  id: Id;
  label: string;
  /** Shown after the label when above zero. */
  count?: number;
}

/**
 * The scope pills under a search field, as in the Collection search: All
 * plus one pill per kind of result, the chosen one filled with the text
 * colour. They run edge to edge and scroll sideways.
 */
export function SearchScopePills<Id extends string>({
  scopes,
  selected,
  onSelect,
}: {
  scopes: readonly SearchScope<Id>[];
  selected: Id;
  onSelect: (id: Id) => void;
}) {
  const {theme} = useTheme();
  const styles = createStyles(theme);
  const scroller = useRef<React.ComponentRef<typeof ScrollView>>(null);
  // In Arabic the row starts at the right. The app lays Arabic out with a
  // `direction: 'rtl'` style, so offset 0 is still the left edge and the
  // row's start is its end; when the pills change width the old offset
  // cut off All. A row that fits fills the width so it hugs the right.
  const backToStart = () => {
    if (isRTL) scroller.current?.scrollToEnd({animated: false});
  };
  // Pills with nothing in them are left out (All and the chosen one stay).
  const shown = scopes.filter(
    s => s.id === selected || s.count === undefined || s.count > 0,
  );
  return (
    <ScrollView
      ref={scroller}
      onContentSizeChange={backToStart}
      horizontal
      showsHorizontalScrollIndicator={false}
      keyboardShouldPersistTaps="handled"
      style={styles.scroller}
      contentContainerStyle={styles.row}>
      {shown.map(scope => {
        const on = scope.id === selected;
        return (
          <Pressable
            key={scope.id}
            onPress={() => onSelect(scope.id)}
            accessibilityRole="button"
            accessibilityState={{selected: on}}
            style={[styles.pill, on && styles.pillOn]}>
            <Text style={[styles.label, on && styles.labelOn]}>
              {scope.label}
              {scope.count ? (
                <Text style={styles.count}>
                  {'  '}
                  {localizeDigits(scope.count)}
                </Text>
              ) : null}
            </Text>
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
      gap: '6@ms',
      paddingHorizontal: '16@ms',
    },
    pill: {
      paddingHorizontal: '12@ms',
      paddingVertical: '6@ms',
      borderRadius: '999@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
    },
    pillOn: {backgroundColor: theme.colors.text},
    label: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '12.5@ms',
      color: theme.colors.text,
    },
    labelOn: {color: theme.colors.background},
    count: {opacity: 0.55, fontFamily: theme.fonts.bold},
  });
