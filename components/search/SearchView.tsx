import React, {useState, useEffect, useCallback, useRef, useMemo} from 'react'; // @ai
import {
  View,
  Text,
  Pressable,
  ScrollView,
  FlatList,
  Keyboard,
  Platform,
  Animated as RNAnimated,
  type ListRenderItemInfo,
} from 'react-native';
import {useRouter} from 'expo-router';
import {getAllReciters, getAllSurahs} from '@/services/dataService';
import {SURAHS, Surah} from '@/data/surahData';
import {Reciter} from '@/data/reciterData';
// @ai-start
import {
  createCatalogSearch,
  type CatalogSearchResult,
} from '@/utils/search/catalog';
import {SEARCH_DEBOUNCE_MS} from '@/utils/search/constants';
import {
  HAFS_SHOWN,
  parseQuranReference,
  type QuranReference,
} from '@/utils/search/references';
import {useRecentSearches} from '@/hooks/useRecentSearches';
import {SearchEmptyState} from '@/components/search/SearchEmptyState';
import {Feather} from '@expo/vector-icons';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
// @ai-end
import {ReciterItem} from '@/components/ReciterItem';
import {SurahItem} from '@/components/SurahItem';
import {ReciteToSearchRow} from '@/components/search/ReciteToSearchRow';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale} from '@/utils/scale';
import {LoadingIndicator} from '@/components/LoadingIndicator';
import {useSettings} from '@/hooks/useSettings';
import {useReciterStore} from '@/store/reciterStore';
import {useReciterSelection} from '@/hooks/useReciterSelection'; // @ai
import {resolveSurahPlaybackAction} from '@/utils/surahPlaybackChoice'; // @ai
import {StyleSheet} from 'react-native';
import Color from 'color';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {showSheet} from '@/components/sheets/sheetControl'; // @ai
import {ExploreView} from '@/components/search/ExploreView';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useResponsive} from '@/hooks/useResponsive'; // @ai
import {useHeaderHeight} from 'expo-router/react-navigation'; // @ai
import {USE_GLASS} from '@/hooks/useGlassProps'; // @ai
import {usePlayerActions} from '@/hooks/usePlayerActions'; // @ai
import {createTracksForReciter} from '@/utils/track'; // @ai
import {TabletSearchResults} from '@/components/search/TabletSearchResults'; // @ai
// @ai-start
import {SurahOptionsProvider} from '@/components/sheets/options/surahOptions';
import type {SurahOptionsBuilder} from '@/components/sheets/options/SurahOptionsContext';
// @ai-end
import {analyticsService} from '@/services/analytics/AnalyticsService';
import {useOpenQuranHit} from '@/hooks/useOpenQuranHit';
// @ai-start
import {latinLetterSpacing} from '@/utils/rtl';
import {useAdhkarRoot} from '@/hooks/useAdhkarStack'; // @ai
import {getSuperCategoryDisplayTitle} from '@/utils/adhkarUtils'; // @ai
import {useTranslation} from 'react-i18next';
// @ai-end
// @ai-start
import {
  isQuranQuery,
  mayBeRootQuery,
  prefetchQuranSearch,
  useQuranSearch,
} from '@/hooks/useQuranSearch';
import {
  isRootOutcome,
  QURAN_PAGE_SIZE,
  quranResultRows,
  showsOwnRows,
  type QuranResultRow,
} from '@/components/search/quran/quranResultRows';
import {
  QuranResultRowView,
  type QuranResultRowViewProps,
} from '@/components/search/quran/QuranResultRowView';
import {RecentVerseRow} from '@/components/search/quran/RecentVerseRow';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {swapKeyboardLayout} from '@/utils/search/keyboardLayout';
import {matchedPositions} from '@/utils/search/quranSearch';
import {rootQuery} from '@/utils/search/quranText';
import {
  createQfSearch,
  quranSearchFound,
} from '@/services/analytics/qf/qfSearch';
import {
  MAX_RECENT_SEARCHES,
  RECENT_SEARCHES_KEY,
  subscribeRecentSearches,
  type RecentSearchItem,
} from '@/components/search/recentSearchStore';
import {SearchResultsPhone} from '@/components/search/SearchResultsPhone';
import {dhikrTitle} from '@/utils/search/dhikrTitle'; // @ai
import {RecentSearchGrid} from '@/components/search/RecentSearchGrid';
import {openReciteToSearch, ReciteTile} from '@/components/search/SearchMosaic';
import {CollectionEmptyPanel} from '@/components/collection/CollectionEmptyState';
import {groupedHeaderStyle} from '@/components/settings/SettingsList';
import {
  PANEL_MARGIN,
  PANEL_ROW_PADDING,
} from '@/components/collection/CollectionPanel';
import {
  useAppWideSearch,
  type AdhkarHit,
  type UploadHit,
} from '@/hooks/useAppWideSearch';
import {parseVerseReference} from '@/utils/search/verseReference';
// @ai-end

// @ai-start

/** Drops verse items a later format could store differently. */
function isUsableRecent(item: unknown): item is RecentSearchItem {
  if (!item || typeof item !== 'object') return false;
  const candidate = item as Partial<RecentSearchItem>;
  if (candidate.type === 'adhkar') {
    return (
      typeof candidate.superId === 'string' &&
      typeof candidate.title === 'string'
    );
  }
  if (candidate.type === 'verse') {
    return (
      typeof candidate.verseKey === 'string' &&
      Array.isArray(candidate.positions)
    );
  }
  return candidate.type === 'surah' || candidate.type === 'reciter';
}

function recentId(item: RecentSearchItem): string | number {
  if (item.type === 'verse') return item.verseKey;
  if (item.type === 'adhkar') return `${item.superId}/${item.dhikrId ?? ''}`;
  return item.type === 'surah'
    ? (item.item as Surah).id
    : (item.item as Reciter).id;
}

type SearchResult = CatalogSearchResult;
type GoToListItem = {
  type: 'goto';
  key: string;
  ref: Exclude<QuranReference, {kind: 'surah'} | {kind: 'juz-list'}>;
};
// Go-to reference rows, then catalogue rows, then Quran results ("Ayahs").
type SearchListItem = GoToListItem | SearchResult | QuranResultRow;
const NO_CATALOGUE_RESULTS: SearchResult[] = [];

function isGoToItem(item: SearchListItem): item is GoToListItem {
  return item.type === 'goto';
}

function isCatalogResult(item: SearchListItem): item is SearchResult {
  return item.type === 'surah' || item.type === 'reciter';
}

function goToKey(ref: GoToListItem['ref'], index: number): string {
  switch (ref.kind) {
    case 'verse':
      return `goto-verse-${ref.surah}:${ref.ayah}-${index}`;
    case 'range':
      return `goto-range-${ref.startSurah}:${ref.startAyah}-${ref.endSurah}:${ref.endAyah}-${index}`;
    case 'page':
      return `goto-page-${ref.page}-${index}`;
    case 'juz':
      return `goto-juz-${ref.juz}-${index}`;
  }
}
// @ai-end

/**
 * The Quran query of a Latin query the catalogue cannot match: the same
 * keys on the Arabic layout, when they read as Arabic words ('' if not).
 */
function swappedQuranQuery(query: string, catalogueHits: number): string {
  if (catalogueHits > 0 || isQuranQuery(query)) return '';
  const swapped = swapKeyboardLayout(query);
  return swapped && isQuranQuery(swapped) ? swapped : '';
}
// @ai-end

interface SearchViewProps {
  onClose: () => void;
  visible: boolean;
  /** Query text driven by the native Stack.SearchBar */
  query: string;
  /** True when the native search bar is focused / active */
  isSearchActive: boolean;
  /** Skip the built-in safe-area top padding (when the parent already handles it) */
  skipTopInset?: boolean;
  // @ai-start
  /**
   * Dismisses the keyboard of a field this view does not own: the native
   * search bar on iOS 26, which Keyboard.dismiss() cannot reach.
   */
  onDismissKeyboard?: () => void;
  // @ai-end
  // @ai-start
  /** Replaces the query (a root suggestion opens `root:ر ح م`). */
  onQueryChange?: (query: string) => void;
  // @ai-end
}

// @ai-start
export function SearchView({
  onClose,
  visible,
  query,
  isSearchActive,
  skipTopInset,
  onDismissKeyboard, // @ai
  onQueryChange,
}: SearchViewProps) {
  const bottomInset = useBottomInset();
  const [debouncedQuery, setDebouncedQuery] = useState('');
  const [searchResults, setSearchResults] = useState<SearchResult[]>([]);
  // Quran Foundation search events (one per finished search). @ai
  const [qfSearch] = useState(() => createQfSearch('search_tab')); // @ai
  // The query `searchResults` were computed for.
  const [searchedQuery, setSearchedQuery] = useState('');
  const [loading, setLoading] = useState(true);
  const [searching, setSearching] = useState(false);
  const recentItemKey = useCallback(
    (item: RecentSearchItem) => `${item.type}:${recentId(item)}`,
    [],
  );
  const {
    recents: recentSearches,
    loaded: recentsLoaded,
    load: readRecents,
    addRecent: rememberSearch,
    clearRecents: clearRecentSearches,
  } = useRecentSearches<RecentSearchItem>('search:home', {
    getId: recentItemKey,
    isUsable: isUsableRecent,
    autoLoad: false,
  });
  const router = useRouter();
  const [catalogSearch, setCatalogSearch] = useState<ReturnType<
    typeof createCatalogSearch
  > | null>(null);

  // Fade animation — both views always mounted
  const browseOpacity = useRef(new RNAnimated.Value(1)).current;
  const searchOpacity = useRef(new RNAnimated.Value(0)).current;

  const {theme} = useTheme();
  const {t, i18n} = useTranslation(['home', 'common', 'reader']);
  const {askEveryTime, defaultReciterSelection} = useSettings();
  const defaultReciter = useReciterStore(state => state.defaultReciter);
  const {playWithReciter, playWithRandomReciter} = useReciterSelection();
  const {addToQueue} = usePlayerActions();
  const insets = useSafeAreaInsets();
  const [keyboardHeight, setKeyboardHeight] = useState(0);
  // Explore and the results fill the iPad pane, but recent searches and the
  // loading and empty states stay in the 720pt reading column
  // (ipad-standards §5.3).
  const {isTablet} = useResponsive();
  const listStyle = isTablet
    ? [styles.flexFill, styles.tabletColumn]
    : styles.flexFill;
  // On iPad the native search field floats in the navigation bar, so results
  // start below the whole bar instead of just the status bar.
  const headerHeight = useHeaderHeight();
  const topInset = isTablet && USE_GLASS ? headerHeight : insets.top;

  useEffect(() => {
    const showEvent =
      Platform.OS === 'ios' ? 'keyboardWillShow' : 'keyboardDidShow';
    const hideEvent =
      Platform.OS === 'ios' ? 'keyboardWillHide' : 'keyboardDidHide';
    const showSub = Keyboard.addListener(showEvent, e => {
      setKeyboardHeight(e.endCoordinates.height);
    });
    const hideSub = Keyboard.addListener(hideEvent, () => {
      setKeyboardHeight(0);
    });
    return () => {
      showSub.remove();
      hideSub.remove();
    };
  }, []);

  // Drive the mode transition from external state
  const isSearchMode = isSearchActive || query.length > 0;

  useEffect(() => {
    if (isSearchMode) {
      RNAnimated.parallel([
        RNAnimated.timing(browseOpacity, {
          toValue: 0,
          duration: 150,
          useNativeDriver: true,
        }),
        RNAnimated.timing(searchOpacity, {
          toValue: 1,
          duration: 200,
          delay: 50,
          useNativeDriver: true,
        }),
      ]).start();
    } else {
      RNAnimated.parallel([
        RNAnimated.timing(searchOpacity, {
          toValue: 0,
          duration: 150,
          useNativeDriver: true,
        }),
        RNAnimated.timing(browseOpacity, {
          toValue: 1,
          duration: 200,
          delay: 50,
          useNativeDriver: true,
        }),
      ]).start();
    }
  }, [isSearchMode, browseOpacity, searchOpacity]);

  // Reset when closed
  useEffect(() => {
    if (!visible) {
      browseOpacity.setValue(1);
      searchOpacity.setValue(0);
    }
  }, [visible, browseOpacity, searchOpacity]);

  // Debounce the incoming query
  useEffect(() => {
    const handler = setTimeout(() => {
      setDebouncedQuery(query);
    }, SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(handler);
  }, [query]);

  // The Quran text search runs beside the catalogue on the same debounced
  // query; a Latin query the catalogue cannot match runs on the Arabic
  // layout's letters. What a Quran query is comes from the search's outcome
  // (the data service parses it once, with its root list): a root query
  // ('root:ر ح م', or ر ح م) lists the root's words without the catalogue.
  const typedQuranQuery = isQuranQuery(debouncedQuery);
  // Set by the catalogue search, for the query it searched.
  const [swapped, setSwapped] = useState({from: '', query: ''});
  let quranQuery = debouncedQuery;
  if (!typedQuranQuery) {
    quranQuery = swapped.from === debouncedQuery ? swapped.query : '';
  }
  const quranState = useQuranSearch(quranQuery, {
    enabled: visible && quranQuery.length > 0,
  });
  // The rows on screen (the last outcome's while the next search runs) are
  // a root's: on iPad they keep the list.
  const rootRows = isRootOutcome(quranState);
  // The catalogue shows at once, except for a query whose answer may be a
  // root (ر ح م), which waits for it; a root answer hides it.
  const catalogueShown = showsOwnRows(
    quranState,
    mayBeRootQuery(debouncedQuery),
  );
  // Rows shown and the lemma chosen, both reset when the query changes.
  const [quranPaging, setQuranPaging] = useState({
    query: '',
    shown: QURAN_PAGE_SIZE,
    lemma: null as number | null,
  });
  const paging =
    quranPaging.query === quranQuery
      ? quranPaging
      : {query: quranQuery, shown: QURAN_PAGE_SIZE, lemma: null};
  const hafsNote = useMushafSettingsStore(s => s.rewayah) !== 'hafs';
  const quranRows = useMemo(
    () =>
      quranResultRows(quranState, {
        shown: paging.shown,
        selectedLemma: paging.lemma,
        hafsNote,
        query: quranQuery,
        includeEmpty: false,
      }),
    [quranState, paging.shown, paging.lemma, hafsNote, quranQuery],
  );
  const goToItems = useMemo<GoToListItem[]>(() => {
    if (!catalogueShown || !debouncedQuery.trim()) return [];
    const refs = parseQuranReference(debouncedQuery, {
      shown: HAFS_SHOWN,
      includeSurahNames: false,
      includePlainNumber: false,
      includeJuzList: false,
    });
    return refs
      .filter(
        (ref): ref is GoToListItem['ref'] =>
          ref.kind !== 'surah' && ref.kind !== 'juz-list',
      )
      .map((ref, i) => ({type: 'goto', key: goToKey(ref, i), ref}));
  }, [catalogueShown, debouncedQuery]);

  const listData = useMemo<SearchListItem[]>(
    () => [...goToItems, ...searchResults, ...quranRows],
    [goToItems, searchResults, quranRows],
  );
  // A new query starts its results at the top, where the best matches are,
  // not at the offset the last query was scrolled to.
  const resultsListRef = useRef<FlatList<SearchListItem>>(null);
  useEffect(() => {
    resultsListRef.current?.scrollToOffset({offset: 0, animated: false});
  }, [debouncedQuery]);

  // The stored recent searches, read once. Not after the catalogue: its
  // reciters can wait seconds on the network, and the Ayahs rows can be
  // tapped before they arrive.
  const readRecents = useCallback(() => {
    recentsRead.current ??= readStoredRecents().then(
      stored => {
        recentsRef.current = stored;
        setRecentSearches(stored);
        setRecentsLoaded(true);
      },
      error => {
        console.error('Error loading recent searches:', error);
        setRecentsLoaded(true);
      },
    );
    return recentsRead.current;
  }, []);

  // Recite to search adds the ayahs it places; read the list again then.
  useEffect(
    () =>
      subscribeRecentSearches(() => {
        recentsRead.current = null;
        readRecents();
      }),
    [readRecents],
  );

  // Puts `item` first in the recent searches, once (an older entry for the
  // same surah, reciter or ayah goes), on top of the stored list.
  const rememberSearch = useCallback(
    async (item: RecentSearchItem) => {
      await readRecents();
      const id = recentId(item);
      const updated = [
        item,
        ...recentsRef.current.filter(
          search => search.type !== item.type || recentId(search) !== id,
        ),
      ].slice(0, MAX_RECENT_SEARCHES);
      recentsRef.current = updated;
      setRecentSearches(updated);
      await AsyncStorage.setItem(RECENT_SEARCHES_KEY, JSON.stringify(updated));
    },
    [readRecents],
  );
  // Lazy-init Fuse.js when user first activates search
  const fuseInitialized = useRef(false);
  useEffect(() => {
    if (!visible || !isSearchMode || fuseInitialized.current) return;
    fuseInitialized.current = true;
    prefetchQuranSearch(); // The first Arabic query skips the DB import.
    readRecents();

    const fetchData = async () => {
      try {
        const [reciterData, surahData] = await Promise.all([
          getAllReciters(),
          getAllSurahs(),
        ]);

        setCatalogSearch(createCatalogSearch(reciterData, surahData)); // @ai

        setLoading(false);
      } catch (error) {
        console.error('Error initializing search:', error);
        setLoading(false);
      }
    };
    fetchData();
  }, [visible, isSearchMode, readRecents]);

  const performSearch = useCallback(() => {
    if (!catalogSearch || !debouncedQuery.trim()) {
      setSearchResults([]);
      setSearching(false);
      if (catalogSearch) setSearchedQuery(debouncedQuery);
      return;
    }

    setSearching(true);

    try {
      const combinedResults = catalogSearch.search(debouncedQuery);

      setSearchResults(combinedResults);
      setSwapped({
        from: debouncedQuery,
        query: swappedQuranQuery(debouncedQuery, combinedResults.length),
      });

      // Fire analytics after search completes (already debounced via debouncedQuery)
      if (debouncedQuery.trim().length > 0) {
        analyticsService.trackSearchPerformed({
          query: debouncedQuery.trim(),
          results_count: combinedResults.length,
        });
      }
    } catch (error) {
      console.error('Search error:', error);
      setSearchResults([]);
    }

    setSearchedQuery(debouncedQuery);
    setSearching(false);
  }, [debouncedQuery, catalogSearch]);

  useEffect(() => {
    if (catalogueShown) {
      performSearch();
    } else {
      // A root lists its words only, and while the answer is pending no
      // rows of the last query stay under this one. The cleared list is no
      // query's answer: typing the last query again is pending, not
      // "No results", until it is searched again.
      setSearchResults(NO_CATALOGUE_RESULTS);
      setSearchedQuery('');
      setSearching(false);
    }
  }, [performSearch, catalogueShown]);

  // Until the results are for what is typed (the query is debounced), and
  // while the index is still being built on first use, an empty list means
  // "not searched yet", not "nothing found". The first keystroke used to
  // show "No results" until the results came in. If the index failed to
  // load there is nothing to wait for. While the catalogue sits a query out
  // (a root lists its words only) it searches nothing, so only the debounce
  // is pending for it; the Ayahs are pending while the Quran search runs.
  let cataloguePending = query !== debouncedQuery;
  if (catalogueShown) {
    cataloguePending = catalogSearch ? query !== searchedQuery : loading;
  }
  const resultsPending = cataloguePending || quranState.status === 'searching';

  // Adhkar and duas, and the person's uploads, beside the catalogue.
  const appWide = useAppWideSearch(
    catalogueShown ? debouncedQuery : '',
    visible && isSearchMode,
  );
  const verseRef = useMemo(
    () => parseVerseReference(debouncedQuery),
    [debouncedQuery],
  );

  const addToRecentSearches = useCallback(
    (result: SearchResult) =>
      rememberSearch({
        type: result.type,
        item: result.item,
        timestamp: Date.now(),
      }),
    [rememberSearch],
  );

  // @ai-start
  const dismissKeyboard = useCallback(() => {
    Keyboard.dismiss();
    onDismissKeyboard?.();
  }, [onDismissKeyboard]);
  // @ai-end

  // @ai-start
  // The search on screen, sent once the person opens a result or leaves.
  const qfFound = quranSearchFound(quranState);
  useEffect(() => {
    qfSearch.update(
      debouncedQuery,
      ['reciters', 'surahs', ...(qfFound.searched ? [qfFound.searched] : [])],
      searchResults.length + qfFound.count,
    );
  }, [
    qfSearch,
    debouncedQuery,
    searchResults,
    qfFound.searched,
    qfFound.count,
  ]);
  useEffect(() => {
    if (!visible) qfSearch.left();
  }, [qfSearch, visible]);
  useEffect(() => () => qfSearch.left(), [qfSearch]);
  // @ai-end

  const handleResultPress = useCallback(
    async (result: SearchResult) => {
      dismissKeyboard(); // @ai
      // @ai-start
      if (result.type === 'reciter')
        qfSearch.opened('reciter', (result.item as Reciter).id);
      else qfSearch.opened('surah', String((result.item as Surah).id));
      // @ai-end
      await addToRecentSearches(result);

      if (result.type === 'reciter') {
        const reciter = result.item as Reciter;
        router.push({
          pathname: '/(tabs)/(b.search)/reciter/[id]',
          params: {id: reciter.id, name: reciter.name},
        });
      } else {
        const surah = result.item as Surah;
        router.push({
          pathname: '/mushaf',
          params: {surah: surah.id.toString()},
        });
      }
    },
    [router, addToRecentSearches, dismissKeyboard, qfSearch], // @ai
  );

  // An ayah from the Quran search opens in the Mushaf on the page of its
  // first matched word, with the matched words flashed, and is remembered.
  const openQuranHit = useOpenQuranHit();
  const openVerse = useCallback(
    (verseKey: string, positions: readonly number[]) => {
      dismissKeyboard();
      qfSearch.opened('verse', verseKey); // @ai
      rememberSearch({
        type: 'verse',
        verseKey,
        positions: [...positions],
        timestamp: Date.now(),
      }).catch(error => {
        console.error('Error saving recent searches:', error);
      });
      openQuranHit(verseKey, positions);
    },
    [dismissKeyboard, openQuranHit, rememberSearch, qfSearch], // @ai
  );

  const quranRowAction = useMemo<Omit<QuranResultRowViewProps, 'row'>>(
    () => ({
      onVersePress: hit => openVerse(hit.verseKey, matchedPositions(hit)),
      onRootPress: root => {
        onQueryChange?.(
          rootQuery(root.root, t('reader:quranSearch.rootKeyword')),
        );
      },
      onLemmaPress: lemma =>
        setQuranPaging({query: quranQuery, shown: QURAN_PAGE_SIZE, lemma}),
      onShowMore: () =>
        setQuranPaging({
          query: quranQuery,
          shown: paging.shown + QURAN_PAGE_SIZE,
          lemma: paging.lemma,
        }),
    }),
    [openVerse, onQueryChange, t, quranQuery, paging.shown, paging.lemma],
  );

  // @ai-start
  // Adhkar open in this tab's stack, so back returns to the results.
  const adhkarRoot = useAdhkarRoot();
  const openAdhkar = useCallback(
    (superId: string, dhikrId?: string) => {
      dismissKeyboard();
      if (dhikrId) {
        router.push({
          pathname: `${adhkarRoot}/[superId]/[dhikrId]` as const,
          params: {superId, dhikrId},
        });
      } else {
        router.push({
          pathname: `${adhkarRoot}/[superId]` as const,
          params: {superId},
        });
      }
    },
    [router, dismissKeyboard, adhkarRoot],
  );
  const handleAdhkarPress = useCallback(
    (hit: AdhkarHit) => {
      const collection = getSuperCategoryDisplayTitle(hit.collection);
      rememberSearch(
        hit.kind === 'collection'
          ? {
              type: 'adhkar',
              superId: hit.collection.id,
              title: collection,
              timestamp: Date.now(),
            }
          : {
              type: 'adhkar',
              superId: hit.collection.id,
              dhikrId: hit.dhikr.id,
              title: dhikrTitle(hit.dhikr, i18n.language),
              subtitle: collection,
              timestamp: Date.now(),
            },
      ).catch(error => {
        console.error('Error saving recent searches:', error);
      });
      openAdhkar(
        hit.collection.id,
        hit.kind === 'dhikr' ? hit.dhikr.id : undefined,
      );
    },
    [openAdhkar, rememberSearch, i18n.language],
  );

  const handleUploadPress = useCallback(
    (hit: UploadHit) => {
      dismissKeyboard();
      router.push({
        pathname: '/(tabs)/(c.collection)/collection/uploads',
        params: {
          q:
            hit.kind === 'reciter'
              ? hit.reciter.name
              : (hit.recitation.title ?? debouncedQuery.trim()),
        },
      });
    },
    [router, dismissKeyboard, debouncedQuery],
  );

  const handleRecentPress = useCallback(
    (recentItem: RecentSearchItem) => {
      if (recentItem.type === 'verse') {
        openVerse(recentItem.verseKey, recentItem.positions);
        return;
      }
      if (recentItem.type === 'adhkar') {
        openAdhkar(recentItem.superId, recentItem.dhikrId);
        return;
      }
      handleResultPress({
        type: recentItem.type,
        item: recentItem.item,
        score: 0,
      });
    },
    [openVerse, handleResultPress, openAdhkar],
  );
  // @ai-end

  const handleSurahLongPress = useCallback(
    async (result: SearchResult) => {
      dismissKeyboard(); // @ai
      await addToRecentSearches(result);

      const surah = result.item as Surah;
      // @ai-start
      const surahId = surah.id.toString();
      const action = resolveSurahPlaybackAction({
        askEveryTime,
        defaultReciterSelection,
        hasDefaultReciter: !!defaultReciter,
      });

      switch (action) {
        case 'browseAll':
        case 'browseFavorites':
          router.push({
            pathname: '/(tabs)/(b.search)/reciter/browse',
            params: {
              view: action === 'browseAll' ? 'all' : 'favorites',
              surahId: surah.id,
            },
          });
          break;
        case 'playDefault':
          if (defaultReciter) {
            playWithReciter(defaultReciter, surahId).catch(error => {
              console.error('Error playing with default reciter:', error);
            });
          }
          break;
        case 'playRandom':
          playWithRandomReciter(surahId).catch(error => {
            console.error('Error playing with random reciter:', error);
          });
          break;
        default:
          showSheet('select-reciter', {payload: {surahId}});
      }
      // @ai-end
    },
    [
      router,
      addToRecentSearches,
      askEveryTime,
      defaultReciterSelection,
      defaultReciter,
      playWithReciter,
      playWithRandomReciter,
      dismissKeyboard, // @ai
    ],
  );

  // The iPad results' options button. The menu acts on the default reciter
  // and the rewayah its play button uses, and names the reciter in its
  // header.
  // @ai-start
  const buildSurahOptions = useCallback<SurahOptionsBuilder>(
    surah => {
      const rewayatId = defaultReciter?.rewayat[0]?.id;
      return {
        surah,
        reciterId: defaultReciter?.id,
        rewayatId,
        onAddToQueue: defaultReciter
          ? async (s: Surah) => {
              const tracks = await createTracksForReciter(
                defaultReciter,
                [s],
                rewayatId,
              );
              await addToQueue(tracks);
            }
          : undefined,
      };
    },
    [defaultReciter, addToQueue],
  );

  const handleSurahOptions = useCallback(
    (result: SearchResult) => {
      dismissKeyboard();
      const payload = buildSurahOptions(result.item as Surah);
      if (payload) showSheet('surah-options', {payload});
    },
    [buildSurahOptions, dismissKeyboard],
  );
  // @ai-end

  const renderSearchResult = useCallback(
    ({item}: {item: SearchResult}) => {
      if (item.type === 'surah') {
        return (
          <SurahItem
            pressAction="read" // @ai
            item={item.item as Surah}
            onPress={() => handleResultPress(item)}
            onLongPress={() => handleSurahLongPress(item)}
          />
        );
      } else {
        return (
          <ReciterItem
            item={item.item as Reciter}
            onPress={() => handleResultPress(item)}
          />
        );
      }
    },
    [handleResultPress, handleSurahLongPress],
  );

  const handleGoToPress = useCallback(
    (ref: GoToListItem['ref']) => {
      dismissKeyboard();
      switch (ref.kind) {
        case 'verse':
          router.push({
            pathname: '/mushaf',
            params: {surah: String(ref.surah), ayah: String(ref.ayah)},
          });
          break;
        case 'range':
          router.push({
            pathname: '/mushaf',
            params: {
              surah: String(ref.startSurah),
              ayah: String(ref.startAyah),
            },
          });
          break;
        case 'page':
        case 'juz':
          router.push({
            pathname: '/mushaf',
            params: {page: String(ref.page)},
          });
          break;
      }
    },
    [dismissKeyboard, router],
  );

  const renderGoToItem = useCallback(
    (item: GoToListItem) => {
      const {ref} = item;
      let primary = '';
      let secondary = '';
      if (ref.kind === 'verse') {
        const surah = SURAHS[ref.surah - 1];
        const surahName = surah ? getSurahDisplayName(surah) : '';
        primary = `${surahName} ${localizeDigits(ref.surah)}:${localizeDigits(
          ref.ayah,
        )}`;
        secondary = t('common:labels.ayahNumber', {number: ref.ayah});
      } else if (ref.kind === 'range') {
        const surah = SURAHS[ref.startSurah - 1];
        const surahName = surah ? getSurahDisplayName(surah) : '';
        const end =
          ref.startSurah === ref.endSurah
            ? localizeDigits(ref.endAyah)
            : `${localizeDigits(ref.endSurah)}:${localizeDigits(ref.endAyah)}`;
        primary = `${surahName} ${localizeDigits(
          ref.startSurah,
        )}:${localizeDigits(ref.startAyah)}–${end}`;
        secondary = t('search.sections.goTo');
      } else if (ref.kind === 'page') {
        primary = t('common:labels.pageNumber', {number: ref.page});
        secondary = t('search.sections.goTo');
      } else if (ref.kind === 'juz') {
        primary =
          ref.juz === 30
            ? t('reader:search.juzAmma')
            : ref.juz === 29
              ? t('reader:search.juzTabarak')
              : t('common:labels.juzNumber', {number: ref.juz});
        secondary = t('common:labels.pageNumber', {number: ref.page});
      }
      return (
        <Pressable
          key={item.key}
          style={({pressed}) => [styles.goToRow, pressed && {opacity: 0.6}]}
          accessibilityRole="button"
          onPress={() => handleGoToPress(ref)}>
          <View
            style={[
              styles.goToIcon,
              {
                backgroundColor: Color(theme.colors.text)
                  .alpha(0.06)
                  .toString(),
              },
            ]}>
            <Feather
              name="book-open"
              size={moderateScale(16)}
              color={theme.colors.text}
            />
          </View>
          <View style={styles.goToText}>
            <Text
              style={[styles.goToPrimary, {color: theme.colors.text}]}
              numberOfLines={1}>
              {primary}
            </Text>
            <Text
              style={[
                styles.goToSecondary,
                {color: theme.colors.textSecondary},
              ]}
              numberOfLines={1}>
              {secondary}
            </Text>
          </View>
          <Feather
            name="arrow-up-right"
            size={moderateScale(16)}
            color={theme.colors.textSecondary}
          />
        </Pressable>
      );
    },
    [handleGoToPress, t, theme.colors.text, theme.colors.textSecondary],
  );

  const renderListItem = useCallback(
    ({item}: ListRenderItemInfo<SearchListItem>) =>
      isGoToItem(item) ? (
        renderGoToItem(item)
      ) : isCatalogResult(item) ? (
        renderSearchResult({item})
      ) : (
        <QuranResultRowView row={item} {...quranRowAction} />
      ),
    [renderGoToItem, renderSearchResult, quranRowAction],
  );

  const renderRecentSearch = useCallback(
    ({item: recentItem}: ListRenderItemInfo<RecentSearchItem>) => {
      // The iPad list keeps its surah, reciter and ayah rows. @ai
      if (recentItem.type === 'adhkar') return null;
      if (recentItem.type === 'verse') {
        return (
          <RecentVerseRow
            verseKey={recentItem.verseKey}
            positions={recentItem.positions}
            onPress={() => openVerse(recentItem.verseKey, recentItem.positions)}
          />
        );
      }
      const handlePress = () => {
        handleResultPress({
          type: recentItem.type,
          item: recentItem.item,
          score: 0,
        });
      };

      if (recentItem.type === 'surah') {
        return (
          <SurahItem
            pressAction="read" // @ai
            item={recentItem.item as Surah}
            onPress={handlePress}
          />
        );
      } else {
        return (
          <ReciterItem
            item={recentItem.item as Reciter}
            onPress={handlePress}
          />
        );
      }
    },
    [handleResultPress, openVerse],
  );

  if (!visible) return null;

  return (
    <View style={styles.container}>
      {/* Browse Mode — always mounted, hidden via opacity */}
      <RNAnimated.View
        style={[styles.modeContainer, {opacity: browseOpacity}]}
        pointerEvents={isSearchMode ? 'none' : 'auto'}>
        <ExploreView />
      </RNAnimated.View>

      {/* Search Mode — always mounted, hidden via opacity */}
      <RNAnimated.View
        style={[
          styles.modeContainer,
          styles.modeOverlay,
          isTablet && styles.tabletOverlay,
          {
            opacity: searchOpacity,
            backgroundColor: theme.colors.background,
            paddingTop: skipTopInset ? 0 : topInset,
          },
        ]}
        pointerEvents={isSearchMode ? 'auto' : 'none'}>
        {query.length === 0 ? (
          <ScrollView
            style={listStyle}
            showsVerticalScrollIndicator={false}
            contentContainerStyle={[
              styles.scrollContent,
              {paddingBottom: Math.max(keyboardHeight, bottomInset)},
            ]}
            keyboardShouldPersistTaps="handled"
            keyboardDismissMode="on-drag">
            {!isTablet ? (
              // @ai-start: Mosaic (phone)
              <View style={styles.phoneRecents}>
                {!Platform.isTV ? (
                  <View style={styles.reciteWrap}>
                    <ReciteTile compact />
                  </View>
                ) : null}
                {recentSearches.length > 0 ? (
                  <>
                    <View style={styles.recentHeader}>
                      <Text style={groupedHeaderStyle(theme)}>
                        {t('search.recentSearches')}
                      </Text>
                      <Pressable onPress={clearRecentSearches} hitSlop={8}>
                        <Text
                          style={[
                            styles.recentClear,
                            {color: theme.colors.text},
                          ]}>
                          {t('common:actions.clear')}
                        </Text>
                      </Pressable>
                    </View>
                    <RecentSearchGrid
                      items={recentSearches}
                      onPress={handleRecentPress}
                    />
                  </>
                ) : recentsLoaded ? (
                  <CollectionEmptyPanel
                    category="playlists"
                    heading={t('search.noRecent')}
                    message={t('search.noRecentHint')}
                  />
                ) : null}
              </View>
            ) : // @ai-end
            null}
            {isTablet && !Platform.isTV && <ReciteToSearchRow />}
            {!isTablet ? null : recentSearches.length > 0 ? (
              <View>
                <View style={styles.sectionHeader}>
                  <Text
                    style={[
                      styles.sectionTitle,
                      {
                        color: Color(theme.colors.textSecondary)
                          .alpha(0.5)
                          .toString(),
                      },
                    ]}>
                    {t('search.recentSearches')}
                  </Text>
                  <Pressable onPress={clearRecentSearches}>
                    <Text
                      style={[
                        styles.clearButton,
                        {
                          color: Color(theme.colors.textSecondary)
                            .alpha(0.5)
                            .toString(),
                        },
                      ]}>
                      {t('common:actions.clear')}
                    </Text>
                  </Pressable>
                </View>
                <FlatList
                  data={recentSearches}
                  renderItem={renderRecentSearch}
                  keyExtractor={(item, index) =>
                    `${item.type}-${recentId(item)}-${index}`
                  }
                  scrollEnabled={false}
                  showsVerticalScrollIndicator={false}
                  keyboardShouldPersistTaps="handled"
                />
              </View>
            ) : !recentsLoaded ? null : ( // not "none" while they are being read
              <SearchEmptyState
                heading={t('search.noRecent')}
                hint={t('search.noRecentHint')}
              />
            )}
          </ScrollView>
        ) : !isTablet ? (
          // @ai Mosaic results (phone).
          <SearchResultsPhone
            query={debouncedQuery}
            catalogue={searchResults}
            quranRows={quranRows}
            quranRowAction={quranRowAction}
            rootRows={rootRows}
            adhkar={appWide.adhkar}
            uploads={appWide.uploads}
            verseRef={verseRef}
            pending={resultsPending}
            quranQuery={typedQuranQuery}
            onResultPress={handleResultPress}
            onSurahLongPress={handleSurahLongPress}
            onGoTo={ref => openVerse(`${ref.surah}:${ref.ayah}`, [])}
            onAdhkarPress={handleAdhkarPress}
            onUploadPress={handleUploadPress}
            onRecite={openReciteToSearch}
            onScrollBeginDrag={dismissKeyboard}
            bottomPadding={Math.max(keyboardHeight, bottomInset)}
          />
        ) : isTablet &&
          !searching &&
          !rootRows &&
          catalogueShown &&
          (goToItems.length > 0 ||
            searchResults.length > 0 ||
            quranRows.length > 0) ? (
          <SurahOptionsProvider build={buildSurahOptions}>
            <TabletSearchResults
              query={debouncedQuery}
              results={searchResults}
              onResultPress={handleResultPress}
              onSurahPlay={handleSurahLongPress}
              onSurahOptions={handleSurahOptions}
              onScrollBeginDrag={dismissKeyboard} // @ai
              quranRows={quranRows}
              onQuranRowAction={quranRowAction}
              goToSection={
                goToItems.length > 0 ? (
                  <View>{goToItems.map(renderGoToItem)}</View>
                ) : undefined
              }
              bottomPadding={Math.max(keyboardHeight, bottomInset)}
              style={styles.tabletFullWidth}
            />
          </SurahOptionsProvider>
        ) : (
          <FlatList<SearchListItem>
            ref={resultsListRef}
            style={listStyle}
            data={listData}
            renderItem={renderListItem}
            keyExtractor={(item, index) =>
              isGoToItem(item)
                ? item.key
                : isCatalogResult(item)
                  ? `${item.type}-${index}`
                  : item.key
            }
            contentContainerStyle={[
              styles.resultsContent,
              {paddingBottom: Math.max(keyboardHeight, bottomInset)},
            ]}
            showsVerticalScrollIndicator={false}
            keyboardShouldPersistTaps="handled"
            keyboardDismissMode="on-drag"
            onScrollBeginDrag={dismissKeyboard} // @ai
            ListHeaderComponent={
              resultsPending &&
              goToItems.length === 0 &&
              searchResults.length === 0 &&
              quranRows.length === 0 ? (
                <View style={styles.loadingContainer}>
                  <LoadingIndicator size={24} />
                </View>
              ) : goToItems.length === 0 &&
                searchResults.length === 0 &&
                quranRows.length === 0 ? (
                <SearchEmptyState
                  heading={t('common:status.noResults')}
                  hint={
                    typedQuranQuery
                      ? t('reader:quranSearch.noAyahsHint')
                      : t('search.noResultsHint')
                  }
                />
              ) : undefined
            }
            ListFooterComponent={<View style={styles.footer} />}
          />
        )}
      </RNAnimated.View>
    </View>
  );
}
// @ai-end

// @ai-start
const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  modeContainer: {
    flex: 1,
  },
  modeOverlay: {
    ...StyleSheet.absoluteFill,
    zIndex: 1,
  },
  flexFill: {
    flex: 1,
  },
  tabletOverlay: {
    alignItems: 'center',
  },
  tabletColumn: {
    width: '100%',
    maxWidth: 720,
  },
  tabletFullWidth: {
    alignSelf: 'stretch',
  },
  scrollContent: {},
  // @ai-start
  phoneRecents: {gap: moderateScale(14), paddingTop: moderateScale(8)},
  reciteWrap: {marginHorizontal: PANEL_MARGIN},
  recentHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'baseline',
    marginHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
    marginTop: moderateScale(8),
  },
  recentClear: {fontSize: moderateScale(12.5), fontFamily: 'Manrope-SemiBold'},
  // @ai-end
  sectionHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    marginBottom: moderateScale(12),
    paddingHorizontal: moderateScale(16),
  },
  sectionTitle: {
    fontSize: moderateScale(10.5),
    fontFamily: 'Manrope-SemiBold',
    letterSpacing: latinLetterSpacing(1.0),
    textTransform: 'uppercase',
  },
  clearButton: {
    fontSize: moderateScale(11),
    fontFamily: 'Manrope-Medium',
  },
  resultsContent: {
    paddingTop: moderateScale(8),
  },
  loadingContainer: {
    paddingVertical: moderateScale(20),
    alignItems: 'center',
  },
  footer: {
    height: moderateScale(20),
  },
  goToRow: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingHorizontal: moderateScale(16),
    paddingVertical: moderateScale(10),
    gap: moderateScale(12),
  },
  goToIcon: {
    width: moderateScale(36),
    height: moderateScale(36),
    borderRadius: moderateScale(10),
    alignItems: 'center',
    justifyContent: 'center',
  },
  goToText: {
    flex: 1,
    gap: moderateScale(2),
  },
  goToPrimary: {
    fontSize: moderateScale(15),
    fontFamily: 'Manrope-SemiBold',
  },
  goToSecondary: {
    fontSize: moderateScale(12.5),
    fontFamily: 'Manrope-Regular',
  },
});
// @ai-end
