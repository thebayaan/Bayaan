// @ai-generated
import React, {
  useCallback,
  useDeferredValue,
  useMemo,
  useRef,
  useState,
} from 'react';
import {Pressable, StyleSheet, Text, View} from 'react-native';
import {
  FlashList,
  type FlashListRef,
  type ListRenderItemInfo,
} from '@shopify/flash-list';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {useSettings} from '@/hooks/useSettings';
import {useBottomInset} from '@/hooks/useBottomInset';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {moderateScale} from '@/utils/scale';
import {SURAHS, type Surah} from '@/data/surahData';
import {rankSurahs} from '@/utils/search/catalog';
import {buildSurahListItems, type SurahListItem} from '@/utils/surahListItems';
import {GRADIENT_COLORS} from '@/utils/gradientColors';
import {nativeMenusAvailable} from '@/components/native/nativeMenus';
import {SurahCard} from '@/components/cards/SurahCard';
import {SurahItem} from '@/components/SurahItem';
import {
  PANEL_MARGIN,
  PANEL_ROW_PADDING,
  PanelRow,
} from '@/components/collection/CollectionPanel';
import {
  GROUPED_HEADER_GAP,
  GROUPED_SECTION_GAP,
  groupedHeaderStyle,
} from '@/components/settings/SettingsList';
import {ContinueReadingCard} from './ContinueReadingCard';
import {SurahsTopRow} from './SurahsTopRow';

// Within this of the top counts as the top (focusing the field can nudge
// the list a little).
const TOP_SLOP = 60;

type SortOption = 'asc' | 'desc' | 'revelation';
const SORTS: SortOption[] = ['asc', 'desc', 'revelation'];

/**
 * The Surahs tab on phones (direction A, picked 2026-12-07): no header.
 * The shared search capsule and the view/sort button lead the list and
 * scroll plainly under the clock, then a Continue reading card
 * once something has been read, then
 * one Settings-style panel per juz. A tap opens the Mushaf; each row's play
 * button (and a long press) plays it. Grid view keeps the surah cards.
 */
export function SurahsPhoneView({
  onSurahPress,
  onSurahLongPress,
}: {
  onSurahPress: (surah: Surah) => void;
  onSurahLongPress?: (surah: Surah) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common', 'reader']);
  const bottomInset = useBottomInset();
  const insets = useSafeAreaInsets();

  const viewMode = useSettings(state => state.browseViewMode);
  const setViewMode = useSettings(state => state.setBrowseViewMode);
  const sortOption = useSettings(state => state.browseSortOption);
  const setSortOption = useSettings(state => state.setBrowseSortOption);

  const [searching, setSearching] = useState(false);
  // Each search gets a fresh field: a late change event from the native
  // input after Cancel used to put the old query back.
  const [searchSession, setSearchSession] = useState(0);
  const searchingRef = useRef(false);
  const [query, setQuery] = useState('');
  const deferredQuery = useDeferredValue(query);
  const isQuery = deferredQuery.trim().length > 0;
  // Search swaps the list's rows, so remember where the list was and go
  // back there on Cancel instead of staying where the last result was.
  const listRef = useRef<FlashListRef<SurahListItem>>(null);
  const scrollY = useRef(0);
  // The offset at rest at the very top (negative under an inset bar).
  const topOffset = useRef(Number.POSITIVE_INFINITY);
  const scrollBeforeSearch = useRef<number | null>(null);
  const startSearching = useCallback(() => {
    if (scrollBeforeSearch.current === null) {
      scrollBeforeSearch.current = scrollY.current;
    }
    searchingRef.current = true;
    setSearching(true);
  }, []);
  const changeQuery = useCallback((text: string) => {
    if (searchingRef.current) setQuery(text);
  }, []);
  const stopSearching = useCallback(() => {
    searchingRef.current = false;
    setSearching(false);
    setQuery('');
    setSearchSession(n => n + 1);
    const offset = scrollBeforeSearch.current;
    scrollBeforeSearch.current = null;
    // Started at the top: with anchoring off the list is already back at the
    // top. Restoring the raw offset there left the card half under the bar.
    if (offset !== null && offset > topOffset.current + TOP_SLOP) {
      // After Cancel's bar animation and the full list's render.
      setTimeout(
        () => listRef.current?.scrollToOffset({offset, animated: false}),
        400,
      );
    }
  }, []);

  const surahs = useMemo(() => {
    // A query ranks by relevance (the shared ranker, so "yaseen" and
    // "bqara" find their surahs); the sort applies to the full list.
    if (isQuery) return [...rankSurahs(deferredQuery)];
    const result = [...SURAHS];
    if (sortOption === 'desc') return result.sort((a, b) => b.id - a.id);
    if (sortOption === 'revelation')
      return result.sort((a, b) => a.revelation_order - b.revelation_order);
    return result;
  }, [isQuery, deferredQuery, sortOption]);

  const {items: data} = useMemo(
    () =>
      buildSurahListItems(surahs, {
        viewMode,
        numColumns: viewMode === 'card' ? 2 : 1,
        juzHeaders: !isQuery && (sortOption === 'asc' || sortOption === 'desc'),
      }),
    [surahs, viewMode, sortOption, isQuery],
  );

  // Where a row sits in its panel decides its corners.
  const panels = viewMode === 'list';
  const panelEdges = useMemo(() => {
    const edges = new Map<string, {first: boolean; last: boolean}>();
    if (!panels) return edges;
    data.forEach((item, i) => {
      if (item.type !== 'surah-row') return;
      edges.set(item.key, {
        first: i === 0 || data[i - 1].type !== 'surah-row',
        last: i === data.length - 1 || data[i + 1].type !== 'surah-row',
      });
    });
    return edges;
  }, [data, panels]);

  const juzLabel = useCallback(
    (juz: number) =>
      juz === 30 ? t('juz.amma') : t('common:labels.juzNumber', {number: juz}),
    [t],
  );

  const renderItem = useCallback(
    ({item}: ListRenderItemInfo<SurahListItem>) => {
      if (!item) return null;
      if (item.type === 'juz-header') {
        return (
          <Text
            style={[
              groupedHeaderStyle(theme),
              panels ? styles.panelHeader : styles.cardHeader,
            ]}
            accessibilityRole="header">
            {juzLabel(item.juz)}
          </Text>
        );
      }
      if (viewMode === 'card') {
        return (
          <View style={styles.cardRow}>
            {item.surahs.map(surah => (
              <SurahCard
                key={surah.id}
                id={surah.id}
                name={surah.name}
                translatedName={surah.translated_name_english}
                versesCount={surah.verses_count}
                revelationPlace={surah.revelation_place}
                color={GRADIENT_COLORS[surah.id % GRADIENT_COLORS.length]}
                onPress={() => onSurahPress(surah)}
                onLongPress={
                  onSurahLongPress ? () => onSurahLongPress(surah) : undefined
                }
                style={styles.card}
              />
            ))}
            {item.surahs.length === 1 && <View style={styles.card} />}
          </View>
        );
      }
      const edge = panelEdges.get(item.key);
      return (
        <PanelRow first={edge?.first ?? true} last={edge?.last ?? true}>
          <SurahItem
            pressAction="read"
            item={item.surahs[0]}
            onPress={onSurahPress}
            onLongPress={onSurahLongPress}
            onPlayPress={onSurahLongPress}
            panel
          />
        </PanelRow>
      );
    },
    [
      theme,
      panels,
      juzLabel,
      viewMode,
      panelEdges,
      onSurahPress,
      onSurahLongPress,
    ],
  );

  // Android has no native menu, so the sort choices stay as a row of chips.
  const sortChips = nativeMenusAvailable ? null : (
    <View style={styles.sortRow}>
      {SORTS.map(option => {
        const active = sortOption === option;
        return (
          <Pressable
            key={option}
            onPress={() => setSortOption(option)}
            accessibilityRole="button"
            accessibilityState={{selected: active}}
            style={[
              styles.sortChip,
              active && {
                backgroundColor: Color(theme.colors.text).alpha(0.1).string(),
              },
            ]}>
            <Text
              style={[
                styles.sortChipText,
                {
                  fontFamily: theme.fonts.semiBold,
                  color: active
                    ? theme.colors.text
                    : theme.colors.textSecondary,
                },
              ]}>
              {t(`sort.${option}`)}
            </Text>
          </Pressable>
        );
      })}
    </View>
  );

  // The search capsule and view/sort button lead the list (no header).
  const listHeader = (
    <View style={styles.listHeader}>
      <SurahsTopRow
        key={searchSession}
        query={query}
        searching={searching}
        onQueryChange={changeQuery}
        onSearchFocus={startSearching}
        onSearchCancel={stopSearching}
        placeholder={t('reader:mushaf.searchSurahs')}
        viewMode={viewMode}
        sortOption={sortOption}
        onViewModeChange={setViewMode}
        onSortChange={setSortOption}
      />
      {searching ? null : (
        <>
          <View style={styles.cardGap} />
          <ContinueReadingCard onLongPress={onSurahLongPress} />
          {sortChips}
        </>
      )}
      <View style={styles.headerGap} />
    </View>
  );

  const empty = isQuery ? (
    <View style={styles.empty}>
      <View
        style={[
          styles.emptyIcon,
          {backgroundColor: Color(theme.colors.text).alpha(0.06).string()},
        ]}>
        <Feather
          name="search"
          size={moderateScale(26)}
          color={Color(theme.colors.text).alpha(0.5).string()}
        />
      </View>
      <Text
        style={[
          styles.emptyTitle,
          {color: theme.colors.text, fontFamily: theme.fonts.extraBold},
        ]}
        accessibilityRole="header">
        {t('browse.noResultsTitle', {query: deferredQuery.trim()})}
      </Text>
      <Text
        style={[
          styles.emptyBody,
          {color: theme.colors.textSecondary, fontFamily: theme.fonts.medium},
        ]}>
        {t('browse.noResultsBody')}
      </Text>
    </View>
  ) : null;

  // iOS 26 insets the list for the status bar and tab bar itself;
  // elsewhere both are padded by hand.
  const contentStyle = {
    paddingTop: USE_GLASS ? 0 : insets.top,
    paddingBottom: USE_GLASS ? moderateScale(16) : bottomInset,
  };

  return (
    <View style={styles.container}>
      <FlashList
        ref={listRef}
        data={data}
        // Search swaps every row. FlashList's default anchoring kept the last
        // result (Ya-Sin, Juz 22) in place when the full list came back, so
        // Cancel from the top landed mid-list. Cancel restores the position
        // itself.
        maintainVisibleContentPosition={{disabled: true}}
        onScroll={event => {
          if (scrollBeforeSearch.current === null) {
            const y = event.nativeEvent.contentOffset.y;
            scrollY.current = y;
            if (y < topOffset.current) topOffset.current = y;
          }
        }}
        scrollEventThrottle={32}
        renderItem={renderItem}
        ListHeaderComponent={listHeader}
        ListEmptyComponent={empty}
        keyExtractor={(item, index) => item?.key ?? `missing-${index}`}
        // Guarded: FlashList once passed undefined while search swapped the data.
        getItemType={item => `${item?.type ?? 'none'}-${viewMode}`}
        keyboardShouldPersistTaps="handled"
        keyboardDismissMode="on-drag"
        showsVerticalScrollIndicator={false}
        contentContainerStyle={contentStyle}
        contentInsetAdjustmentBehavior={USE_GLASS ? 'automatic' : 'never'}
        drawDistance={moderateScale(300)}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {flex: 1},
  listHeader: {paddingTop: moderateScale(8)},
  cardGap: {height: moderateScale(8)},
  headerGap: {height: moderateScale(4)},
  panelHeader: {
    paddingHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
    paddingTop: GROUPED_SECTION_GAP,
    paddingBottom: GROUPED_HEADER_GAP,
  },
  cardHeader: {
    paddingHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
    paddingTop: GROUPED_SECTION_GAP,
    paddingBottom: GROUPED_HEADER_GAP + moderateScale(4),
  },
  cardRow: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    paddingHorizontal: PANEL_MARGIN,
    paddingBottom: moderateScale(12),
  },
  card: {width: '48%'},
  sortRow: {
    flexDirection: 'row',
    gap: moderateScale(8),
    paddingHorizontal: PANEL_MARGIN,
    paddingTop: moderateScale(12),
  },
  sortChip: {
    paddingHorizontal: moderateScale(12),
    paddingVertical: moderateScale(6),
    borderRadius: moderateScale(16),
  },
  sortChipText: {fontSize: moderateScale(12.5)},
  empty: {
    alignItems: 'center',
    paddingTop: moderateScale(70),
    paddingHorizontal: moderateScale(32),
    gap: moderateScale(8),
  },
  emptyIcon: {
    width: moderateScale(64),
    height: moderateScale(64),
    borderRadius: moderateScale(32),
    alignItems: 'center',
    justifyContent: 'center',
    marginBottom: moderateScale(6),
  },
  emptyTitle: {fontSize: moderateScale(17), textAlign: 'center'},
  emptyBody: {
    fontSize: moderateScale(13.5),
    textAlign: 'center',
    lineHeight: moderateScale(19),
  },
});
