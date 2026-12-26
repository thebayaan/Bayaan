import React, {useState, useMemo, useCallback, useEffect, useRef} from 'react';
import {
  View,
  Text,
  TextInput,
  ScrollView,
  FlatList,
  Keyboard,
  StyleSheet,
  Pressable,
  Animated as RNAnimated,
  BackHandler,
  type ListRenderItemInfo,
  type TextInputInstance,
} from 'react-native';
import {
  FlashList,
  type ListRenderItemInfo as FlashListRenderItemInfo,
} from '@shopify/flash-list';
import {moderateScale as ms} from '@/utils/scale';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useTheme} from '@/hooks/useTheme';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import AsyncStorage from '@react-native-async-storage/async-storage';
import {SearchInput} from '@/components/SearchInput';
import {SurahItem} from '@/components/SurahItem';
import {SURAHS, Surah} from '@/data/surahData';
import {getJuzForSurah, getJuzName} from '@/data/juzData';
import {useSettings} from '@/hooks/useSettings';
import {BookmarkChips} from './BookmarkChips';
import {useMushafSettingsStore, RecentRead} from '@/store/mushafSettingsStore';
// @ai-start
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {
  convertPage,
  isPage,
  juzStartPage,
} from '@/services/mushaf/pageEditions';
import {useServedPageEdition} from '@/hooks/useServedPageEdition';
import {editionParams} from '@/utils/pageEditionParams';
import {recentReadPageIn} from '@/utils/recentReadPage';
// @ai-end
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService';
// @ai-start
import {flipX, latinLetterSpacing} from '@/utils/rtl';
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {getSurahDisplayName, getSurahMeaning} from '@/i18n/format';
import {normalizeSearchText} from '@/utils/search/normalize'; // @ai
import {rankSurahs} from '@/utils/search/catalog'; // @ai
import {useRewayahVerseUnits} from '@/hooks/useRewayahVerseUnits';
import type {RewayahId} from '@/services/rewayah/RewayahIdentity';
import {rewayahVerseUnitsService} from '@/services/mushaf/RewayahVerseUnitsService';
import {restoreSavedRewayah} from '@/services/verse-annotations/restoreSavedRewayah';
import type {VerseBookmark} from '@/types/verse-annotations';
import {
  anchorTarget,
  hitLabel,
  hitTarget,
  historyEntryLabel,
  verseHistoryLabel,
  verseQueryTarget,
  verseResultTexts,
  type ShownVerses,
  type VerseTarget,
} from './mushafSearchVerses';
// @ai-end
// @ai-start
import {
  isQuranQuery,
  mayBeRootQuery,
  prefetchQuranSearch,
  useQuranSearch,
  type QuranSearchState,
} from '@/hooks/useQuranSearch';
import {
  QURAN_PAGE_SIZE,
  quranResultRows,
  showsOwnRows,
  type QuranResultRow,
} from '@/components/search/quran/quranResultRows';
import {
  QuranResultRowView,
  type QuranResultRowViewProps,
} from '@/components/search/quran/QuranResultRowView';
import {useMushafWordFlashStore} from '@/store/mushafWordFlashStore';
import {matchedPositions, type QuranVerseHit} from '@/utils/search/quranSearch';
import {rootQuery} from '@/utils/search/quranText';
// @ai-start
import {
  createQfSearch,
  quranSearchFound,
} from '@/services/analytics/qf/qfSearch';
import {qfAyahKey} from '@/services/analytics/qf/qfAction';
// @ai-end
// @ai-end

// ============================================================================
// Types
// ============================================================================

interface MushafSearchViewProps {
  onNavigateToPage: (page: number) => void;
  onResumeChain: (index: number, page: number) => void;
  onNavigateToSurah: (surahId: number) => void;
  /**
   * Select a verse on `page`. `verseKey` is in the numbering of `rewayah`:
   * a Hafs key when it is omitted (as before), else a verse of the rewayah
   * on screen in its own numbering (verse-units contract 4.4). @ai
   */
  onNavigateToVerse: (
    verseKey: string,
    page: number,
    rewayah?: RewayahId,
  ) => void;
  onClose: () => void;
  surahStartPages: Record<number, number>;
  pageToSurah: Record<number, number>;
  /** Start directly in search mode with keyboard active (skip browse) */
  autoFocusSearch?: boolean;
  /**
   * Shown in an iPad card (TabletDialog) instead of over the whole screen:
   * fills the card, skips the safe area and closes with an X. @ai
   */
  inCard?: boolean;
}

type SortOption = 'asc' | 'desc' | 'revelation';

type BrowseItem =
  | {type: 'juz-header'; juzName: string; key: string}
  | {type: 'surah-row'; surah: Surah; key: string};

type SearchResultItem =
  | {type: 'surah'; surah: Surah; primary: string; secondary: string}
  | {
      type: 'verse';
      surahId: number;
      verse: number;
      primary: string;
      secondary: string;
      /** The verse in the rewayah on screen (its numbering). @ai */
      target: VerseTarget;
    }
  | {type: 'page'; page: number; primary: string; secondary: string}
  | {
      type: 'juz';
      juz: number;
      page: number;
      primary: string;
      secondary: string;
    };

interface SearchHistoryItem {
  type: string;
  label: string;
  surahId?: number;
  page?: number;
  /** A Hafs verse number (verses searched in Hafs, and older entries). @ai */
  verse?: number;
  juz?: number;
  timestamp: number;
  // @ai-start
  /**
   * A verse searched in another rewayah: its storage anchor (Hafs location,
   * "S:A" or "S:A:W") and that rewayah, never its rewayah verse number
   * (verse-units contract 4.4). Opens the verse holding the anchor in the
   * rewayah on screen.
   */
  anchor?: string;
  rewayah?: RewayahId;
  /**
   * The page edition of `page` on a 'page' or 'juz' entry, written only for
   * IndoPak: an entry with no edition is a Madani page (page-edition decision
   * 1, stock-layout.md).
   */
  edition?: PageEdition;
  // @ai-end
  /**
   * An ayah opened from the Quran search: its Hafs verse and the Digital
   * Khatt slots it matched, which flash again when the entry is reopened.
   */
  flash?: {verseKey: string; positions: number[]};
}

// ============================================================================
// Constants
// ============================================================================

const SEARCH_HISTORY_KEY = 'mushaf-search-history';
const MAX_HISTORY = 10;
// @ai-start
/** The Quran text search waits for typing to pause; commands do not. */
const QURAN_SEARCH_DEBOUNCE_MS = 250;

/** The command results, then the Quran results ("Ayahs") section. */
type SearchListItem = SearchResultItem | QuranResultRow;

function isQuranRow(item: SearchListItem): item is QuranResultRow {
  return item.type.startsWith('quran-');
}

const QURAN_LOADING_ROW: QuranResultRow = {
  type: 'quran-loading',
  key: 'quran-loading',
};

/** The search state of a query typed since the last debounced search. */
const NOT_SEARCHED_YET: QuranSearchState = {
  status: 'searching',
  previous: null,
};
// @ai-end

// ============================================================================
// Smart Search Parser
// ============================================================================

// @ai-start
function surahNameForId(surahId: number): string {
  return surahId >= 1 && surahId <= 114
    ? getSurahDisplayName(SURAHS[surahId - 1])
    : '';
}
// @ai-end

// @ai-start
function pageLabel(page: number): string {
  return i18n.t('common:labels.pageNumber', {number: page});
}
// @ai-end

// @ai-start
function pageWithSurahLabel(page: number, surahId: number): string {
  return i18n.t('reader:search.pageWithSurah', {
    page,
    surah: surahNameForId(surahId),
  });
}
// @ai-end

// @ai-start
/**
 * Where a 'page' or 'juz' history entry on `page` (its page, which the
 * caller has checked) opens in the page edition shown: a juz on its start
 * page there, a page made in the other edition on the page that holds most
 * of it (no anchor, so it can be one page off).
 */
function historyPageIn(
  item: SearchHistoryItem,
  page: number,
  edition: PageEdition,
): number {
  if (item.type === 'juz' && item.juz) {
    return juzStartPage(item.juz, edition) ?? 1;
  }
  return convertPage(page, item.edition ?? 'madani', edition).page;
}

/** A history entry's label: a 'page' entry made in the other page edition
 *  names the page it opens, so label and destination agree. */
function historyRowLabel(
  item: SearchHistoryItem,
  edition: PageEdition,
  shownRewayah: RewayahId,
): string {
  return item.type === 'page' &&
    item.page &&
    (item.edition ?? 'madani') !== edition
    ? pageLabel(historyPageIn(item, item.page, edition))
    : historyEntryLabel(item, shownRewayah);
}
// @ai-end

// @ai-start
function juzLabel(juz: number): string {
  if (juz === 30) return i18n.t('reader:search.juzAmma');
  if (juz === 29) return i18n.t('reader:search.juzTabarak');
  return i18n.t('common:labels.juzNumber', {number: juz});
}
// @ai-end

// @ai-start
function surahSecondaryLabel(surah: Surah): string {
  const meaning = getSurahMeaning(surah);
  return meaning
    ? i18n.t('reader:search.surahWithMeaning', {number: surah.id, meaning})
    : i18n.t('common:labels.surahNumber', {number: surah.id});
}
// @ai-end

// @ai-start
function parseSearchQuery(
  query: string,
  surahStartPages: Record<number, number>,
  pageToSurah: Record<number, number>,
  shown: ShownVerses, // @ai
  edition: PageEdition, // @ai
): SearchResultItem[] {
  const q = normalizeSearchText(query);
  if (!q) return [];

  const lower = q.toLowerCase();
  const results: SearchResultItem[] = [];

  // 1. "page N" or "pg N"
  const pageMatch = q.match(/^(?:page|pg|صفحه|ص)\s*(\d+)$/i);
  if (pageMatch) {
    const page = parseInt(pageMatch[1], 10);
    if (isPage(page, edition)) {
      results.push({
        type: 'page',
        page,
        primary: pageLabel(page),
        secondary: surahNameForId(pageToSurah[page]),
      });
    }
    return results;
  }

  // 2. Show all Juz list if typing "juz" or "jz"
  if (
    lower === 'juz' ||
    lower === 'jz' ||
    lower === 'جزء' ||
    lower === 'الاجزاء'
  ) {
    for (let i = 1; i <= 30; i++) {
      // Each juz 1-30 has a start page: the fallback is never taken.
      const page = juzStartPage(i, edition) ?? 1;
      results.push({
        type: 'juz',
        juz: i,
        page,
        primary: juzLabel(i),
        secondary: pageWithSurahLabel(page, pageToSurah[page]),
      });
    }
    return results;
  }

  // 3. "juz N", "j N", "jz N" or common names like "Amma"
  const juzMatch = q.match(/^(?:juz|j|jz|الجزء|جزء|ج)\s*(\d+)$/i);
  const juzNames: Record<string, number> = {
    amma: 30,
    'juz amma': 30,
    tabarak: 29,
    'juz tabarak': 29,
    عم: 30,
    'جزء عم': 30,
    تبارك: 29,
    'جزء تبارك': 29,
  };

  if (juzMatch || juzNames[lower]) {
    const juz = juzMatch ? parseInt(juzMatch[1], 10) : juzNames[lower];
    if (juz >= 1 && juz <= 30) {
      const page = juzStartPage(juz, edition) ?? 1;
      results.push({
        type: 'juz',
        juz,
        page,
        primary: juzLabel(juz),
        secondary: pageWithSurahLabel(page, pageToSurah[page]),
      });
    }
    if (juzMatch) return results; // Only return early if it was an explicit "juz N" search
  }

  // 4. "N:M" (surah:verse)
  const verseMatch = q.match(/^(\d+):(\d+)$/);
  if (verseMatch) {
    const surahId = parseInt(verseMatch[1], 10);
    const verse = parseInt(verseMatch[2], 10);
    // @ai-start
    // Verse N:M of the rewayah on screen, in its own numbering (Hafs: the
    // Hafs verse counts, as before). None while a non-Hafs rewayah's verses
    // are not ready: never a Hafs verse under its numbering.
    const target = verseQueryTarget(surahId, verse, shown);
    if (target) {
      results.push({
        type: 'verse',
        surahId,
        verse,
        ...verseResultTexts(
          target,
          getSurahDisplayName(SURAHS[surahId - 1]),
          number => i18n.t('reader:search.verse', {number}),
        ),
        target,
      });
    }
    // @ai-end
    return results;
  }

  // 4. Plain number → show matching surah, page, and juz
  const plainNum = /^\d+$/.test(q) ? parseInt(q, 10) : null;
  if (plainNum !== null) {
    // Surah result
    if (plainNum >= 1 && plainNum <= 114) {
      const surah = SURAHS[plainNum - 1];
      results.push({
        type: 'surah',
        surah,
        primary: getSurahDisplayName(surah),
        secondary: surahSecondaryLabel(surah),
      });
    }
    // Juz result
    if (plainNum >= 1 && plainNum <= 30) {
      const page = juzStartPage(plainNum, edition) ?? 1;
      results.push({
        type: 'juz',
        juz: plainNum,
        page,
        primary: i18n.t('common:labels.juzNumber', {number: plainNum}),
        secondary: pageWithSurahLabel(page, pageToSurah[page]),
      });
    }
    // Page result
    if (isPage(plainNum, edition)) {
      results.push({
        type: 'page',
        page: plainNum,
        primary: pageLabel(plainNum),
        secondary: surahNameForId(pageToSurah[plainNum]),
      });
    }
    return results;
  }

  // 5. Ranked match on surah names
  // @ai-start
  for (const surah of rankSurahs(q)) {
    results.push({
      type: 'surah',
      surah,
      primary: getSurahDisplayName(surah),
      secondary: surahSecondaryLabel(surah),
    });
  }
  // @ai-end

  return results;
}
// @ai-end

// ============================================================================
// Sub-components
// ============================================================================

const SearchResultRow: React.FC<{
  item: SearchResultItem;
  textColor: string;
  secondaryColor: string;
  onPress: () => void;
}> = React.memo(({item, textColor, secondaryColor, onPress}) => (
  <Pressable
    style={({pressed}) => [styles.resultRow, {opacity: pressed ? 0.5 : 1}]}
    onPress={onPress}>
    <Feather
      name="search"
      size={ms(16)}
      color={Color(secondaryColor).alpha(0.3).toString()}
    />
    <View style={styles.resultTextContainer}>
      <Text
        style={[styles.resultPrimary, {color: textColor}]}
        numberOfLines={1}>
        {item.primary}
      </Text>
      <Text
        style={[
          styles.resultSecondary,
          {color: Color(secondaryColor).alpha(0.45).toString()},
        ]}
        numberOfLines={1}>
        {item.secondary}
      </Text>
    </View>
  </Pressable>
));

SearchResultRow.displayName = 'SearchResultRow';

const HistoryRow: React.FC<{
  item: SearchHistoryItem;
  /** The entry's label in the rewayah on screen (historyEntryLabel). @ai */
  label: string;
  textColor: string;
  secondaryColor: string;
  onPress: () => void;
}> = React.memo(({label, textColor, secondaryColor, onPress}) => (
  <Pressable
    style={({pressed}) => [styles.historyRow, {opacity: pressed ? 0.5 : 1}]}
    onPress={onPress}>
    <Feather
      name="clock"
      size={ms(16)}
      color={Color(secondaryColor).alpha(0.35).toString()}
    />
    <Text
      style={[
        styles.historyText,
        {color: Color(textColor).alpha(0.85).toString()},
      ]}
      numberOfLines={1}>
      {label /* @ai */}
    </Text>
  </Pressable>
));

HistoryRow.displayName = 'HistoryRow';

// @ai-start
const RecentReadChips: React.FC<{
  recentPages: RecentRead[];
  /** The page edition shown: each chip names and opens its page there. */
  pageEdition: PageEdition;
  textColor: string;
  secondaryColor: string;
  onPress: (index: number, page: number) => void;
  onClear: () => void;
}> = React.memo(
  ({recentPages, pageEdition, textColor, secondaryColor, onPress, onClear}) => {
    const {t} = useTranslation(['reader', 'common']);
    if (recentPages.length === 0) return null;

    return (
      <View style={styles.recentReadContainer}>
        <View style={styles.recentReadHeader}>
          <Text
            style={[
              styles.sectionLabel,
              {
                color: Color(secondaryColor).alpha(0.5).toString(),
                marginTop: ms(4),
                marginBottom: 0,
                flex: 1,
              },
            ]}>
            {t('search.recentReads')}
          </Text>
          <Pressable
            onPress={onClear}
            hitSlop={8}
            style={styles.recentClearBtn}>
            <Text
              style={[
                styles.recentClearText,
                {color: Color(secondaryColor).alpha(0.45).toString()},
              ]}>
              {t('common:actions.clear')}
            </Text>
          </Pressable>
        </View>
        <ScrollView
          horizontal
          showsHorizontalScrollIndicator={false}
          contentContainerStyle={styles.chipsScroll}>
          {recentPages.map((item, index) => {
            const surah =
              item.surahId >= 1 && item.surahId <= 114
                ? SURAHS[item.surahId - 1]
                : null;
            if (!surah) return null;
            const page = recentReadPageIn(item, pageEdition);

            return (
              <Pressable
                key={`${item.surahId}-${item.page}-${index}`}
                style={[
                  styles.chip,
                  {
                    backgroundColor: Color(textColor).alpha(0.05).toString(),
                    borderColor: Color(textColor).alpha(0.08).toString(),
                  },
                ]}
                onPress={() => onPress(index, page)}>
                <Text style={[styles.chipName, {color: textColor}]}>
                  {getSurahDisplayName(surah)}
                </Text>
                <Text
                  style={[
                    styles.chipPage,
                    {color: Color(secondaryColor).alpha(0.5).toString()},
                  ]}>
                  {t('common:labels.pageNumber', {number: page})}
                </Text>
              </Pressable>
            );
          })}
        </ScrollView>
      </View>
    );
  },
);
// @ai-end

RecentReadChips.displayName = 'RecentReadChips';

// ============================================================================
// Main Component
// ============================================================================

// @ai-start
const MushafSearchView: React.FC<MushafSearchViewProps> = ({
  onNavigateToPage,
  onResumeChain,
  onNavigateToSurah,
  onNavigateToVerse,
  onClose,
  surahStartPages,
  pageToSurah,
  autoFocusSearch,
  inCard = false,
}) => {
  const {theme, isDarkMode} = useTheme();
  const {t} = useTranslation(['reader', 'common']);
  const insets = useSafeAreaInsets();
  const topInset = inCard ? 0 : insets.top;
  const [isSearchMode, setIsSearchMode] = useState(autoFocusSearch ?? false);
  const [searchQuery, setSearchQuery] = useState('');
  const [qfSearch] = useState(() => createQfSearch('mushaf')); // @ai
  const [searchHistory, setSearchHistory] = useState<SearchHistoryItem[]>([]);

  const browseSortOption = useSettings(s => s.browseSortOption);
  const setBrowseSortOption = useSettings(s => s.setBrowseSortOption);
  const [sortOption, setSortOption] = useState<SortOption>(browseSortOption);

  const recentPages = useMushafSettingsStore(s => s.recentPages);
  const searchInputRef = useRef<TextInputInstance>(null);
  // The page edition shown: page and juz numbers are read and named in it.
  const pageEdition = useServedPageEdition();

  // @ai-start
  // The rewayah whose text is on screen and its verse units (decision 3):
  // verse searches, verse history and bookmark chips use its own numbering.
  // The units hook re-renders on data-service cache changes (switches,
  // loads), which also refreshes the rewayah read here.
  const shownRewayah = digitalKhattDataService.rewayah;
  const {units: shownUnits} = useRewayahVerseUnits(
    shownRewayah === 'hafs' ? null : shownRewayah,
  );
  const shown = useMemo<ShownVerses>(
    () => ({rewayah: shownRewayah, units: shownUnits}),
    [shownRewayah, shownUnits],
  );
  // @ai-end

  // Fade animation refs — if autoFocusSearch, start in search mode immediately
  const browseOpacity = useRef(
    new RNAnimated.Value(autoFocusSearch ? 0 : 1),
  ).current;
  const searchOpacity = useRef(
    new RNAnimated.Value(autoFocusSearch ? 1 : 0),
  ).current;

  // Auto-focus search input on mount when autoFocusSearch is true
  useEffect(() => {
    if (autoFocusSearch) {
      // Use InteractionManager-style delay to ensure the view is fully laid out
      const timer = setTimeout(() => {
        searchInputRef.current?.focus();
      }, 300);
      return () => clearTimeout(timer);
    }
  }, []);

  // Load search history when entering search mode
  const shouldLoadHistory = isSearchMode;
  useEffect(() => {
    if (!shouldLoadHistory) return;
    AsyncStorage.getItem(SEARCH_HISTORY_KEY).then(raw => {
      if (raw) {
        try {
          setSearchHistory(JSON.parse(raw));
        } catch {
          setSearchHistory([]);
        }
      }
    });
  }, [shouldLoadHistory]);

  const changeSortOption = useCallback(
    (option: SortOption) => {
      setSortOption(option);
      setBrowseSortOption(option);
    },
    [setBrowseSortOption],
  );

  // ──────────────────────────────────────────────────────────
  // Mode transitions
  // ──────────────────────────────────────────────────────────
  const enterSearchMode = useCallback(() => {
    setIsSearchMode(true);
    setTimeout(() => searchInputRef.current?.focus(), 100);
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
  }, [browseOpacity, searchOpacity]);

  const exitSearchMode = useCallback(() => {
    Keyboard.dismiss();
    if (autoFocusSearch) {
      // Came directly from search icon — go back to mushaf
      onClose();
      return;
    }
    setSearchQuery('');
    setIsSearchMode(false);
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
  }, [browseOpacity, searchOpacity, autoFocusSearch, onClose]);

  // Back handler — exit search or close overlay
  useEffect(() => {
    const sub = BackHandler.addEventListener('hardwareBackPress', () => {
      if (isSearchMode) {
        exitSearchMode();
        return true;
      }
      onClose();
      return true;
    });
    return () => sub.remove();
  }, [isSearchMode, exitSearchMode, onClose]);

  // ──────────────────────────────────────────────────────────
  // Search history management
  // ──────────────────────────────────────────────────────────
  const addToHistory = useCallback(
    async (item: SearchHistoryItem) => {
      // The same surah, page, juz or verse: a verse is its Hafs number, or
      // its anchor and rewayah, so two verses of one surah are two entries.
      // A juz is the same juz whichever page edition stored it, and a page
      // the same where both open in the edition shown: one row each.
      const samePlace = (h: SearchHistoryItem): boolean => {
        if (item.type === 'juz') return h.juz === item.juz;
        if (item.type === 'page' && h.page && item.page) {
          return (
            historyPageIn(h, h.page, pageEdition) ===
            historyPageIn(item, item.page, pageEdition)
          );
        }
        return h.page === item.page && h.juz === item.juz;
      };
      const deduped = searchHistory.filter(
        h =>
          !(
            h.type === item.type &&
            h.surahId === item.surahId &&
            samePlace(h) &&
            h.verse === item.verse &&
            h.anchor === item.anchor &&
            h.rewayah === item.rewayah
          ),
      );
      const updated = [item, ...deduped].slice(0, MAX_HISTORY);
      setSearchHistory(updated);
      await AsyncStorage.setItem(SEARCH_HISTORY_KEY, JSON.stringify(updated));
    },
    [searchHistory, pageEdition],
  );

  const clearHistory = useCallback(async () => {
    setSearchHistory([]);
    await AsyncStorage.setItem(SEARCH_HISTORY_KEY, JSON.stringify([]));
  }, []);

  // ──────────────────────────────────────────────────────────
  // Search results
  // ──────────────────────────────────────────────────────────
  const searchResults = useMemo(
    () =>
      parseSearchQuery(
        searchQuery,
        surahStartPages,
        pageToSurah,
        shown,
        pageEdition,
      ),
    [searchQuery, surahStartPages, pageToSurah, shown, pageEdition],
  );

  // The Quran text search (the Hafs text), after typing pauses. Commands
  // above stay instant; a page, juz or verse number is not a Quran query.
  // Its index opens when search mode starts, before the first query. What a
  // Quran query is comes from the search's outcome (the data service parses
  // it once): a root query lists the root's words only, as in the Search tab.
  useEffect(() => {
    if (isSearchMode) prefetchQuranSearch();
  }, [isSearchMode]);
  const [quranQuery, setQuranQuery] = useState('');
  useEffect(() => {
    const timer = setTimeout(
      () => setQuranQuery(searchQuery),
      QURAN_SEARCH_DEBOUNCE_MS,
    );
    return () => clearTimeout(timer);
  }, [searchQuery]);
  // Idle for a command or a name: the hook asks the service only for Quran
  // queries.
  const quranState = useQuranSearch(quranQuery, {enabled: isSearchMode});
  // The commands show at once, except for a query whose answer may be a
  // root (ر ح م): they wait for the search of the query as typed, and a
  // root answer hides them, so they never show only to go.
  const commandsShown = showsOwnRows(
    quranQuery === searchQuery ? quranState : NOT_SEARCHED_YET,
    mayBeRootQuery(searchQuery),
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
  const quranRows = useMemo(
    () =>
      quranResultRows(quranState, {
        shown: paging.shown,
        selectedLemma: paging.lemma,
        hafsNote: shown.rewayah !== 'hafs',
        query: quranQuery,
        includeEmpty: false,
      }),
    [quranState, paging.shown, paging.lemma, shown.rewayah, quranQuery],
  );
  // A command shows no Ayahs rows (none left from an earlier query); a
  // Quran query shows "Searching" until its first results arrive, and a
  // root query the root's words without the command results.
  const typedQuranQuery = isQuranQuery(searchQuery);
  // @ai-start
  // Quran Foundation search events: the search on screen, sent once the
  // person opens a result or leaves the search.
  const qfFound = quranSearchFound(quranState);
  const qfCommands =
    commandsShown || !typedQuranQuery ? searchResults.length : 0;
  useEffect(() => {
    qfSearch.update(
      searchQuery,
      [
        'surahs',
        'verses',
        'pages',
        'juz',
        ...(qfFound.searched ? [qfFound.searched] : []),
      ],
      qfCommands + qfFound.count,
    );
  }, [qfSearch, searchQuery, qfCommands, qfFound.searched, qfFound.count]);
  useEffect(() => {
    if (!isSearchMode) qfSearch.left();
  }, [qfSearch, isSearchMode]);
  useEffect(() => () => qfSearch.left(), [qfSearch]);
  // @ai-end
  const listData = useMemo<SearchListItem[]>(() => {
    if (!typedQuranQuery) return searchResults;
    const waiting = quranQuery !== searchQuery && quranRows.length === 0;
    const commands = commandsShown ? searchResults : [];
    return [...commands, ...(waiting ? [QURAN_LOADING_ROW] : quranRows)];
  }, [
    typedQuranQuery,
    searchResults,
    quranQuery,
    searchQuery,
    quranRows,
    commandsShown,
  ]);
  // A new query starts its results at the top, where the best matches are,
  // not at the offset the last query was scrolled to.
  const resultsListRef = useRef<FlatList<SearchListItem>>(null);
  useEffect(() => {
    resultsListRef.current?.scrollToOffset({offset: 0, animated: false});
  }, [searchQuery]);

  // @ai-start
  // Opens a verse of the rewayah on screen on its page (the page of the
  // Hafs verse holding its first word, or `page`); its surah when no page
  // is known.
  const navigateToTarget = useCallback(
    (target: VerseTarget, surahId: number, page?: number) => {
      const versePage =
        page ?? digitalKhattDataService.getPageForVerse(target.pageVerseKey);
      if (!versePage) {
        onNavigateToSurah(surahId);
      } else if (target.rewayah === 'hafs') {
        onNavigateToVerse(target.verseKey, versePage);
      } else {
        onNavigateToVerse(target.verseKey, versePage, target.rewayah);
      }
    },
    [onNavigateToSurah, onNavigateToVerse],
  );

  // Opens the page of a Hafs verse when no verse can be named yet.
  const navigateToHafsPage = useCallback(
    (hafsKey: string, surahId: number) => {
      const versePage = digitalKhattDataService.getPageForVerse(hafsKey);
      if (versePage) onNavigateToPage(versePage);
      else onNavigateToSurah(surahId);
    },
    [onNavigateToPage, onNavigateToSurah],
  );
  // @ai-end

  const handleResultPress = useCallback(
    (item: SearchResultItem) => {
      Keyboard.dismiss();
      // @ai-start
      if (item.type === 'surah')
        qfSearch.opened('surah', String(item.surah.id));
      else if (item.type === 'verse')
        qfSearch.opened(
          'verse',
          item.target.rewayah === 'hafs'
            ? `${item.surahId}:${item.verse}`
            : qfAyahKey(item.target.anchor),
        );
      else if (item.type === 'page') qfSearch.opened('page', String(item.page));
      else qfSearch.opened('juz', String(item.juz));
      // @ai-end
      const historyItem: SearchHistoryItem = {
        type: item.type,
        label: item.primary,
        timestamp: Date.now(),
      };

      switch (item.type) {
        case 'surah':
          historyItem.surahId = item.surah.id;
          addToHistory(historyItem);
          onNavigateToSurah(item.surah.id);
          break;
        case 'verse': {
          historyItem.surahId = item.surahId;
          // @ai-start
          // Hafs: the entry of before. Another rewayah: the verse's anchor
          // and rewayah, and a label that says whose numbering it is.
          if (item.target.rewayah === 'hafs') {
            historyItem.verse = item.verse;
          } else {
            historyItem.anchor = item.target.anchor;
            historyItem.rewayah = item.target.rewayah;
            historyItem.label = verseHistoryLabel(item.target, item.primary);
          }
          addToHistory(historyItem);
          navigateToTarget(item.target, item.surahId);
          // @ai-end
          break;
        }
        case 'page':
          historyItem.page = item.page;
          Object.assign(historyItem, editionParams(pageEdition));
          addToHistory(historyItem);
          onNavigateToPage(item.page);
          break;
        case 'juz':
          historyItem.juz = item.juz;
          historyItem.page = item.page;
          Object.assign(historyItem, editionParams(pageEdition));
          addToHistory(historyItem);
          onNavigateToPage(item.page);
          break;
      }
    },
    [
      addToHistory,
      onNavigateToPage,
      onNavigateToSurah,
      navigateToTarget,
      qfSearch,
      pageEdition,
    ], // @ai
  );

  // An ayah of the Quran search: its matched words flash, it is kept in the
  // history like a typed "N:M", and it opens in the rewayah on screen on the
  // page of its first matched word (that page while the verses load).
  const handleVersePress = useCallback(
    (hit: QuranVerseHit) => {
      Keyboard.dismiss();
      qfSearch.opened('verse', hit.verseKey); // @ai
      const positions = matchedPositions(hit);
      const first = positions[0] ?? 1;
      const [surah, ayah] = hit.verseKey.split(':').map(Number);
      const page = digitalKhattDataService.getPageForWord(hit.verseKey, first);
      useMushafWordFlashStore.getState().show(hit.verseKey, positions);
      const target = hitTarget(hit.verseKey, first, shown);
      if (!target) {
        if (page) onNavigateToPage(page);
        else onNavigateToSurah(surah);
        return;
      }
      const label = verseResultTexts(target, surahNameForId(surah)).primary;
      const historyItem: SearchHistoryItem = {
        type: 'verse',
        label,
        timestamp: Date.now(),
        surahId: surah,
      };
      if (target.rewayah === 'hafs') {
        historyItem.verse = ayah;
      } else {
        historyItem.anchor = target.anchor;
        historyItem.rewayah = target.rewayah;
        historyItem.label = verseHistoryLabel(target, label);
      }
      historyItem.flash = {verseKey: hit.verseKey, positions};
      addToHistory(historyItem);
      navigateToTarget(target, surah, page);
    },
    [
      shown,
      addToHistory,
      navigateToTarget,
      onNavigateToPage,
      onNavigateToSurah,
      qfSearch, // @ai
    ],
  );

  const quranRowAction = useMemo<Omit<QuranResultRowViewProps, 'row'>>(
    () => ({
      verseLabel: hit =>
        hitLabel(
          hit.verseKey,
          matchedPositions(hit)[0] ?? 1,
          shown,
          surahNameForId(Number(hit.verseKey.split(':')[0])),
        ),
      onVersePress: handleVersePress,
      onRootPress: root =>
        setSearchQuery(rootQuery(root.root, t('quranSearch.rootKeyword'))),
      onLemmaPress: lemma =>
        setQuranPaging({query: quranQuery, shown: QURAN_PAGE_SIZE, lemma}),
      onShowMore: () =>
        setQuranPaging({
          query: quranQuery,
          shown: paging.shown + QURAN_PAGE_SIZE,
          lemma: paging.lemma,
        }),
      inset: !inCard,
    }),
    [
      shown,
      handleVersePress,
      t,
      quranQuery,
      paging.shown,
      paging.lemma,
      inCard,
    ],
  );

  const handleHistoryPress = useCallback(
    (item: SearchHistoryItem) => {
      Keyboard.dismiss();
      // An ayah of the Quran search: its words flash again, and it opens on
      // the page of the first of them, as when it was found.
      const flash = item.flash?.positions.length ? item.flash : null;
      if (flash) {
        useMushafWordFlashStore
          .getState()
          .show(flash.verseKey, flash.positions);
      }
      const flashPage = flash
        ? digitalKhattDataService.getPageForWord(
            flash.verseKey,
            Math.min(...flash.positions),
          )
        : undefined;
      // @ai-start
      // A verse searched in another rewayah: the verse holding its anchor in
      // the rewayah on screen (the same verse when that is the rewayah it
      // was searched in), or its page while no verse can be named.
      if (item.anchor && item.surahId) {
        const target = anchorTarget(item.anchor, shown);
        if (target) navigateToTarget(target, item.surahId, flashPage);
        else {
          const [surah, ayah] = item.anchor.split(':');
          navigateToHafsPage(`${surah}:${ayah}`, item.surahId);
        }
        return;
      }
      // @ai-end
      if (item.surahId && item.verse) {
        const verseKey = `${item.surahId}:${item.verse}`;
        const versePage =
          flashPage ?? digitalKhattDataService.getPageForVerse(verseKey);
        if (versePage) {
          onNavigateToVerse(verseKey, versePage);
          return;
        }
      }
      if (item.page) {
        onNavigateToPage(historyPageIn(item, item.page, pageEdition));
      } else if (item.surahId) {
        onNavigateToSurah(item.surahId);
      }
    },
    [
      onNavigateToPage,
      onNavigateToSurah,
      onNavigateToVerse,
      // @ai-start
      shown,
      navigateToTarget,
      navigateToHafsPage,
      pageEdition,
      // @ai-end
    ],
  );

  // ──────────────────────────────────────────────────────────
  // Browse mode data
  // ──────────────────────────────────────────────────────────
  const {browseData, stickyIndices} = useMemo(() => {
    const sorted = [...SURAHS];
    switch (sortOption) {
      case 'asc':
        sorted.sort((a, b) => a.id - b.id);
        break;
      case 'desc':
        sorted.sort((a, b) => b.id - a.id);
        break;
      case 'revelation':
        sorted.sort((a, b) => a.revelation_order - b.revelation_order);
        break;
    }

    const items: BrowseItem[] = [];
    const stickies: number[] = [];
    const showJuzHeaders = sortOption === 'asc' || sortOption === 'desc';

    if (showJuzHeaders) {
      let currentJuz: number | null = null;
      for (const surah of sorted) {
        const juz = getJuzForSurah(surah.id);
        if (juz !== currentJuz) {
          currentJuz = juz;
          stickies.push(items.length);
          items.push({
            type: 'juz-header',
            juzName: getJuzName(juz),
            key: `juz-${juz}`,
          });
        }
        items.push({type: 'surah-row', surah, key: `surah-${surah.id}`});
      }
    } else {
      for (const surah of sorted) {
        items.push({type: 'surah-row', surah, key: `surah-${surah.id}`});
      }
    }

    return {browseData: items, stickyIndices: stickies};
  }, [sortOption]);

  const handleSurahPress = useCallback(
    (surah: Surah) => {
      Keyboard.dismiss();
      onNavigateToSurah(surah.id);
    },
    [onNavigateToSurah],
  );

  // @ai-start
  // A chip opens its bookmark as the Bookmarks list does: in the rewayah it
  // was saved in (restored first), with exactly its verse selected there
  // (the verse holding its anchor; Hafs: its Hafs verse, as before). Its
  // page when no verse can be named. Taps during a restore are ignored.
  const openingBookmarkRef = useRef(false);
  const handleBookmarkPress = useCallback(
    async (bookmark: VerseBookmark) => {
      Keyboard.dismiss();
      if (openingBookmarkRef.current) return;
      openingBookmarkRef.current = true;
      try {
        await restoreSavedRewayah(bookmark.rewayahId);
        // Read after the restore: the rewayah on screen may have changed.
        const rewayah = digitalKhattDataService.rewayah;
        // Its units are built after interactions, in chunks (right after a
        // restore they usually are not yet): wait for them, never build here.
        const units =
          rewayah === 'hafs'
            ? null
            : await rewayahVerseUnitsService.request(rewayah);
        const target = anchorTarget(bookmark.verseKey, {rewayah, units});
        if (target) navigateToTarget(target, bookmark.surahNumber);
        else {
          navigateToHafsPage(
            `${bookmark.surahNumber}:${bookmark.ayahNumber}`,
            bookmark.surahNumber,
          );
        }
      } finally {
        openingBookmarkRef.current = false;
      }
    },
    [navigateToTarget, navigateToHafsPage],
  );
  // @ai-end

  const handleChipPress = useCallback(
    (index: number, page: number) => {
      onResumeChain(index, page);
    },
    [onResumeChain],
  );

  const handleClearRecentReads = useCallback(() => {
    useMushafSettingsStore.getState().clearRecentPages();
  }, []);

  // ──────────────────────────────────────────────────────────
  // Browse mode renderers
  // ──────────────────────────────────────────────────────────
  const renderBrowseItem = useCallback(
    ({item}: FlashListRenderItemInfo<BrowseItem>) => {
      if (item.type === 'juz-header') {
        return (
          <View
            style={[
              styles.juzHeader,
              {backgroundColor: theme.colors.background},
            ]}>
            <Text
              style={[
                styles.juzHeaderText,
                {color: theme.colors.textSecondary},
              ]}>
              {item.juzName}
            </Text>
          </View>
        );
      }
      return (
        <SurahItem
          pressAction="read" // @ai
          item={item.surah}
          onPress={handleSurahPress}
        />
      );
    },
    [handleSurahPress, theme.colors],
  );

  const browseKeyExtractor = useCallback((item: BrowseItem) => item.key, []);

  const getItemType = useCallback((item: BrowseItem) => item.type, []);

  const SortBar = useMemo(
    () => (
      <View style={styles.sortBar}>
        <View style={styles.sortOptions}>
          {(['asc', 'desc', 'revelation'] as SortOption[]).map(option => {
            const isActive = sortOption === option;
            const iconName =
              option === 'asc'
                ? 'arrow-up'
                : option === 'desc'
                  ? 'arrow-down'
                  : 'calendar';
            const label =
              option === 'asc'
                ? t('search.sortAsc')
                : option === 'desc'
                  ? t('search.sortDesc')
                  : t('search.sortRevelation');
            return (
              <Pressable
                key={option}
                style={[
                  styles.sortButton,
                  isActive && {
                    backgroundColor: Color(theme.colors.text)
                      .alpha(0.1)
                      .toString(),
                  },
                ]}
                onPress={() => changeSortOption(option)}>
                <Feather
                  name={iconName}
                  size={ms(14)}
                  color={
                    isActive ? theme.colors.text : theme.colors.textSecondary
                  }
                />
                <Text
                  style={[
                    styles.sortButtonText,
                    {
                      color: isActive
                        ? theme.colors.text
                        : theme.colors.textSecondary,
                    },
                  ]}>
                  {label}
                </Text>
              </Pressable>
            );
          })}
        </View>
      </View>
    ),
    [sortOption, theme.colors, changeSortOption, t],
  );

  const BrowseListHeader = useMemo(
    () => (
      <View>
        <RecentReadChips
          recentPages={recentPages}
          pageEdition={pageEdition}
          textColor={theme.colors.text}
          secondaryColor={theme.colors.textSecondary}
          onPress={handleChipPress}
          onClear={handleClearRecentReads}
        />
        <BookmarkChips
          shownRewayah={shown.rewayah} // @ai
          onPress={handleBookmarkPress}
        />
        {SortBar}
      </View>
    ),
    [
      recentPages,
      theme.colors,
      handleBookmarkPress,
      handleChipPress,
      handleClearRecentReads,
      SortBar,
      shown, // @ai
      pageEdition, // @ai
    ],
  );

  // ──────────────────────────────────────────────────────────
  // Search mode renderers
  // ──────────────────────────────────────────────────────────
  const renderSearchResult = useCallback(
    ({item}: ListRenderItemInfo<SearchListItem>) =>
      isQuranRow(item) ? (
        <QuranResultRowView row={item} {...quranRowAction} />
      ) : (
        <SearchResultRow
          item={item}
          textColor={theme.colors.text}
          secondaryColor={theme.colors.textSecondary}
          onPress={() => handleResultPress(item)}
        />
      ),
    [theme.colors, handleResultPress, quranRowAction],
  );

  const isQueryEmpty = searchQuery.trim().length === 0;

  // ──────────────────────────────────────────────────────────
  // Render
  // ──────────────────────────────────────────────────────────

  // Unified two-layer layout with animated browse/search transitions
  return (
    <View
      style={[
        inCard ? styles.cardContainer : styles.container,
        {
          backgroundColor: theme.colors.background,
          paddingTop: topInset,
        },
      ]}>
      {/* ============================================================ */}
      {/* Browse Mode — always mounted, hidden via opacity              */}
      {/* ============================================================ */}
      <RNAnimated.View
        style={[styles.modeContainer, {opacity: browseOpacity}]}
        pointerEvents={isSearchMode ? 'none' : 'auto'}>
        {/* Header: back button + inactive search bar */}
        <View style={styles.browseHeader}>
          <Pressable
            style={({pressed}) => [
              styles.backButton,
              {opacity: pressed ? 0.3 : 0.6},
            ]}
            onPress={onClose}
            hitSlop={8}
            accessibilityRole="button"
            accessibilityLabel={t('common:actions.close')}>
            <Feather
              name={inCard ? 'x' : 'chevron-left'}
              size={ms(20)}
              color={theme.colors.text}
              style={inCard ? undefined : flipX}
            />
          </Pressable>
          <Pressable style={styles.searchBarTap} onPress={enterSearchMode}>
            <SearchInput
              value=""
              onChangeText={() => {}}
              placeholder={t('search.placeholder')}
              showCancelButton={false}
              editable={false}
              pointerEvents="none"
              iconColor={theme.colors.textSecondary}
              iconOpacity={0.25}
              placeholderTextColor={Color(theme.colors.text)
                .alpha(0.35)
                .toString()}
              textColor={theme.colors.text}
              backgroundColor={Color(theme.colors.text).alpha(0.04).toString()}
              borderColor={Color(theme.colors.text).alpha(0.06).toString()}
              containerStyle={styles.searchBarContainer}
              style={styles.searchBarInput}
            />
          </Pressable>
        </View>

        {/* Surah list with sticky juz headers */}
        <FlashList
          data={browseData}
          renderItem={renderBrowseItem}
          ListHeaderComponent={BrowseListHeader}
          keyExtractor={browseKeyExtractor}
          getItemType={getItemType}
          stickyHeaderIndices={stickyIndices}
          showsVerticalScrollIndicator={false}
          keyboardShouldPersistTaps="handled"
          keyboardDismissMode="on-drag"
          contentContainerStyle={styles.listContent}
          drawDistance={ms(300)}
        />
      </RNAnimated.View>

      {/* ============================================================ */}
      {/* Search Mode — always mounted, hidden via opacity              */}
      {/* ============================================================ */}
      <RNAnimated.View
        style={[
          styles.modeContainer,
          styles.modeOverlay,
          {
            opacity: searchOpacity,
            backgroundColor: theme.colors.background,
            paddingTop: topInset,
          },
        ]}
        pointerEvents={isSearchMode ? 'auto' : 'none'}>
        {/* Active search input with cancel */}
        <SearchInput
          ref={searchInputRef}
          value={searchQuery}
          onChangeText={setSearchQuery}
          onCancel={exitSearchMode}
          placeholder={t('search.placeholder')}
          showCancelButton={true}
          autoFocus={autoFocusSearch}
          iconColor={theme.colors.textSecondary}
          textColor={theme.colors.text}
          backgroundColor={Color(theme.colors.text).alpha(0.04).toString()}
          borderColor={Color(theme.colors.text).alpha(0.06).toString()}
          keyboardAppearance={isDarkMode ? 'dark' : 'light'}
        />

        {isQueryEmpty ? (
          // Empty query: show history or empty state
          <ScrollView
            showsVerticalScrollIndicator={false}
            keyboardShouldPersistTaps="handled"
            contentContainerStyle={styles.searchContent}>
            {searchHistory.length > 0 ? (
              <View>
                <View style={styles.historyHeader}>
                  <Text
                    style={[styles.historyTitle, {color: theme.colors.text}]}>
                    {t('search.recentSearches')}
                  </Text>
                  <Pressable onPress={clearHistory}>
                    <Text
                      style={[
                        styles.historyClear,
                        {color: theme.colors.textSecondary},
                      ]}>
                      {t('common:actions.clear')}
                    </Text>
                  </Pressable>
                </View>
                {searchHistory.map((item, index) => (
                  <HistoryRow
                    key={`${item.type}-${item.label}-${index}`}
                    item={item}
                    label={historyRowLabel(item, pageEdition, shown.rewayah)} // @ai
                    textColor={theme.colors.text}
                    secondaryColor={theme.colors.textSecondary}
                    onPress={() => handleHistoryPress(item)}
                  />
                ))}
              </View>
            ) : (
              <View style={styles.emptyState}>
                <Feather
                  name="search"
                  size={ms(36)}
                  color={Color(theme.colors.textSecondary)
                    .alpha(0.12)
                    .toString()}
                />
                <Text
                  style={[
                    styles.emptyTitle,
                    {
                      color: Color(theme.colors.textSecondary)
                        .alpha(0.35)
                        .toString(),
                    },
                  ]}>
                  {t('search.emptyTitle')}
                </Text>
                <Text
                  style={[
                    styles.emptySubtitle,
                    {
                      color: Color(theme.colors.textSecondary)
                        .alpha(0.2)
                        .toString(),
                    },
                  ]}>
                  {t('search.emptySubtitle')}
                </Text>
              </View>
            )}
          </ScrollView>
        ) : (
          // With query: show results
          <FlatList<SearchListItem>
            ref={resultsListRef}
            data={listData}
            renderItem={renderSearchResult}
            keyExtractor={(item, index) =>
              isQuranRow(item)
                ? item.key
                : `${item.type}-${item.primary}-${index}`
            }
            showsVerticalScrollIndicator={false}
            keyboardShouldPersistTaps="handled"
            keyboardDismissMode="on-drag"
            contentContainerStyle={styles.searchContent}
            ListEmptyComponent={
              <View style={styles.emptyState}>
                <Feather
                  name="search"
                  size={ms(36)}
                  color={Color(theme.colors.textSecondary)
                    .alpha(0.12)
                    .toString()}
                />
                <Text
                  style={[
                    styles.emptyTitle,
                    {
                      color: Color(theme.colors.textSecondary)
                        .alpha(0.35)
                        .toString(),
                    },
                  ]}>
                  {t('common:status.noResults')}
                </Text>
                {typedQuranQuery && (
                  <Text
                    style={[
                      styles.emptySubtitle,
                      {
                        color: Color(theme.colors.textSecondary)
                          .alpha(0.2)
                          .toString(),
                      },
                    ]}>
                    {t('quranSearch.noAyahsHint')}
                  </Text>
                )}
              </View>
            }
          />
        )}
      </RNAnimated.View>
    </View>
  );
};
// @ai-end

export default MushafSearchView;

// ============================================================================
// Styles
// ============================================================================

// @ai-start
const styles = StyleSheet.create({
  container: {
    ...StyleSheet.absoluteFill,
    zIndex: 20,
  },
  cardContainer: {
    flex: 1,
  },
  modeContainer: {
    flex: 1,
  },
  modeOverlay: {
    ...StyleSheet.absoluteFill,
    zIndex: 1,
  },

  // Browse header
  browseHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingTop: ms(10),
    paddingBottom: ms(6),
    paddingHorizontal: ms(12),
    gap: ms(4),
  },
  backButton: {
    width: 44,
    height: 44,
    justifyContent: 'center',
    alignItems: 'center',
  },
  searchBarTap: {
    flex: 1,
  },
  searchBarContainer: {
    paddingHorizontal: 0,
    paddingVertical: 0,
  },
  searchBarInput: {
    height: ms(42),
  },

  // Section labels (uppercase editorial)
  sectionLabel: {
    fontSize: ms(10.5),
    fontFamily: 'Manrope-SemiBold',
    letterSpacing: latinLetterSpacing(1.0),
    textTransform: 'uppercase',
    marginBottom: ms(8),
    marginTop: ms(12),
    paddingHorizontal: ms(16),
  },

  // Recently Read chips
  chipsScroll: {
    paddingHorizontal: ms(16),
    gap: ms(8),
  },
  chip: {
    paddingVertical: ms(10),
    paddingHorizontal: ms(14),
    borderRadius: ms(10),
    borderWidth: 1,
  },
  chipName: {
    fontSize: ms(13),
    fontFamily: 'Manrope-SemiBold',
  },
  chipPage: {
    fontSize: ms(11),
    fontFamily: 'Manrope-Medium',
    marginTop: ms(2),
  },

  // Sort bar
  sortBar: {
    paddingHorizontal: ms(16),
    paddingTop: ms(12),
    paddingBottom: ms(4),
  },
  sortOptions: {
    flexDirection: 'row',
    alignItems: 'center',
  },
  sortButton: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingHorizontal: ms(8),
    paddingVertical: ms(6),
    borderRadius: ms(16),
    marginRight: ms(8),
  },
  sortButtonText: {
    fontSize: ms(12),
    fontFamily: 'Manrope-SemiBold',
    marginLeft: ms(4),
  },

  // Juz headers
  juzHeader: {
    paddingHorizontal: ms(16),
    paddingTop: ms(14),
    paddingBottom: ms(6),
  },
  juzHeaderText: {
    fontSize: ms(12),
    fontFamily: 'Manrope-SemiBold',
    textTransform: 'uppercase',
    letterSpacing: latinLetterSpacing(0.8),
  },

  // Recent Read chips
  recentReadContainer: {
    paddingTop: ms(4),
  },
  recentReadHeader: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingRight: ms(16),
    marginBottom: ms(8),
  },
  recentClearBtn: {
    paddingVertical: ms(4),
    paddingHorizontal: ms(4),
  },
  recentClearText: {
    fontSize: ms(12),
    fontFamily: 'Manrope-SemiBold',
  },

  listContent: {
    paddingBottom: ms(40),
  },

  // Search mode
  searchContent: {
    paddingTop: ms(8),
    paddingBottom: ms(40),
  },

  // Search history
  historyHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: ms(16),
    marginBottom: ms(12),
  },
  historyTitle: {
    fontSize: ms(17),
    fontFamily: 'Manrope-Bold',
  },
  historyClear: {
    fontSize: ms(13),
    fontFamily: 'Manrope-SemiBold',
  },

  // History rows
  historyRow: {
    flexDirection: 'row',
    alignItems: 'center',
    height: ms(48),
    paddingHorizontal: ms(16),
    gap: ms(14),
  },
  historyText: {
    flex: 1,
    fontSize: ms(15),
    fontFamily: 'Manrope-Medium',
  },

  // Search result rows
  resultRow: {
    flexDirection: 'row',
    alignItems: 'center',
    height: ms(52),
    paddingHorizontal: ms(16),
    gap: ms(14),
  },
  resultTextContainer: {
    flex: 1,
    justifyContent: 'center',
    gap: ms(2),
  },
  resultPrimary: {
    fontSize: ms(15),
    fontFamily: 'Manrope-Medium',
  },
  resultSecondary: {
    fontSize: ms(12),
    fontFamily: 'Manrope-Regular',
  },

  // Empty state
  emptyState: {
    alignItems: 'center',
    justifyContent: 'center',
    paddingTop: '35%',
    gap: ms(5),
  },
  emptyTitle: {
    fontSize: ms(15),
    fontFamily: 'Manrope-SemiBold',
    marginTop: ms(14),
  },
  emptySubtitle: {
    fontSize: ms(12.5),
    fontFamily: 'Manrope-Medium',
  },
});
// @ai-end
