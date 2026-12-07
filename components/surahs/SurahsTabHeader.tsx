// @ai-generated
import React from 'react';
import {Platform, Pressable, StyleSheet, Text, View} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useTranslation} from 'react-i18next';
import Color from 'color';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import {ProgressiveBlur} from '@/components/ProgressiveBlur';
import {GlassHeaderPill, HEADER_ITEM_SIZE} from '@/components/TintedHeader';
import {nativeMenusAvailable} from '@/components/native/nativeMenus';
import {
  ReciterViewMenu,
  type ReciterSortOption,
  type ReciterViewMode,
} from '@/components/reciter-profile/components/ReciterViewMenu';
import {CollectionSearchField} from '@/components/collection/CollectionScreenHeader';

/** The title row's height, under the status bar. */
export const SURAHS_HEADER_ROW_HEIGHT = moderateScale(52);
/** How far below the row the blur keeps fading out. */
const BLUR_FADE = moderateScale(28);

/**
 * The Surahs tab's top: the title on the same row as search and the
 * view/sort button, floating over the list. Content scrolling under it
 * blurs (no tint, no edge) instead of passing under a frosted bar. Search
 * swaps the row for the shared field with Cancel.
 */
export function SurahsTabHeader({
  searching,
  query,
  onQueryChange,
  onStartSearch,
  onCancelSearch,
  searchPlaceholder,
  viewMode,
  sortOption,
  onViewModeChange,
  onSortChange,
}: {
  searching: boolean;
  query: string;
  onQueryChange: (text: string) => void;
  onStartSearch: () => void;
  onCancelSearch: () => void;
  searchPlaceholder: string;
  viewMode: ReciterViewMode;
  sortOption: ReciterSortOption;
  onViewModeChange: (mode: ReciterViewMode) => void;
  onSortChange: (sort: ReciterSortOption) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation(['common', 'player']);
  const insets = useSafeAreaInsets();
  const rowTop = insets.top;

  const searchButton = (
    <Pressable
      onPress={onStartSearch}
      hitSlop={6}
      style={styles.iconButton}
      accessibilityRole="button"
      accessibilityLabel={t('common:actions.search')}>
      <Feather
        name="search"
        size={moderateScale(20)}
        color={theme.colors.text}
      />
    </Pressable>
  );

  const viewButton = nativeMenusAvailable ? (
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
      style={styles.iconButton}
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
  );

  const buttons = (
    <View style={styles.buttons}>
      {searchButton}
      {viewButton}
    </View>
  );

  return (
    <View
      style={[styles.root, {height: rowTop + SURAHS_HEADER_ROW_HEIGHT}]}
      pointerEvents="box-none">
      <ProgressiveBlur
        style={[
          styles.blur,
          {height: rowTop + SURAHS_HEADER_ROW_HEIGHT + BLUR_FADE},
        ]}
        startOffset={
          (rowTop + SURAHS_HEADER_ROW_HEIGHT * 0.6) /
          (rowTop + SURAHS_HEADER_ROW_HEIGHT + BLUR_FADE)
        }
      />
      <View style={[styles.row, {top: rowTop}]}>
        {searching ? (
          <CollectionSearchField
            value={query}
            onChangeText={onQueryChange}
            onCancel={onCancelSearch}
            placeholder={searchPlaceholder}
            style={styles.search}
          />
        ) : (
          <>
            <Text
              style={[
                styles.title,
                {color: theme.colors.text, fontFamily: theme.fonts.extraBold},
              ]}
              numberOfLines={1}
              accessibilityRole="header">
              {t('common:tabs.surahs')}
            </Text>
            {USE_GLASS ? (
              <GlassHeaderPill>{buttons}</GlassHeaderPill>
            ) : (
              <View
                style={[
                  styles.plainPill,
                  {
                    backgroundColor: Color(theme.colors.text)
                      .alpha(Platform.OS === 'ios' ? 0.07 : 0.06)
                      .string(),
                  },
                ]}>
                {buttons}
              </View>
            )}
          </>
        )}
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  root: {
    position: 'absolute',
    top: 0,
    left: 0,
    right: 0,
    zIndex: 10,
  },
  blur: {
    position: 'absolute',
    top: 0,
    left: 0,
    right: 0,
  },
  row: {
    position: 'absolute',
    left: 0,
    right: 0,
    height: SURAHS_HEADER_ROW_HEIGHT,
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingHorizontal: moderateScale(16),
    gap: moderateScale(12),
  },
  title: {
    flexShrink: 1,
    fontSize: moderateScale(30),
  },
  buttons: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(2),
  },
  // A full-height square per button, so a tap anywhere on its half of the
  // pill lands (the bare 20pt icon missed taps at its centre).
  iconButton: {
    width: moderateScale(34),
    height: HEADER_ITEM_SIZE,
    alignItems: 'center',
    justifyContent: 'center',
  },
  plainPill: {
    height: HEADER_ITEM_SIZE,
    borderRadius: HEADER_ITEM_SIZE / 2,
    paddingHorizontal: moderateScale(2),
    justifyContent: 'center',
  },
  search: {flex: 1},
});
