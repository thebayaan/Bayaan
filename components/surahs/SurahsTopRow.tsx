// @ai-generated
import React from 'react';
import {Pressable, StyleSheet, View} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {GlassView} from 'expo-glass-effect';
import {
  USE_GLASS,
  useGlassColorScheme,
  useGlassTint,
} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import {SearchField} from '@/components/search/SearchField';
import {nativeMenusAvailable} from '@/components/native/nativeMenus';
import {
  ReciterViewMenu,
  type ReciterSortOption,
  type ReciterViewMode,
} from '@/components/reciter-profile/components/ReciterViewMenu';
import {PANEL_MARGIN} from '@/components/collection/CollectionPanel';

const BUTTON_SIZE = moderateScale(44);

/**
 * The top of the Surahs tab: the shared 44pt search capsule ("Match the
 * capsule", Osman 2026-12-14) on the same row as the view/sort button, with
 * no title and no header bar behind it. It is the list's first row, so it
 * scrolls plainly under the clock. Focusing the field starts search; Cancel
 * appears while searching.
 */
export function SurahsTopRow({
  query,
  searching,
  onQueryChange,
  onSearchFocus,
  onSearchCancel,
  placeholder,
  viewMode,
  sortOption,
  onViewModeChange,
  onSortChange,
}: {
  query: string;
  searching: boolean;
  onQueryChange: (text: string) => void;
  onSearchFocus: () => void;
  onSearchCancel: () => void;
  placeholder: string;
  viewMode: ReciterViewMode;
  sortOption: ReciterSortOption;
  onViewModeChange: (mode: ReciterViewMode) => void;
  onSortChange: (sort: ReciterSortOption) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation('player');
  const glassScheme = useGlassColorScheme();
  const glassTint = useGlassTint();

  const icon = nativeMenusAvailable ? (
    <ReciterViewMenu
      viewMode={viewMode}
      sortOption={sortOption}
      onViewModeChange={onViewModeChange}
      onSortChange={onSortChange}
    />
  ) : (
    <Pressable
      onPress={() => onViewModeChange(viewMode === 'card' ? 'list' : 'card')}
      hitSlop={6}
      style={styles.buttonInner}
      accessibilityRole="button"
      accessibilityLabel={t(
        viewMode === 'card'
          ? 'reciterProfile.menu.list'
          : 'reciterProfile.menu.grid',
      )}>
      <Feather
        name={viewMode === 'card' ? 'list' : 'grid'}
        size={moderateScale(19)}
        color={theme.colors.text}
      />
    </Pressable>
  );

  return (
    <View style={styles.row}>
      <SearchField
        value={query}
        onChangeText={onQueryChange}
        onFocus={onSearchFocus}
        onCancel={searching ? onSearchCancel : undefined}
        autoFocus={false}
        placeholder={placeholder}
        style={styles.field}
      />
      {searching ? null : USE_GLASS ? (
        // A 44pt glass circle, the same height and glass as the capsule.
        <GlassView
          glassEffectStyle="regular"
          colorScheme={glassScheme}
          tintColor={glassTint}
          isInteractive
          style={[styles.button, styles.clearFill]}>
          {icon}
        </GlassView>
      ) : (
        <View
          style={[
            styles.button,
            styles.buttonInner,
            {backgroundColor: Color(theme.colors.text).alpha(0.07).string()},
          ]}>
          {icon}
        </View>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(10),
    paddingHorizontal: PANEL_MARGIN,
    paddingTop: moderateScale(8),
    paddingBottom: moderateScale(4),
  },
  field: {flex: 1},
  button: {
    width: BUTTON_SIZE,
    height: BUTTON_SIZE,
    borderRadius: BUTTON_SIZE / 2,
    alignItems: 'center',
    justifyContent: 'center',
  },
  buttonInner: {alignItems: 'center', justifyContent: 'center'},
  clearFill: {backgroundColor: 'transparent', overflow: 'hidden'},
});
