import React, {useMemo, useEffect, useRef, useCallback} from 'react';
import {
  View,
  Text,
  ScrollView,
  StyleSheet,
  FlatList,
  Pressable,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, verticalScale} from 'react-native-size-matters';
import {Reciter, RECITERS} from '@/data/reciterData';
import {BrowseReciterCard} from './browse/BrowseReciterCard';
import {CircularReciterCard} from './cards/CircularReciterCard';
import {useFavoriteReciters} from '@/hooks/useFavoriteReciters';
import {RecentReciterCard} from '@/components/cards/RecentReciterCard';
import {useLoved} from '@/hooks/useLoved';
import {
  useRecentlyPlayedStore,
  RecentlyPlayedTrack,
} from '@/services/player/store/recentlyPlayedStore';
import {useDownloadStore} from '@/services/player/store/downloadStore';
import {usePlaylists} from '@/hooks/usePlaylists';
import {PlaylistCard} from '@/components/cards/PlaylistCard';
import {UserPlaylist} from '@/services/playlist/PlaylistService';
import {Theme} from '@/utils/themeUtils';
import {RecitersHero} from '@/components/hero/RecitersHero';
import {
  getTajweedReciters,
  getMemorizationReciters,
  getBeginnerFriendlyReciters,
  getFeaturedReciters,
  getCuratedReciters,
  getFollowAlongReciters,
  getHonoredReciters,
  getParadiseReciters,
  getNewlyAddedReciters,
  getFullRecordingReciters,
} from '@/data/reciterCollections';
import {SURAHS} from '@/data/surahData';
import {SurahCard} from '@/components/cards/SurahCard';
import {GRADIENT_COLORS} from '@/utils/gradientColors';
import {useTimestampStore} from '@/store/timestampStore';
import {getAllRewayatTypes, RewayatInfo} from '@/data/rewayatCollections';
import RewayatCard from '@/components/cards/RewayatCard';
import {getAllCountries, CountryInfo} from '@/data/countryCollections';
import CountryCard from '@/components/cards/CountryCard';
import {
  getAllTranslations,
  TranslationInfo,
} from '@/data/translationCollections';
import TranslationCard from '@/components/cards/TranslationCard';
import {useMostPlayedReciters} from '@/hooks/useMostPlayedReciters';
import {useTrendingReciters} from '@/hooks/useTrendingReciters';
import {useSettings} from '@/hooks/useSettings';
import {useRouter} from 'expo-router';
import Color from 'color';
import {useReciterFollowAlong} from '@/hooks/useFollowAlong';
import {useBottomInset} from '@/hooks/useBottomInset';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {useAdhkarStore} from '@/store/adhkarStore';
import {AdhkarBentoCard} from '@/components/adhkar/AdhkarBentoCard';
import {SuperCategory} from '@/types/adhkar';
import {isFeatureEnabled} from '@/config/featureFlags';

interface RecitersViewProps {
  onReciterPress: (reciter: Reciter) => void;
}

type SectionItem =
  | Reciter
  | RecentlyPlayedTrack
  | RewayatInfo
  | UserPlaylist
  | CountryInfo
  | TranslationInfo;

// Memoize the FlatList component
const MemoizedFlatList = React.memo(
  ({
    data,
    variant,
    onReciterPress,
    onRewayatPress,
    onPlaylistPress,
    onCountryPress,
    onTranslationPress,
  }: {
    data: SectionItem[];
    variant:
      | 'recent'
      | 'circular'
      | 'default'
      | 'featured'
      | 'rewayat'
      | 'playlist'
      | 'country'
      | 'translation';
    onReciterPress: (reciter: Reciter) => void;
    onRewayatPress?: (rewayat: RewayatInfo) => void;
    onPlaylistPress?: (playlist: UserPlaylist) => void;
    onCountryPress?: (country: CountryInfo) => void;
    onTranslationPress?: (translation: TranslationInfo) => void;
    theme: Theme;
  }) => (
    <FlatList
      data={data}
      renderItem={({item, index}) => (
        <RenderSectionItem
          item={item}
          variant={variant}
          index={index}
          onReciterPress={onReciterPress}
          onRewayatPress={onRewayatPress}
          onPlaylistPress={onPlaylistPress}
          onCountryPress={onCountryPress}
          onTranslationPress={onTranslationPress}
        />
      )}
      keyExtractor={item =>
        'timestamp' in item
          ? `${item.reciter?.id ?? 'unknown'}-${item.surah?.id ?? 'unknown'}-${
              item.timestamp
            }`
          : 'displayName' in item
            ? item.id
            : 'itemCount' in item && 'color' in item
              ? item.id
              : 'languageCode' in item
                ? item.id
                : 'reciterCount' in item && 'flag' in item
                  ? `country-${item.id}`
                  : item.id
      }
      horizontal
      showsHorizontalScrollIndicator={false}
      contentContainerStyle={styles.sectionContent}
      removeClippedSubviews={true}
      maxToRenderPerBatch={5}
      windowSize={3}
      initialNumToRender={5}
      getItemLayout={(_, index) => {
        const length =
          variant === 'circular'
            ? 80
            : variant === 'recent'
              ? 200
              : variant === 'featured'
                ? 140
                : variant === 'rewayat' ||
                    variant === 'country' ||
                    variant === 'translation'
                  ? 130
                  : variant === 'playlist'
                    ? 120
                    : 140;
        return {length, offset: length * index, index};
      }}
    />
  ),
  (prevProps, nextProps) =>
    prevProps.data === nextProps.data &&
    prevProps.variant === nextProps.variant &&
    prevProps.onReciterPress === nextProps.onReciterPress &&
    prevProps.onRewayatPress === nextProps.onRewayatPress &&
    prevProps.onPlaylistPress === nextProps.onPlaylistPress &&
    prevProps.onCountryPress === nextProps.onCountryPress &&
    prevProps.onTranslationPress === nextProps.onTranslationPress &&
    prevProps.theme === nextProps.theme,
);

MemoizedFlatList.displayName = 'MemoizedFlatList';

const RenderSectionItem = React.memo(
  ({
    item,
    variant,
    index,
    onReciterPress,
    onRewayatPress,
    onPlaylistPress,
    onCountryPress,
    onTranslationPress,
  }: {
    item: SectionItem;
    variant:
      | 'recent'
      | 'circular'
      | 'default'
      | 'featured'
      | 'rewayat'
      | 'playlist'
      | 'country'
      | 'translation';
    index: number;
    onReciterPress: (reciter: Reciter) => void;
    onRewayatPress?: (rewayat: RewayatInfo) => void;
    onPlaylistPress?: (playlist: UserPlaylist) => void;
    onCountryPress?: (country: CountryInfo) => void;
    onTranslationPress?: (translation: TranslationInfo) => void;
  }) => {
    const {theme} = useTheme();

    // Derive reciter ID for follow-along badge
    const reciterId =
      'timestamp' in item
        ? (item as RecentlyPlayedTrack).reciter?.id
        : 'rewayat' in item
          ? (item as Reciter).id
          : undefined;
    const showFollowAlong = useReciterFollowAlong(reciterId);

    if (variant === 'recent' && 'timestamp' in item) {
      if (item.isUserUpload) {
        return (
          <RecentReciterCard
            imageUrl={
              item.reciter?.id !== '__uploads__'
                ? (item.reciter?.image_url ?? undefined)
                : undefined
            }
            reciterName={item.uploadArtist || 'My Recitations'}
            surahName={item.uploadTitle || 'Upload'}
            trackId={`upload:${item.userRecitationId}`}
            reciterId={item.reciter?.id || '__uploads__'}
            surahId={item.surah?.id || 0}
            duration={item.duration}
            progress={item.progress}
            index={index}
            isUserUpload
            userRecitationId={item.userRecitationId}
          />
        );
      }

      if (!item.reciter?.name || !item.surah?.name) {
        return null;
      }

      return (
        <RecentReciterCard
          imageUrl={item.reciter.image_url ?? undefined}
          reciterName={item.reciter.name}
          surahName={item.surah.name}
          trackId={`${item.reciter.id}:${item.surah.id}`}
          reciterId={item.reciter.id}
          surahId={item.surah.id}
          duration={item.duration}
          progress={item.progress}
          rewayatId={item.rewayatId}
          index={index}
        />
      );
    }

    if (variant === 'circular') {
      const reciter = item as Reciter;
      return (
        <CircularReciterCard
          imageUrl={reciter.image_url ?? undefined}
          name={reciter.name}
          onPress={() => onReciterPress(reciter)}
          showFollowAlong={showFollowAlong}
        />
      );
    }

    if (variant === 'featured') {
      const reciter = item as Reciter;
      return (
        <BrowseReciterCard
          reciter={reciter}
          onPress={() => onReciterPress(reciter)}
          width={moderateScale(140)}
          height={moderateScale(160)}
          theme={theme}
          showFollowAlong={showFollowAlong}
        />
      );
    }

    if (variant === 'rewayat' && 'displayName' in item) {
      const rewayat = item as RewayatInfo;
      return (
        <RewayatCard
          rewayat={rewayat}
          onPress={() => onRewayatPress?.(rewayat)}
          width={moderateScale(130)}
          height={moderateScale(110)}
        />
      );
    }

    if (variant === 'playlist' && 'itemCount' in item && 'color' in item) {
      const playlist = item as UserPlaylist;
      return (
        <PlaylistCard
          name={playlist.name}
          itemCount={playlist.itemCount}
          color={playlist.color}
          playlistId={playlist.id}
          onPress={() => onPlaylistPress?.(playlist)}
          width={moderateScale(110)}
          height={moderateScale(110)}
        />
      );
    }

    if (variant === 'country' && 'reciterCount' in item && !('teacher' in item)) {
      const country = item as CountryInfo;
      return (
        <CountryCard
          country={country}
          onPress={() => onCountryPress?.(country)}
          width={moderateScale(130)}
          height={moderateScale(110)}
        />
      );
    }

    if (variant === 'translation' && 'languageCode' in item) {
      const translation = item as TranslationInfo;
      return (
        <TranslationCard
          translation={translation}
          onPress={() => onTranslationPress?.(translation)}
          width={moderateScale(130)}
          height={moderateScale(110)}
        />
      );
    }

    const reciter = item as Reciter;
    return (
      <BrowseReciterCard
        reciter={reciter}
        onPress={() => onReciterPress(reciter)}
        width={moderateScale(120)}
        height={moderateScale(140)}
        theme={theme}
        showFollowAlong={showFollowAlong}
      />
    );
  },
);

RenderSectionItem.displayName = 'RenderSectionItem';

// Memoize the section component
const Section = React.memo(
  ({
    title,
    data,
    variant,
    onReciterPress,
    onRewayatPress,
    onPlaylistPress,
    onCountryPress,
    onTranslationPress,
    onClear,
    theme,
  }: {
    title: string;
    data: SectionItem[];
    variant:
      | 'recent'
      | 'circular'
      | 'default'
      | 'featured'
      | 'rewayat'
      | 'playlist'
      | 'country'
      | 'translation';
    onReciterPress: (reciter: Reciter) => void;
    onRewayatPress?: (rewayat: RewayatInfo) => void;
    onPlaylistPress?: (playlist: UserPlaylist) => void;
    onCountryPress?: (country: CountryInfo) => void;
    onTranslationPress?: (translation: TranslationInfo) => void;
    onClear?: () => void;
    theme: Theme;
  }) => {
    if (!data.length) return null;

    return (
      <View style={styles.section}>
        <View style={styles.sectionHeader}>
          <Text style={[styles.sectionTitle, {color: theme.colors.text}]}>
            {title}
          </Text>
          {onClear && (
            <Pressable onPress={onClear} hitSlop={8}>
              <Text
                style={[
                  styles.clearButton,
                  {
                    color: Color(theme.colors.textSecondary)
                      .alpha(0.5)
                      .toString(),
                  },
                ]}>
                Clear
              </Text>
            </Pressable>
          )}
        </View>
        <MemoizedFlatList
          data={data}
          variant={variant}
          onReciterPress={onReciterPress}
          onRewayatPress={onRewayatPress}
          onPlaylistPress={onPlaylistPress}
          onCountryPress={onCountryPress}
          onTranslationPress={onTranslationPress}
          theme={theme}
        />
      </View>
    );
  },
  (prevProps, nextProps) =>
    prevProps.data === nextProps.data &&
    prevProps.variant === nextProps.variant &&
    prevProps.onReciterPress === nextProps.onReciterPress &&
    prevProps.onRewayatPress === nextProps.onRewayatPress &&
    prevProps.onPlaylistPress === nextProps.onPlaylistPress &&
    prevProps.onCountryPress === nextProps.onCountryPress &&
    prevProps.onTranslationPress === nextProps.onTranslationPress &&
    prevProps.onClear === nextProps.onClear &&
    prevProps.theme === nextProps.theme,
);

Section.displayName = 'Section';

// Seeded shuffle function for consistent shuffling within a session
function seededShuffle<T>(array: T[], seed: number): T[] {
  const shuffled = [...array];
  let currentSeed = seed;

  // Simple seeded random number generator
  const random = () => {
    currentSeed = (currentSeed * 9301 + 49297) % 233280;
    return currentSeed / 233280;
  };

  for (let i = shuffled.length - 1; i > 0; i--) {
    const j = Math.floor(random() * (i + 1));
    [shuffled[i], shuffled[j]] = [shuffled[j], shuffled[i]];
  }
  return shuffled;
}

function RecitersView({onReciterPress}: RecitersViewProps) {
  const {theme} = useTheme();
  const bottomInset = useBottomInset();
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const {recentTracks} = useRecentlyPlayedStore();
  const {favoriteReciters} = useFavoriteReciters();
  const {lovedTracks} = useLoved();
  const downloads = useDownloadStore(state => state.downloads);
  const {playlists} = usePlaylists();
  const {incrementRecitersViewOpenCount, shouldShowNewToQuran} = useSettings();

  // Generate a session seed once when the component first mounts
  // This persists across re-renders but changes on app restart
  const sessionSeed = useRef(Date.now()).current;

  // Filter out any corrupted recent tracks (missing reciter or surah data)
  // Upload tracks are valid if they have userRecitationId
  const validRecentTracks = useMemo(
    () =>
      recentTracks.filter(track =>
        track.isUserUpload
          ? !!track.userRecitationId
          : track.reciter?.id &&
            track.reciter?.name &&
            track.surah?.id &&
            track.surah?.name,
      ),
    [recentTracks],
  );

  // Track when the reciters view is opened
  useEffect(() => {
    incrementRecitersViewOpenCount();
  }, [incrementRecitersViewOpenCount]);

  // Shuffle favorites for variety (uses session seed so consistent within session)
  const favoriteRecitersSection = useMemo(
    () => seededShuffle(favoriteReciters, sessionSeed).slice(0, 10),
    [favoriteReciters, sessionSeed],
  );

  const collectionReciters = useMemo(() => {
    // Reciters from loved tracks
    const reciterIdsFromLoved = lovedTracks.map(track => track.reciterId);

    // Reciters from downloads (completed only)
    const reciterIdsFromDownloads = downloads
      .filter(d => d.status === 'completed')
      .map(d => d.reciterId);

    // Combine all sources into a unique set
    // Sources: favorites, loved tracks, downloads
    const uniqueReciterIds = new Set([
      ...favoriteReciters.map(r => r.id),
      ...reciterIdsFromLoved,
      ...reciterIdsFromDownloads,
    ]);

    const reciters = Array.from(uniqueReciterIds)
      .map(id => RECITERS.find(r => r.id === id))
      .filter((r): r is Reciter => r !== undefined);

    // Shuffle for variety
    return seededShuffle(reciters, sessionSeed + 1).slice(0, 10);
  }, [favoriteReciters, lovedTracks, downloads, sessionSeed]);

  // Get specialized reciter collections with session-based shuffle
  // Each collection uses a different offset to the seed for unique shuffles
  const featuredReciters = useMemo(
    () => seededShuffle(getFeaturedReciters(8), sessionSeed + 2),
    [sessionSeed],
  );
  const bayaanOriginalsReciters = useMemo(
    () => seededShuffle(getCuratedReciters(10), sessionSeed + 3),
    [sessionSeed],
  );
  const beginnerFriendlyReciters = useMemo(
    () => seededShuffle(getBeginnerFriendlyReciters(10), sessionSeed + 4),
    [sessionSeed],
  );
  const tajweedReciters = useMemo(
    () => seededShuffle(getTajweedReciters(10), sessionSeed + 5),
    [sessionSeed],
  );
  const memorizationReciters = useMemo(
    () => seededShuffle(getMemorizationReciters(10), sessionSeed + 6),
    [sessionSeed],
  );
  const registryLoaded = useTimestampStore(s => s.registryLoaded);
  const followAlongReciters = useMemo(
    () =>
      registryLoaded
        ? seededShuffle(getFollowAlongReciters(), sessionSeed + 9)
        : [],
    [sessionSeed, registryLoaded],
  );
  const rewayatTypes = useMemo(() => getAllRewayatTypes(), []);

  // Sprint 13 — Qariah-specific reciter collections.
  // Honored + Paradise are curated lists (driven by the Sprint 13 CSV);
  // they return empty arrays until the CSV is filled in and auto-hide.
  // Newly Added is algorithmic (catalog `added_at` window) and Full
  // Recording is algorithmic (catalog flag) — both return non-empty data
  // today and render whenever data exists.
  const honoredReciters = useMemo(
    () =>
      isFeatureEnabled('qariahHonoredRecitersRow')
        ? seededShuffle(getHonoredReciters(), sessionSeed + 10)
        : [],
    [sessionSeed],
  );
  const paradiseReciters = useMemo(
    () =>
      isFeatureEnabled('qariahParadiseRecitersRow')
        ? seededShuffle(getParadiseReciters(), sessionSeed + 11)
        : [],
    [sessionSeed],
  );
  const newlyAddedReciters = useMemo(
    () =>
      isFeatureEnabled('qariahNewlyAddedRow')
        ? getNewlyAddedReciters(30)
        : [],
    [],
  );
  const fullRecordingReciters = useMemo(
    () =>
      isFeatureEnabled('qariahFullRecordingRow')
        ? seededShuffle(getFullRecordingReciters(), sessionSeed + 12)
        : [],
    [sessionSeed],
  );

  // Sprint 13 — Explore by Surah row data. The Mushaf tab owns full
  // surah browsing; this row surfaces the same SURAHS list as a quick
  // horizontal jumpoff, each card linking directly to /mushaf?surah=N.
  // Cap at 30 for a punchy horizontal scroll (the full 114 is too long
  // for a discovery row — users with intent to browse all surahs have
  // the dedicated Mushaf tab).
  const exploreSurahs = useMemo(
    () =>
      isFeatureEnabled('qariahExploreBySurahRow') ? SURAHS.slice(0, 30) : [],
    [],
  );

  // Sprint 8 — feedback-driven home rows.
  // Country + translation rows live behind feature flags; their data is
  // computed once per session (cheap, no network). Most-played is hooked
  // from MMKV daily aggregates and recomputes on listening events.
  const countries = useMemo(
    () =>
      isFeatureEnabled('qariahCountryRow') ? getAllCountries() : [],
    [],
  );
  const translations = useMemo(
    () =>
      isFeatureEnabled('qariahTranslationsRow') ? getAllTranslations() : [],
    [],
  );
  const mostPlayedReciters = useMostPlayedReciters({windowDays: 30, limit: 10});
  const {reciters: trendingReciters} = useTrendingReciters({limit: 10});

  // Handler for country card press — routes to the existing reciter browse
  // screen with a `country` param. The browse screen accepts arbitrary
  // params and ignores unknown ones, so this degrades to "no filter" if
  // the screen hasn't been updated yet.
  const handleCountryPress = useCallback(
    (country: CountryInfo) => {
      router.push({
        pathname: '/(tabs)/(a.home)/reciter/browse',
        params: {country: country.id, countryName: country.name},
      });
    },
    [router],
  );

  // Handler for translation card press — placeholder; actual destination
  // wires when the translation deep-link is decided.
  const handleTranslationPress = useCallback(
    (_translation: TranslationInfo) => {
      // TODO Sprint 8 follow-up: route to /translations or a per-language
      // browse screen once the destination is decided.
    },
    [],
  );

  // Handler for rewayat card press
  const handleRewayatPress = (rewayat: RewayatInfo) => {
    router.push({
      pathname: '/(tabs)/(a.home)/reciter/browse',
      params: {
        teacher: rewayat.teacher,
        student: rewayat.student,
        rewayatName: rewayat.displayName,
      },
    });
  };

  // Handler for playlist card press
  const handlePlaylistPress = (playlist: UserPlaylist) => {
    router.push({
      pathname: '/(tabs)/(a.home)/playlist/[id]',
      params: {id: playlist.id},
    });
  };

  const handleClearRecentTracks = useCallback(() => {
    useRecentlyPlayedStore.getState().clearRecentTracks();
  }, []);

  const showNewToQuran = shouldShowNewToQuran();

  // Adhkar data for the section at the bottom
  const mainSuperCategories = useAdhkarStore(
    state => state.mainSuperCategories,
  );
  const adhkarLoaded = useAdhkarStore(state => state.superCategoriesLoaded);

  // Interleave adhkar categories for consistent display order
  const adhkarCategories = useMemo(() => {
    const left = mainSuperCategories
      .filter(c => c.column === 'left')
      .sort((a, b) => a.sortOrder - b.sortOrder);
    const right = mainSuperCategories
      .filter(c => c.column === 'right')
      .sort((a, b) => a.sortOrder - b.sortOrder);
    const result: SuperCategory[] = [];
    const maxLen = Math.max(left.length, right.length);
    for (let i = 0; i < maxLen; i++) {
      if (i < left.length) result.push(left[i]);
      if (i < right.length) result.push(right[i]);
    }
    return result;
  }, [mainSuperCategories]);

  return (
    <ScrollView
      style={styles.container}
      contentContainerStyle={
        USE_GLASS
          ? undefined
          : {paddingTop: insets.top, paddingBottom: bottomInset}
      }
      contentInsetAdjustmentBehavior={USE_GLASS ? 'automatic' : 'never'}
      showsVerticalScrollIndicator={false}
      removeClippedSubviews={true}>
      {/* Use the unified RecitersHero component */}
      <RecitersHero />

      {/*
        * Sprint 13 — Listen tab row layout (Qariah v2):
        *   1. Continue Listening · 2. Explore by Surah · 3. Explore by Rewaya
        *   4. Explore by Country · 5. Translations · 6. Honored Reciters
        *   7. Paradise Reciters · 8. Newly Added · 9. Full Recording
        *   10. Your Favorites · 11. Trending This Week.
        *
        * All other upstream rows below are preserved code-only (flag-hidden)
        * per fork-discipline rule #2 (feature flags, not deletions).
        */}

      {/* Slot 1 — Recently played tracks; high priority for immediate access. */}
      {validRecentTracks.length > 0 && (
        <Section
          title="Continue Listening"
          data={validRecentTracks}
          variant="recent"
          onReciterPress={onReciterPress}
          onClear={handleClearRecentTracks}
          theme={theme}
        />
      )}

      {/* Slot 2 — Explore by Surah. Sprint 13 NEW.
          Inline horizontal FlatList of SurahCards (mushafLink=true) so a
          tap deep-links into /mushaf?surah=N — same destination as the
          Mushaf tab's surah grid. Capped at 30 entries; the dedicated
          Mushaf tab covers full 114-surah browsing. Gated by
          `qariahExploreBySurahRow`. */}
      {exploreSurahs.length > 0 && (
        <View style={styles.section}>
          <View style={styles.sectionHeader}>
            <Text style={[styles.sectionTitle, {color: theme.colors.text}]}>
              Explore by Surah
            </Text>
          </View>
          <FlatList
            data={exploreSurahs}
            renderItem={({item}) => (
              <SurahCard
                id={item.id}
                name={item.name}
                translatedName={item.translated_name_english}
                versesCount={item.verses_count}
                revelationPlace={item.revelation_place}
                color={GRADIENT_COLORS[item.id % GRADIENT_COLORS.length]}
                onPress={() =>
                  router.push({
                    pathname: '/(tabs)/(a.home)/reciter/browse',
                    params: {view: 'all', surahId: item.id},
                  })
                }
              />
            )}
            keyExtractor={item => `surah-${item.id}`}
            horizontal
            showsHorizontalScrollIndicator={false}
            contentContainerStyle={styles.sectionContent}
            removeClippedSubviews={true}
            maxToRenderPerBatch={5}
            windowSize={3}
            initialNumToRender={5}
            // Sprint 13 code-review fix — SurahCard is fixed-width
            // `moderateScale(120)` + the section's `moderateScale(8)` gap.
            // Providing getItemLayout lets RN skip per-item measurement on
            // scroll, matching the pattern used elsewhere in this file.
            getItemLayout={(_, index) => {
              const length = moderateScale(120) + moderateScale(8);
              return {length, offset: length * index, index};
            }}
          />
        </View>
      )}

      {/* Slot 3 — Explore by Rewaya. Renamed from "Explore by Rewayah"
          (dropping the trailing 'h') in Sprint 13 per copy review. */}
      {rewayatTypes.length > 0 && (
        <Section
          title="Explore by Rewaya"
          data={rewayatTypes}
          variant="rewayat"
          onReciterPress={onReciterPress}
          onRewayatPress={handleRewayatPress}
          theme={theme}
        />
      )}

      {/* Slot 4 — Explore by Country. Moved up from slot #11 in Sprint 13.
          Still gated by `qariahCountryRow: false` — flips on when the
          country-curation CSV lands. Auto-hides today. */}
      {isFeatureEnabled('qariahCountryRow') && countries.length > 0 && (
        <Section
          title="Browse by Country"
          data={countries}
          variant="country"
          onReciterPress={onReciterPress}
          onCountryPress={handleCountryPress}
          theme={theme}
        />
      )}

      {/* Slot 5 — Translations. Moved up from slot #12 in Sprint 13.
          Still gated by `qariahTranslationsRow: false` — auto-hides
          until the translation registry is curated. */}
      {isFeatureEnabled('qariahTranslationsRow') && translations.length > 0 && (
        <Section
          title="Browse by Translation"
          data={translations}
          variant="translation"
          onReciterPress={onReciterPress}
          onTranslationPress={handleTranslationPress}
          theme={theme}
        />
      )}

      {/* Slot 6 — Honored Reciters. Sprint 13 NEW. Curated subset of the
          catalog (driven by the Sprint 13 CSV). Gated by
          `qariahHonoredRecitersRow` AND non-empty data — empty until
          curation lands, then auto-renders. */}
      {honoredReciters.length > 0 && (
        <Section
          title="Honored Reciters"
          data={honoredReciters}
          variant="default"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* Slot 7 — Paradise Reciters. Sprint 13 NEW. Curated subset
          (Sprint 13 CSV). Gated by `qariahParadiseRecitersRow` AND
          non-empty data. */}
      {paradiseReciters.length > 0 && (
        <Section
          title="Paradise Reciters"
          data={paradiseReciters}
          variant="default"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* Slot 8 — Newly Added. Sprint 13 NEW. Algorithmic: reciters
          added to the catalog within the past 30 days. Gated by
          `qariahNewlyAddedRow` AND non-empty data — auto-hides when
          no recent additions. */}
      {newlyAddedReciters.length > 0 && (
        <Section
          title="Newly Added"
          data={newlyAddedReciters}
          variant="default"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* Slot 9 — Full Recording. Sprint 13 NEW. Reciters with a complete
          114-surah catalog (algorithmic). Gated by
          `qariahFullRecordingRow` AND non-empty data. */}
      {fullRecordingReciters.length > 0 && (
        <Section
          title="Full Recording"
          data={fullRecordingReciters}
          variant="default"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* Slot 10 — Your Favorites. Moved down from slot #6 in Sprint 13. */}
      {favoriteRecitersSection.length > 0 && (
        <Section
          title="Your Favorites"
          data={favoriteRecitersSection}
          variant="circular"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* Slot 11 — Trending This Week. Moved down from slot #3 in Sprint 13.
          Server-aggregated PostHog events published as static JSON to R2
          by scripts/publish-trending-reciters.mjs. Auto-hides when the
          upstream JSON is empty, missing, or unreachable. */}
      {isFeatureEnabled('qariahTrendingRow') && trendingReciters.length > 0 && (
        <Section
          title="Trending This Week"
          data={trendingReciters}
          variant="default"
          onReciterPress={onReciterPress}
          theme={theme}
        />
      )}

      {/* ----- Sprint 13 — rows below this line are flag-hidden but
          preserved in source per fork-discipline rule #2 (feature flags,
          not deletions). They render when their respective Qariah flags
          flip to true. ----- */}

      {/* Most Played by You — hidden in Sprint 13 (`qariahMostPlayedRow`
          flipped from true → false). Pure-client aggregate from MMKV. */}
      {isFeatureEnabled('qariahMostPlayedRow') &&
        mostPlayedReciters.length > 0 && (
          <Section
            title="Most Played by You"
            data={mostPlayedReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* New to Quran? Start Here — for new users who need guidance
          (originally shown only first 5 times). Sprint 13 adds the
          `qariahNewToQuranRow` flag gate; flag is false today. */}
      {isFeatureEnabled('qariahNewToQuranRow') &&
        showNewToQuran &&
        beginnerFriendlyReciters.length > 0 && (
          <Section
            title="New to Quran? Start Here"
            data={beginnerFriendlyReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* Featured Reciters — Sprint 13 hides via `qariahFeaturedRecitersRow`. */}
      {isFeatureEnabled('qariahFeaturedRecitersRow') &&
        featuredReciters.length > 0 && (
          <Section
            title="Featured Reciters"
            data={featuredReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* Adhkar section */}
      {isFeatureEnabled('adhkar') && adhkarLoaded && adhkarCategories.length > 0 && (
        <View style={styles.section}>
          <View style={styles.sectionHeader}>
            <Text style={[styles.sectionTitle, {color: theme.colors.text}]}>
              Adhkar
            </Text>
            <Pressable
              onPress={() => router.push('/(tabs)/(a.home)/adhkar')}
              hitSlop={8}>
              <Text
                style={[
                  styles.seeMoreButton,
                  {
                    color: Color(theme.colors.textSecondary)
                      .alpha(0.5)
                      .toString(),
                  },
                ]}>
                See More
              </Text>
            </Pressable>
          </View>
          <FlatList
            data={adhkarCategories}
            renderItem={({item}) => (
              <AdhkarBentoCard
                category={item}
                width={moderateScale(140)}
                height={moderateScale(100)}
              />
            )}
            keyExtractor={item => item.id}
            horizontal
            showsHorizontalScrollIndicator={false}
            contentContainerStyle={styles.sectionContent}
          />
        </View>
      )}

      {/* Your Playlists — Sprint 13 hides via `qariahYourPlaylistsRow`. */}
      {isFeatureEnabled('qariahYourPlaylistsRow') && playlists.length > 0 && (
        <Section
          title="Your Playlists"
          data={seededShuffle(playlists, sessionSeed + 8).slice(0, 10)}
          variant="playlist"
          onReciterPress={onReciterPress}
          onPlaylistPress={handlePlaylistPress}
          theme={theme}
        />
      )}

      {/* Exclusives — hidden via `qariahExclusivesRow` (Qariah doesn't
          have an exclusive-content track yet). Preserved per fork rule. */}
      {isFeatureEnabled('qariahExclusivesRow') &&
        bayaanOriginalsReciters.length > 0 && (
          <Section
            title="Exclusives"
            data={bayaanOriginalsReciters}
            variant="featured"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* Best for Tajweed — Sprint 13 hides via `qariahBestForTajweedRow`. */}
      {isFeatureEnabled('qariahBestForTajweedRow') &&
        tajweedReciters.length > 0 && (
          <Section
            title="Best for Tajweed"
            data={tajweedReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* Best for Memorization — Sprint 13 hides via
          `qariahBestForMemorizationRow`. */}
      {isFeatureEnabled('qariahBestForMemorizationRow') &&
        memorizationReciters.length > 0 && (
          <Section
            title="Best for Memorization"
            data={memorizationReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* Follow Along — hidden via `qariahFollowAlongRow`. The
          follow-along feature itself still works on individual reciter
          pages (gated by `ayahFollowAlong`). */}
      {isFeatureEnabled('qariahFollowAlongRow') &&
        followAlongReciters.length > 0 && (
          <Section
            title="Follow Along"
            data={followAlongReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}

      {/* From your Collection — Sprint 13 hides via
          `qariahFromCollectionRow`. Aggregated from favorites + loved
          + downloads. */}
      {isFeatureEnabled('qariahFromCollectionRow') &&
        collectionReciters.length > 0 && (
          <Section
            title="From your Collection"
            data={collectionReciters}
            variant="default"
            onReciterPress={onReciterPress}
            theme={theme}
          />
        )}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
  },
  section: {
    marginBottom: moderateScale(24),
  },
  sectionHeader: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: moderateScale(16),
    marginBottom: moderateScale(16),
  },
  sectionTitle: {
    fontSize: moderateScale(18),
    fontFamily: 'Manrope-SemiBold',
  },
  clearButton: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Medium',
  },
  seeMoreButton: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Medium',
  },
  sectionContent: {
    paddingHorizontal: moderateScale(16),
    gap: moderateScale(8),
  },
});

export default React.memo(RecitersView, (prevProps, nextProps) => {
  return prevProps.onReciterPress === nextProps.onReciterPress;
});
