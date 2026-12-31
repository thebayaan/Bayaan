import React, {useState, useCallback, useRef, useMemo} from 'react'; // @ai
import {qfAction, qfAyahKey} from '@/services/analytics/qf/qfAction'; // @ai
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  StatusBar,
  Animated as RNAnimated,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {useLocalSearchParams} from 'expo-router'; // @ai
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useRouter} from 'expo-router';
import {useFocusEffect} from 'expo-router';
import {moderateScale} from '@/utils/scale';
import {Feather} from '@expo/vector-icons';
import {BackIcon} from '@/components/ActionIcons'; // @ai
import {ListRenderItem} from 'react-native';
import {getSurahById} from '@/services/dataService';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {useVerseAnnotationsStore} from '@/store/verseAnnotationsStore';
import {BookmarkItem} from '@/components/collection/BookmarkItem';
import {CollectionStickyHeader} from '@/components/collection/CollectionStickyHeader';
import {useCollectionNativeHeader} from '@/hooks/useCollectionNativeHeader';
import type {VerseBookmark} from '@/types/verse-annotations';
import {useQfSyncStore} from '@/store/qfSyncStore';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {getRewayahShortLabel} from '@/utils/rewayahLabels';
import {showToast} from '@/utils/toastUtils';
// @ai-start
import {useTranslation} from 'react-i18next';
import {CollectionEmptyState} from '@/components/collection/CollectionEmptyState'; // @ai
import i18n from '@/i18n';
import {getSurahDisplayName} from '@/i18n/format';
import {flipX} from '@/utils/rtl';
// @ai-start
import {describeSavedVerseNow} from '@/hooks/useSavedVerseDescription';
import {
  savedVerseRouteParams,
  savedVerseSubtitle,
} from '@/services/verse-annotations/unitAnnotations';
import {useNativeOptionsMenu} from '@/components/sheets/options/OptionsMenu';
import {
  CollectionOptionsMenu,
  type CollectionOptionsPayload,
} from '@/components/sheets/options/collectionOptions';
import {useLibraryListBottomPadding} from '@/hooks/useBottomInset'; // @ai
import {useIsStackRoot} from '@/components/tablet/useIsStackRoot'; // @ai
import {showSheet} from '@/components/sheets/sheetControl'; // @ai
// @ai-start
import {
  CollectionHeaderActions,
  CollectionScreenHeader,
} from '@/components/collection/CollectionScreenHeader';
import {GRID_PADDING} from '@/components/collection/CollectionGridTile';
import {useCollectionViewPref} from '@/store/collectionViewStore';
import {
  SearchHeader,
  useHideHeaderWhileSearching,
} from '@/components/search/SearchHeader'; // @ai
import {SearchEmptyState} from '@/components/search/SearchEmptyState';
import {rankVerseItems} from '@/utils/search/filterList';
// @ai-end
// @ai-end

interface BookmarkData {
  bookmark: VerseBookmark;
  surahName: string;
}

// @ai-start
const BookmarksScreen = () => {
  const {theme} = useTheme();
  const listBottomPadding = useLibraryListBottomPadding(); // @ai
  const insets = useSafeAreaInsets();
  const router = useRouter();
  // The iPad sidebar opens this as the first screen of the Collection stack.
  // Back then has nothing to pop and used to switch to the Home tab, so the
  // arrow is left out there, as the system header does on iPadOS 26. @ai
  const isStackRoot = useIsStackRoot(); // @ai
  const {t} = useTranslation(['collection', 'common']);
  const nativeMenus = useNativeOptionsMenu(); // @ai

  const [bookmarks, setBookmarks] = useState<BookmarkData[]>([]);
  const [loading, setLoading] = useState(true);
  const scrollY = useRef(new RNAnimated.Value(0)).current;
  const loadRequestRef = useRef(0);
  const activeScopeKey = useQfSyncStore(
    state => state.activeAccountId ?? 'guest',
  );
  const dataRevision = useQfSyncStore(state => state.dataRevision);
  // Ignore taps while a bookmark is opening: a second tap during the rewayah
  // load would start a competing switch.
  const openingRef = useRef(false); // @ai

  // @ai-start
  const {sort} = useCollectionViewPref('bookmarks');
  // @ai A search typed on the Collection tab arrives as `q`.
  const {q: initialQuery} = useLocalSearchParams<{q?: string}>(); // @ai
  const [searching, setSearching] = useState(Boolean(initialQuery));
  const [query, setQuery] = useState(initialQuery ?? '');
  const visibleBookmarks = useMemo(() => {
    const list = [...bookmarks];
    if (sort === 'oldest') {
      list.sort((a, b) => a.bookmark.createdAt - b.bookmark.createdAt);
    } else if (sort === 'surah') {
      list.sort(
        (a, b) =>
          a.bookmark.surahNumber - b.bookmark.surahNumber ||
          a.bookmark.ayahNumber - b.bookmark.ayahNumber,
      );
    } else {
      list.sort((a, b) => b.bookmark.createdAt - a.bookmark.createdAt);
    }
    if (!searching || !query.trim()) return list;
    return rankVerseItems(list, query, {
      getSurahNumber: b => b.bookmark.surahNumber,
      getAyahNumber: b => b.bookmark.ayahNumber,
      getSurah: b => getSurahById(b.bookmark.surahNumber),
    });
  }, [bookmarks, sort, searching, query]);
  const surahCount = useMemo(
    () => new Set(bookmarks.map(b => b.bookmark.surahNumber)).size,
    [bookmarks],
  );
  const renderHeaderRight = useCallback(
    () =>
      searching ? null : (
        <CollectionHeaderActions
          screen="bookmarks"
          onSearch={() => setSearching(true)}
        />
      ),
    [searching],
  );

  useHideHeaderWhileSearching(searching); // @ai
  useCollectionNativeHeader({
    title: t('common:terms.bookmarks'),
    scrollY,
    hasContent: bookmarks.length > 0 && !loading,
    headerRight:
      // @ai: no empty glass pill while searching
      bookmarks.length > 0 && !searching ? renderHeaderRight : undefined,
  });
  // @ai-end

  const loadBookmarks = useCallback(async () => {
    const requestId = ++loadRequestRef.current;
    const requestDataRevision = dataRevision;
    try {
      // @ai `loading` starts true and is not raised again: coming back from
      // the mushaf refreshes the list in place instead of blanking it to
      // "Loading…" and losing the scroll position.
      const allBookmarks = await verseAnnotationService.getAllBookmarks();
      const enriched = allBookmarks.map(bookmark => {
        const surah = getSurahById(bookmark.surahNumber);
        return {
          bookmark,
          surahName: surah
            ? getSurahDisplayName(surah)
            : i18n.t('common:labels.surahNumber', {
                number: bookmark.surahNumber,
              }),
        };
      });
      if (
        requestId === loadRequestRef.current &&
        useQfSyncStore.getState().dataRevision === requestDataRevision &&
        (useQfSyncStore.getState().activeAccountId ?? 'guest') ===
          activeScopeKey
      ) {
        setBookmarks(enriched);
      }
    } catch (error) {
      console.error('Failed to load bookmarks:', error);
    } finally {
      if (requestId === loadRequestRef.current) setLoading(false);
    }
  }, [activeScopeKey, dataRevision]);

  useFocusEffect(
    useCallback(() => {
      openingRef.current = false; // @ai: ignores taps after one opened the reader
      loadBookmarks();
      return () => {
        loadRequestRef.current += 1;
      };
    }, [loadBookmarks]),
  );

  const handleRemoveBookmark = useCallback(
    async (bookmark: VerseBookmark) => {
      if (
        (useQfSyncStore.getState().activeAccountId ?? 'guest') !==
        activeScopeKey
      ) {
        return;
      }
      await verseAnnotationService.runInScope(async operation => {
        await operation.removeBookmark(bookmark.verseKey);
        // @ai-start
        qfAction('bookmark_removed', {ayah_key: qfAyahKey(bookmark.verseKey)});
        // @ai-end
        if (!operation.isCurrent()) return;
        useVerseAnnotationsStore.getState().removeBookmark(bookmark.verseKey);
        setBookmarks(prev => prev.filter(b => b.bookmark.id !== bookmark.id));
      });
    },
    [activeScopeKey],
  );

  // @ai-start
  const handleOpenBookmark = useCallback(
    (bookmark: VerseBookmark) => {
      if (openingRef.current) return;
      openingRef.current = true;
      qfAction('bookmark_opened', {ayah_key: qfAyahKey(bookmark.verseKey)});
      router.push({
        pathname: '/mushaf',
        params: savedVerseRouteParams(bookmark),
      });
    },
    [router],
  );
  // @ai-end

  // @ai-start
  const buildOptions = useCallback(
    (item: BookmarkData): CollectionOptionsPayload => ({
      title: item.surahName,
      // @ai: the ayah in the numbering of the rewayah it was saved in
      subtitle: savedVerseSubtitle(
        describeSavedVerseNow(item.bookmark),
        item.bookmark.ayahNumber,
        number => t('common:labels.ayahNumber', {number}),
      ),
      options: [
        {
          label: t('bookmarksScreen.removeBookmark'),
          icon: 'minus-circle',
          destructive: true,
          onPress: () => handleRemoveBookmark(item.bookmark),
        },
      ],
    }),
    [handleRemoveBookmark, t],
  );

  const handleOptionsPress = useCallback(
    (item: BookmarkData) => {
      showSheet('collection-options', {payload: buildOptions(item)});
    },
    [buildOptions],
  );
  // @ai-end

  // @ai-start
  // @ai: in search mode the field is the top row, not a list header
  const listHeader = searching ? undefined : (
    <CollectionScreenHeader
      category="bookmarks"
      preview={null}
      title={t('common:terms.bookmarks')}
      meta={t('collectionScreen.meta.inSurahs', {
        ayahs: t('common:counts.ayahs', {count: bookmarks.length}),
        surahs: t('common:counts.surahs', {count: surahCount}),
      })}
      actions={renderHeaderRight()}
    />
  );
  // @ai-end

  const renderItem: ListRenderItem<BookmarkData> = ({item}) => (
    <BookmarkItem
      surahName={item.surahName}
      ayahNumber={item.bookmark.ayahNumber}
      surahNumber={item.bookmark.surahNumber}
      verseKey={item.bookmark.verseKey}
      rewayahId={item.bookmark.rewayahId}
      onPress={() => handleOpenBookmark(item.bookmark)} // @ai
      onOptionsPress={() => handleOptionsPress(item)}
      optionsMenu={
        nativeMenus ? (
          <CollectionOptionsMenu
            payload={buildOptions(item)}
            layout="overlay"
          />
        ) : undefined
      }
    />
  );

  const getItemKey = (item: BookmarkData) => item.bookmark.id;

  if (loading) {
    return (
      <View
        style={[styles.container, {backgroundColor: theme.colors.background}]}>
        {!USE_GLASS && (
          <View style={[styles.emptyHeader, {paddingTop: insets.top}]}>
            {/* @ai-start */}
            {isStackRoot ? (
              <View style={styles.emptyHeaderBack} />
            ) : (
              <Pressable
                style={styles.emptyHeaderBack}
                onPress={() => router.back()}
                hitSlop={8}>
                <Feather
                  name="arrow-left"
                  size={moderateScale(22)}
                  color={theme.colors.text}
                  style={flipX}
                />
              </Pressable>
            )}
            {/* @ai-end */}
            <Text style={[styles.emptyHeaderTitle, {color: theme.colors.text}]}>
              {t('common:terms.bookmarks')}
            </Text>
            <View style={styles.emptyHeaderBack} />
          </View>
        )}
        <View style={styles.emptyContent}>
          <Text
            style={[styles.loadingText, {color: theme.colors.textSecondary}]}>
            {t('common:status.loading')}
          </Text>
        </View>
      </View>
    );
  }

  if (bookmarks.length === 0) {
    // @ai The empty screen keeps the full screen's frame.
    return (
      <CollectionEmptyState
        category="bookmarks"
        title={t('common:terms.bookmarks')}
        meta={t('collectionScreen.emptyState.bookmarks.meta')}
        heading={t('collectionScreen.emptyState.bookmarks.heading')}
        message={t('collectionScreen.emptyState.bookmarks.message')}
        showBack={!isStackRoot}
        link={{
          label: t('collectionScreen.emptyState.bookmarks.link'),
          onPress: () => router.push('/mushaf' as never),
        }}
      />
    );
  }

  return (
    <View
      style={[styles.container, {backgroundColor: theme.colors.background}]}>
      <StatusBar barStyle="default" />

      {/* Not at the stack root: nothing to go back to. @ai */}
      {!USE_GLASS &&
        !isStackRoot &&
        !searching && ( // @ai
          <RNAnimated.View
            style={[
              styles.fixedBackButton,
              {
                top: insets.top + moderateScale(10),
                opacity: scrollY.interpolate({
                  inputRange: [80, 120],
                  outputRange: [1, 0],
                  extrapolate: 'clamp',
                }),
              },
            ]}>
            <Pressable onPress={() => router.back()} hitSlop={8}>
              <BackIcon
                size={moderateScale(24)}
                color={theme.colors.text}
                style={flipX}
              />
            </Pressable>
          </RNAnimated.View>
        )}

      {/* @ai: search mode, the capsule replaces the header row */}
      {searching && (
        <SearchHeader
          value={query}
          onChangeText={setQuery}
          onCancel={() => {
            setSearching(false);
            setQuery('');
          }}
          placeholder={t('collectionScreen.search.placeholderIn', {
            name: t('common:terms.bookmarks'),
          })}
          resultLabel={
            query.trim()
              ? t('common:search.countOfTotal', {
                  shown: visibleBookmarks.length,
                  total: bookmarks.length,
                  name: t('common:terms.bookmarks').toLowerCase(),
                })
              : undefined
          }
          horizontalInset={GRID_PADDING}
        />
      )}
      <RNAnimated.FlatList
        data={visibleBookmarks} // @ai
        renderItem={renderItem}
        keyExtractor={getItemKey}
        ListHeaderComponent={listHeader} // @ai
        ListEmptyComponent={
          searching && query.trim() ? (
            <SearchEmptyState
              query={query}
              hint={t('collectionScreen.search.hintVerses')}
            />
          ) : undefined
        } // @ai
        keyboardShouldPersistTaps="handled" // @ai
        keyboardDismissMode="on-drag" // @ai
        contentContainerStyle={[
          styles.listContentContainer,
          {paddingBottom: listBottomPadding}, // @ai
        ]}
        onScroll={RNAnimated.event(
          [{nativeEvent: {contentOffset: {y: scrollY}}}],
          {useNativeDriver: true},
        )}
        scrollEventThrottle={16}
        showsVerticalScrollIndicator={false}
        contentInsetAdjustmentBehavior="automatic"
      />
      {!USE_GLASS &&
        !searching && ( // @ai
          <CollectionStickyHeader
            title={t('common:terms.bookmarks')}
            scrollY={scrollY}
          />
        )}
    </View>
  );
};
// @ai-end

export default BookmarksScreen;

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  headerContainer: {
    alignItems: 'center',
  },
  headerContent: {
    alignItems: 'center',
    paddingVertical: moderateScale(24),
  },
  heroIconContainer: {
    width: moderateScale(64),
    height: moderateScale(64),
    borderRadius: moderateScale(32),
    justifyContent: 'center',
    alignItems: 'center',
    marginBottom: moderateScale(12),
  },
  heroIconInner: {
    width: moderateScale(56),
    height: moderateScale(56),
    borderRadius: moderateScale(28),
    justifyContent: 'center',
    alignItems: 'center',
  },
  headerTitle: {
    fontSize: moderateScale(22),
    fontFamily: 'Manrope-Bold',
    marginBottom: moderateScale(4),
  },
  headerSubtitle: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-Regular',
  },
  listContentContainer: {
    flexGrow: 1,
  },
  fixedBackButton: {
    position: 'absolute',
    left: moderateScale(15),
    zIndex: 5,
    padding: moderateScale(8),
  },
  emptyHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    paddingBottom: moderateScale(12),
    paddingHorizontal: moderateScale(16),
  },
  emptyHeaderBack: {
    width: moderateScale(36),
    height: moderateScale(36),
    justifyContent: 'center',
    alignItems: 'center',
  },
  emptyHeaderTitle: {
    flex: 1,
    fontSize: moderateScale(17),
    fontFamily: 'Manrope-Bold',
    textAlign: 'center',
  },
  emptyContent: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    paddingHorizontal: moderateScale(32),
    paddingBottom: moderateScale(60),
  },
  emptyIcon: {
    marginBottom: moderateScale(16),
  },
  emptyTitle: {
    fontSize: moderateScale(17),
    fontFamily: 'Manrope-Bold',
    textAlign: 'center',
    marginBottom: moderateScale(8),
  },
  emptySubtitle: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Regular',
    textAlign: 'center',
    marginBottom: moderateScale(20),
  },
  loadingText: {
    fontSize: moderateScale(16),
    textAlign: 'center',
  },
});
