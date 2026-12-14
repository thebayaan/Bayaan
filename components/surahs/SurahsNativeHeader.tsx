// @ai-generated
import React from 'react';
import {Platform, Pressable, StyleSheet, View} from 'react-native';
import {Stack} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import type {
  ReciterSortOption,
  ReciterViewMode,
} from '@/components/reciter-profile/components/ReciterViewMenu';

const SORTS: ReciterSortOption[] = ['asc', 'desc', 'revelation'];

/**
 * The Surahs tab's header on phones: the app's regular stack header (the
 * same expo-router bar as the other screens) with no title, only the
 * search and view/sort buttons on the right. Nothing is drawn behind it:
 * on iOS 26 the system's scroll edge blur is turned off, so rows scroll
 * plainly under the bar (Osman, 2026-12-14). Search shows the shared field
 * at the top of the list on every platform.
 *
 * Android has no SF Symbol menus here, so it gets search and a Grid/List
 * toggle; sort stays as chips in the list.
 */
export function SurahsNativeHeader({
  onSearchPress,
  viewMode,
  sortOption,
  onViewModeChange,
  onSortChange,
}: {
  onSearchPress: () => void;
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
        scrollEdgeEffects: {top: 'hidden' as const},
      }
    : {
        headerTransparent: false,
        headerStyle: {backgroundColor: theme.colors.background},
      };

  const options = {
    headerShown: true,
    // No title (Osman, 2026-12-14): the tab bar already says Surahs.
    title: '',
    headerLargeTitle: false,
    headerLargeTitleShadowVisible: false,
    headerShadowVisible: false,
    headerBlurEffect: undefined,
    headerTintColor: theme.colors.text,
    ...barColors,
    ...(Platform.OS === 'android'
      ? {
          headerRight: () => (
            <View style={styles.androidButtons}>
              <Pressable
                onPress={onSearchPress}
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
          <Stack.Toolbar placement="right">
            <Stack.Toolbar.Button
              icon="magnifyingglass"
              accessibilityLabel={t('common:actions.search')}
              onPress={onSearchPress}
            />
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
