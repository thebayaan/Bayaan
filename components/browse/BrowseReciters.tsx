// @ai-generated
/**
 * Browse › All reciters: a screen for choosing a reciter by ear. Home
 * suggests what to listen to and the Search tab finds anything by name;
 * here every reciter is listed A–Z (or as small cards), the common rewayat
 * filter in one tap, and each reciter's ••• opens, shares, plays or
 * shuffles everything they recorded, or adds them to favourites.
 * Opened for a surah ("Choose a reciter"), it lists only the reciters who
 * have it, puts your own first, and a tap plays the surah.
 */
import React, {
  useCallback,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import {
  Keyboard,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  View,
  useWindowDimensions,
} from 'react-native';
import type {LayoutChangeEvent, ViewInstance} from 'react-native';
import {FlashList, type FlashListRef} from '@shopify/flash-list';
import {Feather, MaterialIcons} from '@expo/vector-icons';
import {SymbolView} from 'expo-symbols';
import Color from 'color';
import {useNavigation, useRouter} from 'expo-router';
import {useHeaderHeight} from 'expo-router/react-navigation';
import {useTranslation} from 'react-i18next';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {RECITERS, type Reciter, type Rewayat} from '@/data/reciterData';
import {getRewayatPersonLabel, resolveRewayatName} from '@/data/rewayat';
import {
  getQari,
  getQariLabel,
  getNarratorLabel,
  resolveRewayahFromName,
  type RewayahId,
} from '@/services/rewayah/RewayahIdentity';
import {getReciterDisplayName} from '@/i18n/format';
import {getLocalReciterImage} from '@/utils/reciterImageLookup';
import {useFavoriteReciters} from '@/hooks/useFavoriteReciters';
import {usePlayerActions} from '@/hooks/usePlayerActions';
import {useSettings} from '@/hooks/useSettings';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {useDownloadStore} from '@/services/player/store/downloadStore';
import {getSurahById} from '@/services/dataService';
import {createTracksForReciter} from '@/utils/track';
import {pickRewayatId, sortRewayat} from '@/utils/rewayatPreference';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useReciterProfilePathname} from '@/hooks/useTabReciterPath';
import {useResponsive} from '@/hooks/useResponsive';
import {USE_GLASS} from '@/hooks/useGlassProps';
import branding from '@/config/branding';
import Header from '@/components/Header';
import {tintedHeaderRight} from '@/components/TintedHeader';
import {SearchIcon} from '@/components/ActionIcons';
import {NativeMenu} from '@/components/native/NativeMenu';
import {nativeMenusAvailable} from '@/components/native/nativeMenus';
import type {NativeMenuEntry} from '@/components/native/menuTypes';
import {
  SearchHeader,
  useHideHeaderWhileSearching,
} from '@/components/search/SearchHeader'; // @ai
import {SearchEmptyState} from '@/components/search/SearchEmptyState';
import {getReciterCollection} from '@/data/reciterCollections';
import {
  PANEL_MARGIN,
  PANEL_ROW_PADDING,
} from '@/components/collection/CollectionPanel';
import {
  GROUPED_HEADER_GAP,
  GROUPED_SECTION_GAP,
  groupedHeaderStyle,
} from '@/components/settings/SettingsList';
import {useCollectionViewPref} from '@/store/collectionViewStore';
import {showSheet} from '@/components/sheets/sheetControl';
import {usePlayerStore} from '@/services/player/store/playerStore';
import {reciterShareUrl, shareUrl} from '@/utils/shareUtils';
import {shuffleArray} from '@/utils/arrayUtils';
import {
  CARD_GAP,
  ReciterCard,
  ReciterPanelRow,
  type ReciterItemProps,
} from './ReciterBrowseItems';
import {AlphabetRail, RAIL_GUTTER} from './AlphabetRail';
import {
  CHIP_REWAYAT,
  LETTERS_FROM,
  buildBrowseItems,
  filterReciters,
  isByPeople,
  letterSections,
  reciterLine,
  rewayahChipLabel,
  rewayahCounts,
  type BrowseItem,
  type BrowseSection,
  type BrowseSort,
  type RewayahPeople,
} from './reciterBrowseModel';

/** The rewayah chip row: 8 above, a 32pt chip, 4 below. */
const CHIPS_HEIGHT = moderateScale(44);
/** Card width the column count aims for. */
const CARD_MIN_WIDTH = moderateScale(104);

interface BrowseRecitersProps {
  theme: Theme;
  onBack: () => void;
  surahId?: number;
  title?: string;
  /** Opens filtered to a rewayah (Home's "Explore by rewayah" cards). */
  initialTeacher?: string;
  initialStudent?: string;
  /**
   * RFC-012: tiles can open the list with only reciters that have a photo.
   * Applies only when `has-photo` is in `branding.searchFilters`.
   */
  initialHasPhoto?: boolean;
  /** RFC-024: opens filtered to a canonical RewayahId directly. */
  initialRewayah?: RewayahId | null;
  /** RFC-024: `view=favorites` opens filtered to favourite reciters. */
  initialFavoritesOnly?: boolean;
  /** RFC-024: `collection=<id>` opens filtered to a curated Home reciter collection. */
  initialCollection?: string;
}

/** The rewayah a Home "Explore by rewayah" card names, by teacher/student. */
function rewayahFromPeople(
  teacher?: string,
  student?: string,
): RewayahId | null {
  if (!teacher) return null;
  for (const reciter of RECITERS) {
    for (const rewaya of reciter.rewayat) {
      const entry = rewaya.name ? resolveRewayatName(rewaya.name) : undefined;
      if (!entry || entry.teacher !== teacher) continue;
      if (student && entry.student !== student) continue;
      const id = resolveRewayahFromName(rewaya.name);
      if (id) return id;
    }
  }
  return null;
}

function recordingFor(
  reciter: Reciter,
  rewayah: RewayahId | null,
  people: RewayahPeople | null,
  surahId?: number,
): Rewayat | undefined {
  if (!rewayah && !people) return undefined;
  return reciter.rewayat.find(
    r =>
      (rewayah
        ? resolveRewayahFromName(r.name) === rewayah
        : !!people && isByPeople(r, people)) &&
      (surahId === undefined || r.surah_list?.includes(surahId)),
  );
}

export default function BrowseReciters({
  theme,
  onBack,
  surahId,
  title,
  initialTeacher,
  initialStudent,
  initialHasPhoto = false,
  initialRewayah,
  initialFavoritesOnly = false,
  initialCollection,
}: BrowseRecitersProps) {
  const router = useRouter();
  const navigation = useNavigation();
  const profilePathname = useReciterProfilePathname();
  const {t} = useTranslation(['home', 'common', 'sheets']);
  // @ai-start
  const {updateQueue, toggleShuffle} = usePlayerActions(
    profilePathname === '/(tabs)/(b.search)/reciter/[id]' ? 'search' : 'home',
  );
  // @ai-end
  const startNewChain = useRecentlyPlayedStore(s => s.startNewChain);
  const {setReciterPreference} = useSettings();
  const insets = useSafeAreaInsets();
  const bottomInset = useBottomInset();
  const {isTablet} = useResponsive();
  const {width: windowWidth, height: windowHeight} = useWindowDimensions();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const pickingRef = useRef(false);
  const listRef = useRef<FlashListRef<BrowseItem>>(null);
  const headerHeight = useHeaderHeight();

  // ── Filters, view and sort ────────────────────────────────────────────
  const [query, setQuery] = useState('');
  const [searching, setSearching] = useState(false);
  const [rewayah, setRewayah] = useState<RewayahId | null>(
    () => initialRewayah ?? rewayahFromPeople(initialTeacher, initialStudent),
  );
  // A card with no canonical rewayah id (the combined Ruwais and Rawh)
  // filters by its teacher and student instead.
  const [people, setPeople] = useState<RewayahPeople | null>(() =>
    rewayah === null && initialTeacher
      ? {teacher: initialTeacher, student: initialStudent}
      : null,
  );
  // A chip replaces the card's teacher and student filter.
  const toggleRewayah = useCallback((id: RewayahId) => {
    setPeople(null);
    setRewayah(current => (current === id ? null : id));
  }, []);
  const showAllRewayat = useCallback(() => {
    setPeople(null);
    setRewayah(null);
  }, []);
  const [completeOnly, setCompleteOnly] = useState(false);
  const [downloadedOnly, setDownloadedOnly] = useState(false);
  const [favoritesOnly, setFavoritesOnly] = useState(initialFavoritesOnly);
  const hasPhotoOnly =
    initialHasPhoto && !!branding.searchFilters?.includes('has-photo');
  const {
    view: storedView,
    sort: storedSort,
    setView,
    setSort,
  } = useCollectionViewPref('browseReciters');
  const view = storedView === 'grid' ? 'cards' : 'list';
  const sort: BrowseSort = storedSort === 'recent' ? 'recent' : 'name';

  const stopSearching = useCallback(() => {
    setSearching(false);
    setQuery('');
    Keyboard.dismiss();
  }, []);
  useHideHeaderWhileSearching(searching); // @ai

  const clearFilters = useCallback(() => {
    showAllRewayat();
    setCompleteOnly(false);
    setDownloadedOnly(false);
    setFavoritesOnly(false);
    setQuery('');
  }, [showAllRewayat]);

  // ── Data ──────────────────────────────────────────────────────────────
  const {favoriteReciters, isFavoriteReciter, toggleFavorite} =
    useFavoriteReciters();
  const favoriteIds = useMemo(
    () => new Set(favoriteReciters.map(r => r.id)),
    [favoriteReciters],
  );
  const downloads = useDownloadStore(s => s.downloads);
  const downloadedIds = useMemo(
    () =>
      new Set(
        downloads.filter(d => d.status === 'completed').map(d => d.reciterId),
      ),
    [downloads],
  );
  const downloadedUnitSurahs = useMemo(() => {
    const set = new Set<string>();
    for (const d of downloads) {
      if (d.status === 'completed' && d.rewayatId && d.surahId) {
        set.add(`${d.rewayatId}:${Number(d.surahId)}`);
      }
    }
    return set;
  }, [downloads]);

  // Reciters the screen can show at all (a surah or collection narrows it).
  const pool = useMemo(() => {
    let list: Reciter[] = RECITERS;
    if (initialCollection) {
      const colReciters = getReciterCollection(
        initialCollection as Parameters<typeof getReciterCollection>[0],
      );
      if (colReciters.length > 0) list = colReciters;
    }
    if (surahId) {
      list = list.filter(r =>
        r.rewayat.some(rewaya => rewaya.surah_list?.includes(surahId)),
      );
    }
    if (hasPhotoOnly) {
      list = list.filter(r => !!r.image_url || !!getLocalReciterImage(r.name));
    }
    return list;
  }, [initialCollection, surahId, hasPhotoOnly]);

  const reciters = useMemo(
    () =>
      filterReciters(
        pool,
        {
          query: searching ? query : '',
          rewayah,
          people,
          completeOnly,
          downloadedOnly,
          downloadedIds,
          downloadedUnitSurahs,
          surahId,
          favoritesOnly,
          favoriteIds,
        },
        sort,
      ),
    [
      pool,
      searching,
      query,
      rewayah,
      people,
      completeOnly,
      downloadedOnly,
      downloadedIds,
      downloadedUnitSurahs,
      surahId,
      favoritesOnly,
      favoriteIds,
      sort,
    ],
  );

  // ── Rewayah chips ─────────────────────────────────────────────────────
  const allRewayat = useMemo(
    () => rewayahCounts(pool, surahId),
    [pool, surahId],
  );
  const chipRewayat = useMemo(() => {
    // Android has no native menu for "More", so every rewayah is a chip.
    const top = nativeMenusAvailable
      ? allRewayat.slice(0, CHIP_REWAYAT)
      : allRewayat;
    const ids = top.map(r => r.id);
    if (rewayah && !ids.includes(rewayah)) ids.push(rewayah);
    return ids;
  }, [allRewayat, rewayah]);
  const moreRewayat = useMemo(
    () =>
      nativeMenusAvailable ? allRewayat.slice(CHIP_REWAYAT).map(r => r.id) : [],
    [allRewayat],
  );
  const moreEntries = useMemo<NativeMenuEntry[]>(() => {
    const groups = new Map<string, RewayahId[]>();
    for (const id of moreRewayat) {
      const qari = getQari(id);
      groups.set(qari, [...(groups.get(qari) ?? []), id]);
    }
    return [...groups].map(([qari, ids]) => ({
      id: `qari:${qari}`,
      // Headings start with a capital ("Al-Kisa'i", not "al-Kisa'i"). @ai
      title: capitalise(
        getQariLabel(qari as Parameters<typeof getQariLabel>[0]),
      ),
      items: ids.map(id => ({
        id: `rewayah:${id}`,
        title: getNarratorLabel(id),
        checked: rewayah === id,
      })),
    }));
  }, [moreRewayat, rewayah]);

  // ── Sections and list items ───────────────────────────────────────────
  const isSearch = searching && query.trim().length > 0;
  const byLetter =
    !isSearch && sort === 'name' && reciters.length >= LETTERS_FROM;
  const sections = useMemo<BrowseSection[]>(() => {
    const list = letterSections(reciters, byLetter);
    if (!surahId || isSearch) return list;
    // Choosing for a surah: your favourites that have it come first.
    const shown = new Set(reciters.map(r => r.id));
    const yours = favoriteReciters
      .filter(f => shown.has(f.id))
      .map(f => reciters.find(r => r.id === f.id)!)
      .filter(Boolean);
    if (yours.length === 0) return list;
    return [
      {key: 'yours', title: t('browse.yourReciters'), reciters: yours},
      ...list.map(section =>
        section.title ? section : {...section, title: t('browse.reciters')},
      ),
    ];
  }, [reciters, byLetter, surahId, isSearch, favoriteReciters, t]);

  const pageMargin = isTablet ? moderateScale(24) : PANEL_MARGIN;
  // Beside the iPad sidebar this screen is narrower than the window, so the
  // grid is sized from what the screen measures.
  const [paneWidth, setPaneWidth] = useState(0);
  const gridWidth = paneWidth || windowWidth;
  const columns = Math.max(
    3,
    Math.floor(
      (gridWidth - pageMargin * 2 + CARD_GAP) / (CARD_MIN_WIDTH + CARD_GAP),
    ),
  );
  const cardWidth =
    (gridWidth - pageMargin * 2 - CARD_GAP * (columns - 1)) / columns;
  const items = useMemo(
    () => buildBrowseItems(sections, view, columns),
    [sections, view, columns],
  );
  const letters = useMemo(
    () =>
      byLetter && view === 'list'
        ? sections.filter(s => s.letter).map(s => s.letter!)
        : [],
    [byLetter, view, sections],
  );

  const jumpToLetter = useCallback(
    (letter: string) => {
      const index = items.findIndex(
        item => item.type === 'header' && item.letter === letter,
      );
      // With the glass header the list scrolls under it, so a section's
      // letter would land behind the header without this offset.
      if (index >= 0) {
        listRef.current?.scrollToIndex({
          index,
          animated: false,
          viewOffset: USE_GLASS ? -headerHeight : 0,
        });
      }
    },
    [items, headerHeight],
  );

  // ── Opening and picking ───────────────────────────────────────────────
  const handleReciterPress = useCallback(
    async (reciter: Reciter) => {
      Keyboard.dismiss();
      const match = recordingFor(reciter, rewayah, people, surahId);
      if (match?.id) setReciterPreference(reciter.id, match.id);

      if (!surahId) {
        router.push({
          pathname: profilePathname,
          params: {id: reciter.id, ...(match?.id ? {rewayatId: match.id} : {})},
        });
        return;
      }
      // One pick closes this screen once, without waiting for the audio:
      // a second tap or the user's own Back used to pop an extra screen.
      if (pickingRef.current) return;
      pickingRef.current = true;
      try {
        const surah = getSurahById(surahId);
        const rewayatId = pickRewayatId(
          reciter.rewayat,
          [match?.id, useSettings.getState().reciterPreferences[reciter.id]],
          surahId,
        );
        if (!surah || !rewayatId) {
          pickingRef.current = false;
          return;
        }
        const tracks = await createTracksForReciter(
          reciter,
          [surah],
          rewayatId,
        );
        startNewChain(reciter, surah, 0, 0, rewayatId);
        router.back();
        // Not awaited: it starts playback once the audio has loaded and
        // reports a failed load on its own.
        updateQueue(tracks, 0).catch(error => {
          console.error('Error playing surah:', error);
        });
      } catch (error) {
        pickingRef.current = false;
        console.error('Error playing surah:', error);
      }
    },
    [
      rewayah,
      people,
      surahId,
      setReciterPreference,
      router,
      profilePathname,
      startNewChain,
      updateQueue,
    ],
  );

  // ── Header ────────────────────────────────────────────────────────────
  const menuEntries = useMemo<NativeMenuEntry[]>(
    () => [
      {
        id: 'view',
        items: [
          // @ai: Grid first and by default, named as in Collection
          {
            id: 'view:cards',
            title: t('browse.viewGrid'),
            systemImage: 'square.grid.2x2',
            checked: view === 'cards',
          },
          {
            id: 'view:list',
            title: t('browse.viewList'),
            systemImage: 'list.bullet',
            checked: view === 'list',
          },
        ],
      },
      {
        id: 'sort',
        title: t('browse.sortBy'),
        items: [
          {
            id: 'sort:name',
            title: t('browse.sortName'),
            checked: sort === 'name',
          },
          {
            id: 'sort:recent',
            title: t('browse.sortRecent'),
            checked: sort === 'recent',
          },
        ],
      },
      {
        id: 'show',
        title: t('browse.showOnly'),
        items: [
          {
            id: 'show:complete',
            title: t('browse.completeQuran'),
            checked: completeOnly,
          },
          {
            id: 'show:downloaded',
            title: t('browse.downloaded'),
            checked: downloadedOnly,
          },
        ],
      },
    ],
    [view, sort, completeOnly, downloadedOnly, t],
  );
  const onMenuSelect = useCallback(
    (id: string) => {
      const [kind, value] = id.split(':');
      if (kind === 'view') setView(value === 'cards' ? 'grid' : 'list');
      else if (kind === 'sort') setSort(value);
      else if (value === 'complete') setCompleteOnly(on => !on);
      else if (value === 'downloaded') setDownloadedOnly(on => !on);
    },
    [setView, setSort],
  );
  const filtered = completeOnly || downloadedOnly;

  const headerActions = (
    <View style={styles.headerActions}>
      <Pressable
        onPress={() => setSearching(true)}
        hitSlop={8}
        accessibilityRole="button"
        accessibilityLabel={t('common:actions.search')}>
        <SearchIcon size={moderateScale(20)} color={theme.colors.text} />
      </Pressable>
      {nativeMenusAvailable ? (
        <NativeMenu
          entries={menuEntries}
          onSelect={onMenuSelect}
          accessibilityLabel={t('browse.viewMenu')}>
          <View>
            {Platform.OS === 'ios' ? (
              <SymbolView
                name="line.3.horizontal.decrease"
                size={moderateScale(20)}
                tintColor={theme.colors.text}
                weight="medium"
              />
            ) : (
              <MaterialIcons
                name="sort"
                size={moderateScale(20)}
                color={theme.colors.text}
              />
            )}
            {filtered ? <View style={styles.menuDot} /> : null}
          </View>
        </NativeMenu>
      ) : (
        // Android has no native menu: the same entries open as a sheet.
        <Pressable
          onPress={() =>
            showSheet('view-menu', {
              payload: {
                title: t('browse.viewMenu'),
                entries: menuEntries,
                onSelect: onMenuSelect,
              },
            })
          }
          hitSlop={8}
          accessibilityRole="button"
          accessibilityLabel={t('browse.viewMenu')}>
          <MaterialIcons
            name="sort"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
          {filtered ? <View style={styles.menuDot} /> : null}
        </Pressable>
      )}
    </View>
  );

  const screenTitle = title ?? t('browse.reciters');
  useLayoutEffect(() => {
    if (!USE_GLASS) return;
    navigation.setOptions({
      ...(title ? {} : {headerTitle: screenTitle}),
      ...tintedHeaderRight(searching ? undefined : () => headerActions),
    });
  });

  // ── Reciter options ───────────────────────────────────────────────────
  /** Every surah the reciter recorded in the rewayah in view, queued. */
  const playReciter = useCallback(
    async (reciter: Reciter, shuffle: boolean) => {
      const rewayatId =
        // Same order and candidates as the profile, so Play all plays the
        // recording that Open shows. @ai
        pickRewayatId(sortRewayat(reciter.rewayat), [
          recordingFor(reciter, rewayah, people)?.id,
          useSettings.getState().reciterPreferences[reciter.id],
        ]) ?? reciter.rewayat[0]?.id;
      const recording = reciter.rewayat.find(r => r.id === rewayatId);
      if (!rewayatId || !recording) return;
      const surahIds =
        recording.surah_list?.filter((id): id is number => id !== null) ?? [];
      let surahs = surahIds
        .map(id => getSurahById(id))
        .filter((surah): surah is NonNullable<typeof surah> => !!surah);
      if (surahs.length === 0) return;
      if (shuffle) {
        surahs = shuffleArray([...surahs]);
        if (!usePlayerStore.getState().settings.shuffle) toggleShuffle();
      }
      try {
        const tracks = await createTracksForReciter(reciter, surahs, rewayatId);
        await updateQueue(tracks, 0);
        startNewChain(reciter, surahs[0], 0, 0, rewayatId);
      } catch (error) {
        console.error('Error playing reciter:', error);
      }
    },
    [rewayah, people, toggleShuffle, updateQueue, startNewChain],
  );

  const shareReciter = useCallback(
    (reciter: Reciter) => {
      shareUrl(
        reciterShareUrl(reciter.slug ?? reciter.id),
        t('sheets:homeCardOptions.shareReciter', {
          reciter: getReciterDisplayName(reciter),
          appName: branding.appName,
        }),
      );
    },
    [t],
  );

  const optionEntries = useCallback(
    (reciter: Reciter): NativeMenuEntry[] => {
      const favorite = isFavoriteReciter(reciter.id);
      return [
        {
          id: 'play',
          items: [
            {id: 'playAll', title: t('browse.playAll'), systemImage: 'play'},
            {
              id: 'shuffleAll',
              title: t('browse.shuffleAll'),
              systemImage: 'shuffle',
            },
          ],
        },
        {
          id: 'reciter',
          items: [
            {
              id: 'open',
              title: t('browse.openReciter'),
              systemImage: 'person',
            },
            {
              id: 'favorite',
              title: favorite
                ? t('sheets:homeCardOptions.removeReciterFromFavorites')
                : t('sheets:homeCardOptions.addReciterToFavorites'),
              systemImage: favorite ? 'star.fill' : 'star',
            },
            {
              id: 'share',
              title: t('common:actions.share'),
              systemImage: 'square.and.arrow.up',
            },
          ],
        },
      ];
    },
    [isFavoriteReciter, t],
  );

  const onOption = useCallback(
    (reciter: Reciter, id: string) => {
      if (id === 'playAll') playReciter(reciter, false);
      else if (id === 'shuffleAll') playReciter(reciter, true);
      else if (id === 'open') handleReciterPress(reciter);
      else if (id === 'favorite') toggleFavorite(reciter);
      else if (id === 'share') shareReciter(reciter);
    },
    [playReciter, handleReciterPress, toggleFavorite, shareReciter],
  );

  // iOS draws the options as a native menu on the ••• button. Android
  // opens the same rows in the reciter options sheet Home uses.
  const renderOptions = useCallback(
    (reciter: Reciter, button: React.ReactNode) =>
      nativeMenusAvailable ? (
        <NativeMenu
          title={getReciterDisplayName(reciter)}
          entries={optionEntries(reciter)}
          onSelect={id => onOption(reciter, id)}
          accessibilityLabel={t('browse.reciterOptions', {
            name: getReciterDisplayName(reciter),
          })}
          trigger="tap">
          {button}
        </NativeMenu>
      ) : (
        button
      ),
    [optionEntries, onOption, t],
  );
  const openOptionsSheet = useCallback(
    (reciter: Reciter) => {
      showSheet('home-card-options', {
        payload: {
          reciterId: reciter.id,
          reciterName: getReciterDisplayName(reciter),
          variant: 'reciter',
          onOpen: () => handleReciterPress(reciter),
          onPlayAll: () => playReciter(reciter, false),
          onShuffleAll: () => playReciter(reciter, true),
        },
      });
    },
    [handleReciterPress, playReciter],
  );

  // ── Rendering ─────────────────────────────────────────────────────────
  const itemProps = useCallback(
    (reciter: Reciter): ReciterItemProps => ({
      reciter,
      name: getReciterDisplayName(reciter),
      line: reciterLine(reciter, count => t('browse.surahCount', {count})),
      downloaded: downloadedIds.has(reciter.id),
      trailing: surahId ? 'play' : 'options',
      onPress: handleReciterPress,
      renderOptions,
      onOptions: nativeMenusAvailable ? undefined : openOptionsSheet,
    }),
    [
      t,
      downloadedIds,
      surahId,
      handleReciterPress,
      renderOptions,
      openOptionsSheet,
    ],
  );

  const railShown = letters.length > 0 && !searching;
  // @ai-start
  // The rail is centred between the header and the bars over the bottom of
  // the list (mini player, tab bar). Under the native tabs the safe area
  // already covers both bars, and `bottomInset` would count them again.
  // Elsewhere `bottomInset` counts from the bottom of the window, but this
  // screen may already end above the tab bar, so only the part that overlaps
  // it is taken off.
  const rootRef = useRef<ViewInstance>(null);
  const [screenBottom, setScreenBottom] = useState<number | null>(null);
  const measureScreenBottom = useCallback(() => {
    rootRef.current?.measureInWindow((_x, y, _w, h) => setScreenBottom(y + h));
  }, []);
  const railBottom = Math.max(
    moderateScale(16),
    USE_GLASS
      ? insets.bottom
      : bottomInset - (windowHeight - (screenBottom ?? windowHeight)),
  );
  // @ai-end
  const handleLayout = useCallback(
    (event: LayoutChangeEvent) => {
      setPaneWidth(event.nativeEvent.layout.width);
      measureScreenBottom();
    },
    [measureScreenBottom],
  );
  const renderItem = useCallback(
    ({item}: {item: BrowseItem}) => {
      if (item.type === 'header') {
        return (
          <Text
            style={[groupedHeaderStyle(theme), styles.sectionHeader]}
            accessibilityRole="header">
            {item.title}
          </Text>
        );
      }
      if (item.type === 'row') {
        // With the A–Z rail showing, the panel ends short of it so the
        // letters get their own column beside the rows. @ai
        return (
          <View style={railShown ? styles.railGutter : undefined}>
            <ReciterPanelRow
              {...itemProps(item.reciter)}
              first={item.first}
              last={item.last}
            />
          </View>
        );
      }
      return (
        <View style={[styles.cardRow, {paddingHorizontal: pageMargin}]}>
          {item.reciters.map(reciter => (
            <ReciterCard
              key={reciter.id}
              {...itemProps(reciter)}
              width={cardWidth}
            />
          ))}
        </View>
      );
    },
    [theme, styles, itemProps, pageMargin, cardWidth, railShown],
  );

  const chips = (
    <ScrollView
      horizontal
      showsHorizontalScrollIndicator={false}
      keyboardShouldPersistTaps="handled"
      contentContainerStyle={[
        styles.chips,
        // Letter headers bring their own gap; bare rows and cards need one.
        items[0] && items[0].type !== 'header' && styles.chipsAboveRows,
      ]}>
      <Chip
        label={t('home:browse.allChip')}
        selected={rewayah === null && !people}
        onPress={showAllRewayat}
        styles={styles}
      />
      {people ? (
        <Chip
          label={getRewayatPersonLabel(people.student ?? people.teacher)}
          selected
          onPress={showAllRewayat}
          styles={styles}
        />
      ) : null}
      {chipRewayat.map(id => (
        <Chip
          key={id}
          label={rewayahChipLabel(id, chipRewayat)}
          selected={rewayah === id}
          onPress={() => toggleRewayah(id)}
          styles={styles}
        />
      ))}
      {moreEntries.length > 0 ? (
        <NativeMenu
          entries={moreEntries}
          title={t('browse.moreRewayat')}
          onSelect={id => toggleRewayah(id.split(':')[1] as RewayahId)}
          accessibilityLabel={t('browse.moreRewayatTitle')}>
          <View style={[styles.chip, styles.moreChip]}>
            <Text style={styles.chipText}>{t('browse.moreRewayat')}</Text>
            <Feather
              name="chevron-down"
              size={moderateScale(13)}
              color={theme.colors.text}
            />
          </View>
        </NativeMenu>
      ) : null}
    </ScrollView>
  );

  const listHeader = (
    <View>
      {!USE_GLASS && !searching ? (
        <View style={styles.inlineTitleRow}>
          <Text style={styles.inlineTitle} accessibilityRole="header">
            {screenTitle}
          </Text>
          {headerActions}
        </View>
      ) : null}
      {chips}
    </View>
  );

  const empty =
    items.length === 0 ? (
      <SearchEmptyState
        query={isSearch ? query : undefined}
        heading={isSearch ? undefined : t('browse.noMatchTitle')}
        hint={isSearch ? t('browse.noResultsBody') : t('browse.noMatchBody')}
        action={
          !isSearch
            ? {label: t('browse.showAll'), onPress: clearFilters}
            : undefined
        }
      />
    ) : null;

  return (
    <View ref={rootRef} style={styles.container} onLayout={handleLayout}>
      {!USE_GLASS && !searching ? ( // @ai
        <Header
          title={screenTitle}
          onBack={onBack}
          showBlur
          containerStyle={{zIndex: 2}}
        />
      ) : null}
      {/* @ai: search mode, the capsule replaces the header row */}
      {searching ? (
        <SearchHeader
          value={query}
          onChangeText={setQuery}
          onCancel={stopSearching}
          placeholder={t('browse.searchReciters')}
        />
      ) : null}
      <FlashList
        // A new view, order or filter is a new list, so it starts from the
        // top instead of keeping an offset that may point past its end.
        // (Scrolling there by hand cannot: the glass header's inset makes
        // the top a negative offset, which the scroll view clamps to 0.)
        key={[view, sort, completeOnly, downloadedOnly].join('|')}
        ref={listRef}
        data={items}
        renderItem={renderItem}
        keyExtractor={item => item.key}
        getItemType={item => item.type}
        extraData={itemProps}
        ListHeaderComponent={listHeader}
        ListEmptyComponent={empty}
        keyboardShouldPersistTaps="handled"
        keyboardDismissMode="on-drag"
        showsVerticalScrollIndicator={false}
        contentInsetAdjustmentBehavior={USE_GLASS ? 'automatic' : 'never'}
        contentContainerStyle={{
          // @ai: in search mode the list starts under the search row
          paddingTop:
            USE_GLASS || searching ? 0 : insets.top + moderateScale(56),
          paddingBottom: Math.max(moderateScale(80), bottomInset),
        }}
        drawDistance={moderateScale(400)}
      />
      {railShown ? (
        <AlphabetRail
          letters={letters}
          onLetter={jumpToLetter}
          // Below the rewayah chips too, so a long rail (Arabic carries
          // both alphabets) never runs over them. @ai
          insetTop={
            (USE_GLASS ? headerHeight : insets.top + moderateScale(56)) +
            CHIPS_HEIGHT
          }
          insetBottom={railBottom}
        />
      ) : null}
    </View>
  );
}

function Chip({
  label,
  selected,
  onPress,
  styles,
}: {
  label: string;
  selected: boolean;
  onPress: () => void;
  styles: ReturnType<typeof createStyles>;
}) {
  return (
    <Pressable
      onPress={() => {
        Keyboard.dismiss();
        onPress();
      }}
      accessibilityRole="togglebutton"
      accessibilityState={{selected}}
      style={({pressed}) => [
        styles.chip,
        selected && styles.chipSelected,
        pressed && {opacity: 0.7},
      ]}>
      <Text style={[styles.chipText, selected && styles.chipTextSelected]}>
        {label}
      </Text>
    </Pressable>
  );
}

const createStyles = (theme: Theme) =>
  StyleSheet.create({
    container: {flex: 1, backgroundColor: theme.colors.background},
    headerActions: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(20),
      paddingHorizontal: moderateScale(6),
    },
    menuDot: {
      position: 'absolute',
      top: -moderateScale(2),
      end: -moderateScale(3),
      width: moderateScale(7),
      height: moderateScale(7),
      borderRadius: moderateScale(4),
      backgroundColor: theme.colors.text,
    },
    inlineTitleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      paddingHorizontal: moderateScale(16),
      paddingBottom: moderateScale(4),
    },
    inlineTitle: {
      fontSize: moderateScale(28),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
    },
    chips: {
      flexDirection: 'row',
      gap: moderateScale(6),
      paddingHorizontal: moderateScale(16),
      paddingTop: moderateScale(8),
      paddingBottom: moderateScale(4),
    },
    chipsAboveRows: {paddingBottom: moderateScale(14)},
    chip: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(3),
      paddingHorizontal: moderateScale(13),
      height: moderateScale(32),
      borderRadius: moderateScale(16),
      backgroundColor: Color(theme.colors.text).alpha(0.07).toString(),
    },
    chipSelected: {backgroundColor: theme.colors.text},
    moreChip: {
      backgroundColor: 'transparent',
      borderWidth: StyleSheet.hairlineWidth * 2,
      borderColor: Color(theme.colors.text).alpha(0.18).toString(),
    },
    chipText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    chipTextSelected: {color: theme.colors.background},
    railGutter: {paddingEnd: RAIL_GUTTER},
    sectionHeader: {
      paddingHorizontal: PANEL_MARGIN + PANEL_ROW_PADDING,
      paddingTop: GROUPED_SECTION_GAP,
      paddingBottom: GROUPED_HEADER_GAP,
    },
    cardRow: {
      flexDirection: 'row',
      gap: CARD_GAP,
      marginBottom: CARD_GAP,
    },
    empty: {
      alignItems: 'center',
      paddingHorizontal: moderateScale(32),
      paddingTop: moderateScale(64),
      gap: moderateScale(8),
    },
    emptyIcon: {
      width: moderateScale(64),
      height: moderateScale(64),
      borderRadius: moderateScale(32),
      alignItems: 'center',
      justifyContent: 'center',
      marginBottom: moderateScale(6),
      backgroundColor: Color(theme.colors.text).alpha(0.07).toString(),
    },
    emptyTitle: {
      fontSize: moderateScale(17),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
      textAlign: 'center',
    },
    emptyBody: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.6).toString(),
      textAlign: 'center',
      lineHeight: moderateScale(19),
    },
    emptyButton: {
      marginTop: moderateScale(10),
      paddingHorizontal: moderateScale(22),
      height: moderateScale(42),
      borderRadius: moderateScale(12),
      justifyContent: 'center',
      backgroundColor: theme.colors.text,
    },
    emptyButtonText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.background,
    },
  });

function capitalise(text: string): string {
  return text.charAt(0).toLocaleUpperCase() + text.slice(1);
}
