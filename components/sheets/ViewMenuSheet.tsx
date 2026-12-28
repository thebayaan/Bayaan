// @ai-generated
/**
 * A view, sort and filter menu as a sheet, for where the native menu isn't
 * shown (Android). It takes the same entries and `onSelect` as `NativeMenu`,
 * so both platforms offer the same choices.
 */
import React from 'react';
import {View, Text, Pressable} from 'react-native';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import type {SheetProps} from 'react-native-actions-sheet';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import type {Theme} from '@/utils/themeUtils';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {hideSheet} from '@/components/sheets/sheetControl';
import {useSheetBottomPadding} from '@/components/sheets/useSheetBottomPadding';
import {isMenuGroup, type NativeMenuEntry} from '@/components/native/menuTypes';

export interface ViewMenuPayload {
  title: string;
  entries: NativeMenuEntry[];
  onSelect: (id: string) => void;
}

export const ViewMenuSheet = (props: SheetProps<'view-menu'>) => {
  const {theme} = useTheme();
  const bottomPadding = useSheetBottomPadding(moderateScale(40));
  const styles = createStyles(theme);
  const payload = props.payload;
  const groups = (payload?.entries ?? []).map(entry =>
    isMenuGroup(entry) ? entry : {id: entry.id, title: '', items: [entry]},
  );

  return (
    <ActionSheet
      id={props.sheetId}
      tabletPresentation="menu"
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      gestureEnabled={true}>
      <View style={[styles.container, {paddingBottom: bottomPadding}]}>
        <Text style={styles.title} accessibilityRole="header">
          {payload?.title}
        </Text>
        {groups.map(group => (
          <View key={group.id}>
            {group.title ? (
              <Text style={styles.groupTitle}>{group.title}</Text>
            ) : null}
            <View style={styles.card}>
              {group.items.map((item, i) => (
                <React.Fragment key={item.id}>
                  {i > 0 && <View style={styles.divider} />}
                  <Pressable
                    style={[styles.option, item.disabled && styles.disabled]}
                    disabled={item.disabled}
                    accessibilityRole="button"
                    accessibilityState={{selected: !!item.checked}}
                    onPress={async () => {
                      await hideSheet('view-menu');
                      payload?.onSelect(item.id);
                    }}>
                    <Text style={styles.optionText}>{item.title}</Text>
                    {item.checked ? (
                      <Feather
                        name="check"
                        size={moderateScale(18)}
                        color={theme.colors.text}
                      />
                    ) : null}
                  </Pressable>
                </React.Fragment>
              ))}
            </View>
          </View>
        ))}
      </View>
    </ActionSheet>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: moderateScale(20),
      borderTopRightRadius: moderateScale(20),
      paddingTop: moderateScale(8),
    },
    indicator: {
      backgroundColor: Color(theme.colors.text).alpha(0.3).toString(),
      width: moderateScale(40),
      height: 2.5,
    },
    container: {
      paddingHorizontal: moderateScale(20),
    },
    title: {
      fontSize: moderateScale(18),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.text,
      textAlign: 'center',
      marginTop: moderateScale(4),
      marginBottom: moderateScale(14),
    },
    groupTitle: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      textAlign: 'left',
      marginBottom: moderateScale(6),
      marginHorizontal: moderateScale(4),
    },
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      borderRadius: moderateScale(12),
      overflow: 'hidden',
      marginBottom: moderateScale(10),
    },
    divider: {
      height: 1,
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      marginHorizontal: moderateScale(14),
    },
    option: {
      flexDirection: 'row',
      alignItems: 'center',
      minHeight: moderateScale(42),
      paddingHorizontal: moderateScale(14),
      gap: moderateScale(10),
    },
    disabled: {opacity: 0.5},
    optionText: {
      flex: 1,
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'left',
    },
  });
