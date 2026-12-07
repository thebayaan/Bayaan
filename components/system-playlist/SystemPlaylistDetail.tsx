import React, {
  useState,
  useEffect,
  useCallback,
  useMemo,
  useRef,
  useLayoutEffect,
} from 'react';
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  Animated as RNAnimated,
  Alert,
  NativeSyntheticEvent,
  NativeScrollEvent,
} from 'react-native';
import {useTheme} from '@/hooks/useTheme';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {TrackItem} from '@/components/TrackItem';
import {SurahOptionsRow} from '@/components/sheets/options/surahOptions'; // @ai
import {
  getReciterById,
  getSurahById,
  getAllReciters,
} from '@/services/dataService';
import {Reciter} from '@/data/reciterData';
import {Surah} from '@/data/surahData';
import {usePlayerActions} from '@/hooks/usePlayerActions';
import {createTrack} from '@/utils/track';
import {queueFromIndex} from '@/utils/queueFromIndex'; // @ai
import {shuffleArray} from '@/utils/arrayUtils'; // @ai
import {moderateScale} from '@/utils/scale';
import {CollectionScreenHeader} from '@/components/collection/CollectionScreenHeader'; // @ai
import {ActionGlyph} from '@/components/ActionRow'; // @ai
import branding from '@/config/branding'; // @ai
import {SystemPlaylist} from '@/data/systemPlaylists';
// @ai-start
import {getSystemPlaylistEstimatedDuration} from '@/utils/systemPlaylistHelpers';
// @ai-end
import Color from 'color';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {getFeaturedReciters} from '@/data/featuredReciters';
import {SheetManager} from 'react-native-actions-sheet';
import {useNavigation, useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons'; // @ai
import {flipX} from '@/utils/rtl'; // @ai
import {useGlassHeaderHeight} from '@/hooks/useGlassHeaderHeight'; // @ai
import {CollectionStickyHeader} from '@/components/collection/CollectionStickyHeader';
// @ai-start
import {useTranslation} from 'react-i18next';
import i18n from '@/i18n';
import {
  getReciterDisplayName,
  getSurahDisplayName,
  getSurahMeaning,
  localizeDigits,
} from '@/i18n/format';
// @ai-end

// @ai-start
function formatDuration(seconds: number): string {
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);

  if (hours > 0) {
    return minutes > 0
      ? i18n.t('collection:systemPlaylist.durationHoursMinutes', {
          hours,
          minutes,
        })
      : i18n.t('collection:systemPlaylist.durationHours', {hours});
  }
  return i18n.t('collection:systemPlaylist.durationMinutes', {minutes});
}
// @ai-end

interface PlaylistTrack {
  surahId: number;
  reciterId?: string;
  rewayatId?: string;
  surah?: Surah;
  reciter?: Reciter;
}

interface PlaylistDataItem {
  track: PlaylistTrack;
  reciter: Reciter | null;
  surah: Surah | null;
}

interface SystemPlaylistDetailProps {
  playlist: SystemPlaylist;
}

/**
 * Find a featured reciter that has all the surahs in the playlist available
 */
async function findSuitableReciter(
  surahIds: number[],
): Promise<Reciter | null> {
  // First try featured reciters (they usually have complete collections)
  const featuredReciters = getFeaturedReciters(10);

  for (const reciter of featuredReciters) {
    const hasAllSurahs = reciter.rewayat.some(rewayat => {
      if (!rewayat.surah_list) return true;
      const availableSurahs = rewayat.surah_list.filter(
        (id): id is number => id !== null,
      );
      return surahIds.every(surahId => availableSurahs.includes(surahId));
    });

    if (hasAllSurahs) {
      return reciter;
    }
  }

  // Fallback: search all reciters
  const allReciters = await getAllReciters();
  for (const reciter of allReciters) {
    const hasAllSurahs = reciter.rewayat.some(rewayat => {
      if (!rewayat.surah_list) return true;
      const availableSurahs = rewayat.surah_list.filter(
        (id): id is number => id !== null,
      );
      return surahIds.every(surahId => availableSurahs.includes(surahId));
    });

    if (hasAllSurahs) {
      return reciter;
    }
  }

  return null;
}

/**
 * Find the best rewayat for a reciter that has all the surahs
 */
function findBestRewayat(
  reciter: Reciter,
  surahIds: number[],
): string | undefined {
  for (const rewayat of reciter.rewayat) {
    if (!rewayat.surah_list) {
      return rewayat.id;
    }

    const availableSurahs = rewayat.surah_list.filter(
      (id): id is number => id !== null,
    );
    if (surahIds.every(surahId => availableSurahs.includes(surahId))) {
      return rewayat.id;
    }
  }

  return reciter.rewayat[0]?.id;
}

const isGlass = USE_GLASS;

// @ai-start
const SystemPlaylistDetail: React.FC<SystemPlaylistDetailProps> = ({
  playlist,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['collection', 'common']);
  const router = useRouter(); // @ai
  const {updateQueue, addToQueue, play} = usePlayerActions();
  const startNewChain = useRecentlyPlayedStore(s => s.startNewChain);
  const navigation = useNavigation();
  const iosHeaderHeight = useGlassHeaderHeight(isGlass); // @ai

  const scrollY = useRef(new RNAnimated.Value(0)).current;

  // iOS: reveal playlist title in native header on scroll
  const headerTitleShownRef = useRef(false);
  useLayoutEffect(() => {
    if (!isGlass) return;
    navigation.setOptions({
      headerTitle: '',
    });
  }, [navigation]);

  const [playlistData, setPlaylistData] = useState<PlaylistDataItem[]>([]);
  const [loading, setLoading] = useState(true);
  const [selectedReciter, setSelectedReciter] = useState<Reciter | null>(null);
  const [selectedRewayatId, setSelectedRewayatId] = useState<
    string | undefined
  >();

  const styles = useMemo(
    () =>
      StyleSheet.create({
        container: {
          flex: 1,
          backgroundColor: theme.colors.background,
        },
        listContentContainer: {
          paddingBottom: moderateScale(100),
        },
        emptyText: {
          textAlign: 'center',
          color: theme.colors.textSecondary,
          fontSize: moderateScale(14),
          fontFamily: theme.fonts.regular,
          marginTop: moderateScale(40),
          paddingHorizontal: moderateScale(20),
        },
        trackItemWrapper: {
          marginBottom: moderateScale(0),
        },
        surahOnlyItem: {
          flexDirection: 'row',
          alignItems: 'center',
          paddingHorizontal: moderateScale(16),
          paddingVertical: moderateScale(14),
          borderBottomWidth: StyleSheet.hairlineWidth,
          borderBottomColor: Color(theme.colors.border).alpha(0.1).toString(),
        },
        surahOnlyContent: {
          flex: 1,
        },
        surahOnlyTitle: {
          fontSize: moderateScale(15),
          fontFamily: theme.fonts.semiBold,
          color: theme.colors.text,
          marginBottom: moderateScale(4),
        },
        surahOnlySubtitle: {
          fontSize: moderateScale(13),
          fontFamily: theme.fonts.regular,
          color: theme.colors.textSecondary,
        },
        playButton: {
          paddingHorizontal: moderateScale(14),
          paddingVertical: moderateScale(8),
          borderRadius: moderateScale(8),
          backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
        },
        playButtonText: {
          fontSize: moderateScale(12),
          fontFamily: theme.fonts.medium,
          color: theme.colors.text,
        },
        reciterInfo: {
          marginTop: moderateScale(2),
          fontSize: moderateScale(11),
          fontFamily: theme.fonts.regular,
          color: theme.colors.textSecondary,
          opacity: 0.8,
        },
      }),
    [theme],
  );

  // Load playlist data and find a suitable reciter for surah-only playlists
  useEffect(() => {
    async function loadPlaylistData() {
      setLoading(true);
      try {
        const surahIds = playlist.items.map(item => item.surahId);

        // For surah-only playlists, find a suitable reciter
        if (playlist.type === 'surah-only') {
          const reciter = await findSuitableReciter(surahIds);
          if (reciter) {
            setSelectedReciter(reciter);
            const rewayatId = findBestRewayat(reciter, surahIds);
            setSelectedRewayatId(rewayatId);
          }
        }

        // Load surah data
        const data = await Promise.all(
          playlist.items.map(async item => {
            const surah = await getSurahById(item.surahId);
            let reciter: Reciter | null = null;

            // For fully-curated playlists, use the specified reciter
            if (item.reciterId) {
              const fetchedReciter = await getReciterById(item.reciterId);
              reciter = fetchedReciter ?? null;
            }

            return {
              track: {
                surahId: item.surahId,
                reciterId: item.reciterId,
                rewayatId: item.rewayatId,
                surah: surah ?? undefined,
                reciter: reciter ?? undefined,
              },
              reciter,
              surah: surah ?? null,
            };
          }),
        );

        setPlaylistData(data);
      } catch (error) {
        console.error('Error loading system playlist data:', error);
      } finally {
        setLoading(false);
      }
    }

    loadPlaylistData();
  }, [playlist]);

  // Create tracks for surah-only playlist using selected reciter
  const createTracksForSurahOnlyPlaylist = useCallback(
    async (
      startIndex = 0,
    ): Promise<{
      tracks: Awaited<ReturnType<typeof createTrack>>[];
      startIndex: number; // @ai
      reciter: Reciter;
      rewayatId: string;
    } | null> => {
      if (!selectedReciter || !selectedRewayatId) {
        console.error('No suitable reciter found for playlist');
        Alert.alert(
          t('systemPlaylist.noReciterTitle'),
          t('systemPlaylist.noReciterMessage'),
        );
        return null;
      }

      try {
        const trackPromises = playlistData.map(async item => {
          if (!item.surah) return null;
          return await createTrack(
            selectedReciter,
            item.surah,
            selectedRewayatId,
          );
        });

        // @ai-start
        const queue = queueFromIndex(
          await Promise.all(trackPromises),
          startIndex,
        );
        if (queue.tracks.length === 0) return null;
        // @ai-end

        return {
          tracks: queue.tracks,
          startIndex: queue.startIndex, // @ai
          reciter: selectedReciter,
          rewayatId: selectedRewayatId,
        };
      } catch (error) {
        console.error('Error creating tracks:', error);
        return null;
      }
    },
    [selectedReciter, selectedRewayatId, playlistData, t],
  );

  // Create tracks for fully-curated playlist
  const createTracksForFullyCuratedPlaylist = useCallback(
    async (
      startIndex = 0,
    ): Promise<{
      tracks: Awaited<ReturnType<typeof createTrack>>[];
      startIndex: number; // @ai
      reciter: Reciter;
      rewayatId?: string;
    } | null> => {
      if (playlistData.length === 0) return null;

      try {
        const trackPromises = playlistData.map(async item => {
          if (!item.reciter || !item.surah) return null;
          return await createTrack(
            item.reciter,
            item.surah,
            item.track.rewayatId,
          );
        });

        // @ai-start
        const queue = queueFromIndex(
          await Promise.all(trackPromises),
          startIndex,
        );
        if (queue.tracks.length === 0) return null;
        // @ai-end

        const firstItem = playlistData[startIndex] || playlistData[0];
        if (!firstItem?.reciter) return null;

        return {
          tracks: queue.tracks,
          startIndex: queue.startIndex, // @ai
          reciter: firstItem.reciter,
          rewayatId: firstItem.track.rewayatId,
        };
      } catch (error) {
        console.error('Error creating tracks:', error);
        return null;
      }
    },
    [playlistData],
  );

  const handlePlayAll = useCallback(async () => {
    if (playlistData.length === 0) return;

    try {
      let result: {
        tracks: Awaited<ReturnType<typeof createTrack>>[];
        startIndex: number; // @ai
        reciter: Reciter;
        rewayatId?: string;
      } | null;

      if (playlist.type === 'surah-only') {
        result = await createTracksForSurahOnlyPlaylist(0);
      } else {
        result = await createTracksForFullyCuratedPlaylist(0);
      }

      if (!result || result.tracks.length === 0) return;

      await updateQueue(result.tracks, 0);
      await play();

      // Add first track to recent history
      const firstSurah = playlistData[0]?.surah;
      if (firstSurah) {
        await startNewChain(
          result.reciter,
          firstSurah,
          0,
          0,
          result.rewayatId ?? '',
        );
      }
    } catch (error) {
      console.error('Error playing system playlist:', error);
      Alert.alert(
        t('systemPlaylist.errorTitle'),
        t('systemPlaylist.playFailed'),
      );
    }
  }, [
    playlist.type,
    playlistData,
    createTracksForSurahOnlyPlaylist,
    createTracksForFullyCuratedPlaylist,
    updateQueue,
    play,
    startNewChain,
    t,
  ]);

  const handleShufflePlay = useCallback(async () => {
    if (playlistData.length === 0) return;

    try {
      let result: {
        tracks: Awaited<ReturnType<typeof createTrack>>[];
        startIndex: number; // @ai
        reciter: Reciter;
        rewayatId?: string;
      } | null;

      if (playlist.type === 'surah-only') {
        result = await createTracksForSurahOnlyPlaylist(0);
      } else {
        result = await createTracksForFullyCuratedPlaylist(0);
      }

      if (!result || result.tracks.length === 0) return;

      // Shuffle the tracks
      const shuffledTracks = shuffleArray(result.tracks); // @ai

      await updateQueue(shuffledTracks, 0);
      await play();

      // Add first shuffled track to recent history
      const firstTrack = shuffledTracks[0];
      const firstSurah = playlistData.find(
        item => item.surah?.id === parseInt(firstTrack.surahId || '0', 10),
      )?.surah;

      if (firstSurah) {
        await startNewChain(
          result.reciter,
          firstSurah,
          0,
          0,
          result.rewayatId ?? '',
        );
      }
    } catch (error) {
      console.error('Error shuffling system playlist:', error);
      Alert.alert(
        t('systemPlaylist.errorTitle'),
        t('systemPlaylist.shuffleFailed'),
      );
    }
  }, [
    playlist.type,
    playlistData,
    createTracksForSurahOnlyPlaylist,
    createTracksForFullyCuratedPlaylist,
    updateQueue,
    play,
    startNewChain,
    t,
  ]);

  const handleSurahPress = useCallback(
    async (
      track: PlaylistTrack,
      index: number,
      reciter?: Reciter,
      surah?: Surah,
    ) => {
      try {
        let result: {
          tracks: Awaited<ReturnType<typeof createTrack>>[];
          startIndex: number; // @ai
          reciter: Reciter;
          rewayatId?: string;
        } | null;

        if (playlist.type === 'surah-only') {
          result = await createTracksForSurahOnlyPlaylist(index);
        } else {
          if (!reciter || !surah) return;
          result = await createTracksForFullyCuratedPlaylist(index);
        }

        if (!result || result.tracks.length === 0) return;

        await updateQueue(result.tracks, result.startIndex); // @ai
        await play();

        // Add the selected track to recent history
        const selectedSurah = playlistData[index]?.surah;
        if (selectedSurah) {
          await startNewChain(
            result.reciter,
            selectedSurah,
            0,
            0,
            result.rewayatId ?? '',
          );
        }
      } catch (error) {
        console.error('Error playing track:', error);
        Alert.alert(
          t('systemPlaylist.errorTitle'),
          t('systemPlaylist.playTrackFailed'),
        );
      }
    },
    [
      playlist.type,
      playlistData,
      createTracksForSurahOnlyPlaylist,
      createTracksForFullyCuratedPlaylist,
      updateQueue,
      play,
      startNewChain,
      t,
    ],
  );

  // @ai-start
  // Shared by the sheet (phones) and the row's native menu (tablets); the
  // queue track is built only when "Add to queue" is chosen.
  const buildTrackOptions = useCallback(
    (track: PlaylistTrack, reciter: Reciter, surah: Surah) => ({
      surah,
      reciterId: track.reciterId,
      rewayatId: track.rewayatId,
      onAddToQueue: async () => {
        const audioTrack = await createTrack(reciter, surah, track.rewayatId);
        if (audioTrack) {
          await addToQueue([audioTrack]);
        }
      },
    }),
    [addToQueue],
  );

  const handleShowTrackOptions = useCallback(
    (track: PlaylistTrack, reciter: Reciter, surah: Surah) => {
      SheetManager.show('surah-options', {
        payload: buildTrackOptions(track, reciter, surah),
      });
    },
    [buildTrackOptions],
  );
  // @ai-end

  const renderItem = useCallback(
    ({item, index}: {item: PlaylistDataItem; index: number}) => {
      const {track, reciter, surah} = item;

      if (!surah) {
        return null;
      }

      // For surah-only playlists, show a custom item
      if (playlist.type === 'surah-only') {
        return (
          <Pressable
            style={styles.surahOnlyItem}
            onPress={() => handleSurahPress(track, index)}>
            <View style={styles.surahOnlyContent}>
              <Text style={styles.surahOnlyTitle}>
                {localizeDigits(surah.id)}. {getSurahDisplayName(surah)}
              </Text>
              {getSurahMeaning(surah) && (
                <Text style={styles.surahOnlySubtitle}>
                  {getSurahMeaning(surah)}
                </Text>
              )}
              {selectedReciter && (
                <Text style={styles.reciterInfo}>
                  {t('systemPlaylist.withReciter', {
                    reciter: getReciterDisplayName(selectedReciter),
                  })}
                </Text>
              )}
            </View>
            <View style={styles.playButton}>
              <Text style={styles.playButtonText}>
                {t('common:actions.play')}
              </Text>
            </View>
          </Pressable>
        );
      }

      // For fully-curated playlists, use TrackItem
      if (!reciter || !track.reciterId) {
        return null;
      }

      return (
        <View style={styles.trackItemWrapper}>
          <SurahOptionsRow payload={buildTrackOptions(track, reciter, surah)}>
            <TrackItem
              reciterId={track.reciterId}
              surahId={String(track.surahId)}
              rewayatId={track.rewayatId}
              onPress={() => handleSurahPress(track, index, reciter, surah)}
              onPlayPress={() => handleSurahPress(track, index, reciter, surah)}
              onOptionsPress={() =>
                handleShowTrackOptions(track, reciter, surah)
              }
            />
          </SurahOptionsRow>
        </View>
      );
    },
    [
      playlist.type,
      styles,
      selectedReciter,
      handleSurahPress,
      handleShowTrackOptions,
      buildTrackOptions,
      t,
    ],
  );

  const estimatedDuration = useMemo(
    () => getSystemPlaylistEstimatedDuration(playlist),
    [playlist],
  );

  const canPlay = useMemo(
    () => playlist.type === 'fully-curated' || selectedReciter !== null,
    [playlist.type, selectedReciter],
  );

  const listHeaderComponent = useMemo(
    () => (
      // @ai: the Collection screens' header: cover mosaic with the stats
      // line, large title, blurb, then Apple Music's Shuffle · Play row.
      <CollectionScreenHeader
        category="playlists"
        preview={{
          kind: 'mosaic',
          surahIds: playlist.items.slice(0, 4).map(item => item.surahId),
        }}
        title={playlist.title}
        meta={[
          t('systemPlaylist.curatedBadge', {appName: branding.appName}),
          t('common:counts.surahs', {count: playlist.items.length}),
          estimatedDuration ? formatDuration(estimatedDuration) : null,
        ]
          .filter(Boolean)
          .join(' · ')}
        description={playlist.description}
        primary={{
          label: t('collectionScreen.actions.playAll'),
          shortLabel: t('common:actions.play'),
          icon: (
            <ActionGlyph
              symbol="play.fill"
              fallback="play"
              size={17}
              color={theme.colors.background}
            />
          ),
          onPress: handlePlayAll,
        }}
        secondary={[
          {
            label: t('common:actions.shuffle'),
            icon: (
              <ActionGlyph
                symbol="shuffle"
                fallback="shuffle"
                color={theme.colors.text}
              />
            ),
            onPress: handleShufflePlay,
            disabled: !canPlay,
          },
        ]}
        actions={
          <Pressable
            onPress={() => router.back()}
            hitSlop={8}
            style={{marginEnd: 'auto'}}
            accessibilityRole="button"
            accessibilityLabel={t('common:actions.back')}>
            <Feather
              name="arrow-left"
              size={moderateScale(22)}
              color={theme.colors.text}
              style={flipX}
            />
          </Pressable>
        }
      />
    ),
    [
      playlist,
      estimatedDuration,
      canPlay,
      handlePlayAll,
      handleShufflePlay,
      theme,
      t,
      router,
    ],
  );

  const keyExtractor = useCallback(
    (item: PlaylistDataItem, index: number) => `${item.track.surahId}-${index}`,
    [],
  );

  const listEmptyComponent = useMemo(
    () => <Text style={styles.emptyText}>{t('playlistDetail.empty')}</Text>,
    [styles.emptyText, t],
  );

  if (loading) {
    return (
      <View style={styles.container}>
        <Text style={styles.emptyText}>{t('common:status.loading')}</Text>
      </View>
    );
  }

  return (
    <View style={styles.container}>
      <RNAnimated.FlatList
        data={playlistData}
        renderItem={renderItem}
        keyExtractor={keyExtractor}
        ListHeaderComponent={listHeaderComponent}
        contentContainerStyle={[
          styles.listContentContainer,
          isGlass && {paddingTop: iosHeaderHeight},
        ]}
        ListEmptyComponent={listEmptyComponent}
        onScroll={RNAnimated.event(
          [{nativeEvent: {contentOffset: {y: scrollY}}}],
          {
            useNativeDriver: true,
            listener: (e: NativeSyntheticEvent<NativeScrollEvent>) => {
              if (!isGlass) return;
              const y = e.nativeEvent.contentOffset.y;
              // Show title after scrolling past the header area
              const threshold = moderateScale(120);
              const shouldShow = y >= threshold;
              if (shouldShow !== headerTitleShownRef.current) {
                headerTitleShownRef.current = shouldShow;
                navigation.setOptions({
                  headerTitle: shouldShow ? playlist.title : '',
                });
              }
            },
          },
        )}
        scrollEventThrottle={16}
        showsVerticalScrollIndicator={false}
      />
      {!isGlass && (
        <CollectionStickyHeader title={playlist.title} scrollY={scrollY} />
      )}
    </View>
  );
};
// @ai-end

export default SystemPlaylistDetail;
