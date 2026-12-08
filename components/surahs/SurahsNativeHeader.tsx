// @ai-generated
import React from 'react';
import {Platform, Pressable, StyleSheet, View} from 'react-native';
import {Stack} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import {isRTL} from '@/utils/rtl';
import type {
  ReciterSortOption,
  ReciterViewMode,
} from '@/components/reciter-profile/components/ReciterViewMenu';

const SORTS: ReciterSortOption[] = ['asc', 'desc', 'revelation'];

/**
 * The Surahs tab's header on phones: the system navigation bar, nothing
 * drawn by us. A large "Surahs" title that shrinks as the list scrolls,
 * the native search field, and a native view/sort menu on the right. On
 * iOS 26 the bar is transparent and the system adds its own scroll edge;
 * elsewhere it is a plain bar in the theme's background colour.
 *
 * Android has no native header search or SF Symbol menus here, so it gets a
 * search button (the list shows the shared field) and a Grid/List toggle;
 * sort stays as chips in the list.
 */
export function SurahsNativeHeader({
  onQueryChange,
  onSearchFocus,
  onSearchCancel,
  onAndroidSearchPress,
  viewMode,
  sortOption,
  onViewModeChange,
  onSortChange,
}: {
  onQueryChange: (text: string) => void;
  onSearchFocus: () => void;
  onSearchCancel: () => void;
  onAndroidSearchPress: () => void;
  viewMode: ReciterViewMode;
  sortOption: ReciterSortOption;
  onViewModeChange: (mode: ReciterViewMode) => void;
  onSortChange: (sort: ReciterSortOption) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation(['common', 'player', 'reader']);

  const barColors = USE_GLASS
    ? {
        headerTransparent: true,
        headerStyle: {backgroundColor: 'transparent'},
      }
    : {
        headerTransparent: false,
        headerStyle: {backgroundColor: theme.colors.background},
      };

  const options = {
    headerShown: true,
    title: t('common:tabs.surahs'),
    // The native bar doesn't follow the app's RTL direction, so in Arabic a
    // large title sat on the left with its letters unjoined. Arabic keeps
    // the standard centred title in the system font instead.
    headerLargeTitle: Platform.OS === 'ios' && !isRTL,
    headerLargeTitleShadowVisible: false,
    headerShadowVisible: false,
    headerBlurEffect: undefined,
    headerTintColor: theme.colors.text,
    headerTitleStyle: isRTL
      ? {color: theme.colors.text}
      : {color: theme.colors.text, fontFamily: theme.fonts.bold},
    headerLargeTitleStyle: {
      color: theme.colors.text,
      fontFamily: theme.fonts.extraBold,
    },
    ...barColors,
    ...(Platform.OS === 'android'
      ? {
          headerRight: () => (
            <View style={styles.androidButtons}>
              <Pressable
                onPress={onAndroidSearchPress}
                hitSlop={8}
                style={styles.androidButton}
                accessibilityRole="button"
                accessibilityLabel={t('common:actions.search')}>
                <Feather
                  name="search"
                  size={moderateScale(20)}
                  color={theme.colors.text}
                />
              </Pressable>
              <Pressable
                onPress={() =>
                  onViewModeChange(viewMode === 'card' ? 'list' : 'card')
                }
                hitSlop={8}
                style={styles.androidButton}
                accessibilityRole="button"
                accessibilityLabel={t(
                  viewMode === 'card'
                    ? 'player:reciterProfile.menu.list'
                    : 'player:reciterProfile.menu.grid',
                )}>
                <Feather
                  name={viewMode === 'card' ? 'list' : 'grid'}
                  size={moderateScale(20)}
                  color={theme.colors.text}
                />
              </Pressable>
            </View>
          ),
        }
      : null),
  };

  return (
    <>
      <Stack.Screen options={options} />
      {Platform.OS === 'ios' && (
        <>
          <Stack.SearchBar
            placeholder={t('reader:mushaf.searchSurahs')}
            onChangeText={event => onQueryChange(event.nativeEvent.text)}
            onFocus={onSearchFocus}
            onCancelButtonPress={onSearchCancel}
            hideWhenScrolling={false}
          />
          <Stack.Toolbar placement="right">
            <Stack.Toolbar.Menu
              icon="line.3.horizontal.decrease"
              accessibilityLabel={t('player:reciterProfile.menu.label')}>
              <Stack.Toolbar.Menu inline>
                <Stack.Toolbar.MenuAction
                  icon="square.grid.2x2"
                  isOn={viewMode === 'card'}
                  onPress={() => onViewModeChange('card')}>
                  {t('player:reciterProfile.menu.grid')}
                </Stack.Toolbar.MenuAction>
                <Stack.Toolbar.MenuAction
                  icon="list.bullet"
                  isOn={viewMode === 'list'}
                  onPress={() => onViewModeChange('list')}>
                  {t('player:reciterProfile.menu.list')}
                </Stack.Toolbar.MenuAction>
              </Stack.Toolbar.Menu>
              <Stack.Toolbar.Menu
                inline
                title={t('player:reciterProfile.menu.sortBy')}>
                {SORTS.map(sort => (
                  <Stack.Toolbar.MenuAction
                    key={sort}
                    isOn={sortOption === sort}
                    onPress={() => onSortChange(sort)}>
                    {t(`player:reciterProfile.menu.${sort}`)}
                  </Stack.Toolbar.MenuAction>
                ))}
              </Stack.Toolbar.Menu>
            </Stack.Toolbar.Menu>
          </Stack.Toolbar>
        </>
      )}
    </>
  );
}

const styles = StyleSheet.create({
  androidButtons: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(4),
  },
  androidButton: {
    width: moderateScale(40),
    height: moderateScale(40),
    alignItems: 'center',
    justifyContent: 'center',
  },
});
