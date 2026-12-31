import React, {useState, useEffect, useCallback, useMemo, useRef} from 'react';
import {qfPlayAll} from '@/services/analytics/qf/qfAction'; // @ai
import {
  View,
  Text,
  Pressable,
  StyleSheet,
  Animated as RNAnimated,
  Alert,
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
import {
  PANEL_ART_RADIUS,
  PANEL_ART_SIZE,
  PanelRow,
} from '@/components/collection/CollectionPanel'; // @ai
import {SurahCover} from '@/components/collection/CollectionArt'; // @ai
import {NativeMenu} from '@/components/native/NativeMenu'; // @ai
import {nativeMenusAvailable} from '@/components/native/nativeMenus'; // @ai
import type {NativeMenuEntry} from '@/components/native/menuTypes'; // @ai
import {useCollectionNativeHeader} from '@/hooks/useCollectionNativeHeader'; // @ai
import {useCollectionDownloadState} from '@/hooks/useCollectionDownloadState'; // @ai
import {usePlaylists} from '@/hooks/usePlaylists'; // @ai
import {PLAYLIST_COLORS} from '@/components/sheets/CreatePlaylistSheet'; // @ai
import {bulkDownloadSurahs} from '@/services/player/bulkDownloadSurahs'; // @ai
import {downloadSurah} from '@/services/downloadService'; // @ai
import {
  useDownloadActions,
  useDownloadQueries,
} from '@/services/player/store/downloadSelectors'; // @ai
import {showToast} from '@/utils/toastUtils'; // @ai
import {ActionGlyph} from '@/components/ActionRow'; // @ai
import {SystemPlaylist} from '@/data/systemPlaylists';
// @ai-start
// @ai-end
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {getFeaturedRecitersStable} from '@/data/featuredReciters';
import {showSheet} from '@/components/sheets/sheetControl'; // @ai
import {useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons'; // @ai
import {BackIcon} from '@/components/ActionIcons'; // @ai
import {flipX} from '@/utils/rtl'; // @ai
import {useGlassHeaderHeight} from '@/hooks/useGlassHeaderHeight'; // @ai
import {CollectionStickyHeader} from '@/components/collection/CollectionStickyHeader';
// @ai-start
import {useTranslation} from 'react-i18next';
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
  seed: string,
): Promise<Reciter | null> {
  // First try featured reciters (they usually have complete collections),
  // in an order fixed per playlist so it plays the same reciter each visit
  // and a saved copy matches what was shown. @ai
  const featuredReciters = getFeaturedRecitersStable(seed);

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
  const {updateQueue, addToQueue, play} = usePlayerActions('playlist'); // @ai
  const startNewChain = useRecentlyPlayedStore(s => s.startNewChain);
  const iosHeaderHeight = useGlassHeaderHeight(isGlass); // @ai

  const scrollY = useRef(new RNAnimated.Value(0)).current;

  // The bar's title fades in on scroll (useCollectionNativeHeader). @ai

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
        headerActions: {
          flex: 1,
          flexDirection: 'row',
          alignItems: 'center',
          justifyContent: 'space-between',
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
          const reciter = await findSuitableReciter(surahIds, playlist.id);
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
      qfPlayAll('playlist', result.tracks.length, false); // @ai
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
      qfPlayAll('playlist', shuffledTracks.length, true); // @ai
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
      showSheet('surah-options', {
        payload: buildTrackOptions(track, reciter, surah),
      });
    },
    [buildTrackOptions],
  );
  // @ai-end

  // @ai-start
  // Rows as on a playlist of your own: cover art in a grouped panel. A
  // surah-only playlist's rows play in the reciter picked for it.
  const renderItem = useCallback(
    ({item, index}: {item: PlaylistDataItem; index: number}) => {
      const {track, surah} = item;
      const reciter = item.reciter ?? selectedReciter;
      const reciterId = track.reciterId ?? selectedReciter?.id;
      if (!surah || !reciter || !reciterId) return null;
      const rewayatId = track.rewayatId ?? selectedRewayatId;
      const rowTrack = {...track, reciterId, rewayatId};
      return (
        <PanelRow first={index === 0} last={index === playlistData.length - 1}>
          <SurahOptionsRow
            payload={buildTrackOptions(rowTrack, reciter, surah)}>
            <TrackItem
              transparent
              showSurahNumber={false}
              art={
                <SurahCover
                  surahId={surah.id}
                  size={PANEL_ART_SIZE}
                  radius={PANEL_ART_RADIUS}
                />
              }
              reciterId={reciterId}
              surahId={String(surah.id)}
              rewayatId={rewayatId}
              onPress={() => handleSurahPress(track, index, reciter, surah)}
              onPlayPress={() => handleSurahPress(track, index, reciter, surah)}
              onOptionsPress={() =>
                handleShowTrackOptions(rowTrack, reciter, surah)
              }
              onLongPress={() =>
                handleShowTrackOptions(rowTrack, reciter, surah)
              }
            />
          </SurahOptionsRow>
        </PanelRow>
      );
    },
    [
      playlistData.length,
      selectedReciter,
      selectedRewayatId,
      handleSurahPress,
      handleShowTrackOptions,
      buildTrackOptions,
    ],
  );
  // @ai-end

  const canPlay = useMemo(
    () => playlist.type === 'fully-curated' || selectedReciter !== null,
    [playlist.type, selectedReciter],
  );

  // @ai-start
  // Each surah with the reciter and rewayah it plays in: the playlist's own
  // for curated ones, the picked reciter's for surah-only ones.
  const resolvedItems = useMemo(
    () =>
      playlistData.flatMap(item => {
        const reciterId = item.track.reciterId ?? selectedReciter?.id;
        if (!item.surah || !reciterId) return [];
        return [
          {
            reciter: {id: reciterId},
            surah: {id: item.surah.id},
            track: {
              reciterId,
              surahId: String(item.surah.id),
              rewayatId: item.track.rewayatId ?? selectedRewayatId,
            },
          },
        ];
      }),
    [playlistData, selectedReciter, selectedRewayatId],
  );
  const downloadState = useCollectionDownloadState(resolvedItems);
  const downloadInFlightRef = useRef(false);
  const {
    isDownloaded,
    isDownloadedForPlayback,
    isDownloading,
    isDownloadingWithRewayat,
    setDownloading,
    clearDownloading,
    addDownload,
    setDownloadProgress,
  } = {...useDownloadQueries(), ...useDownloadActions()};

  const handleDownloadAll = useCallback(async () => {
    if (downloadInFlightRef.current || resolvedItems.length === 0) return;
    downloadInFlightRef.current = true;
    showToast(t('systemPlaylist.downloadStarted'), playlist.title, 'none');
    try {
      const summary = await bulkDownloadSurahs(
        resolvedItems.map(item => ({
          surahId: item.surah.id,
          reciterId: item.track.reciterId,
          rewayatId: item.track.rewayatId,
        })),
        {
          downloadSurah,
          isDownloaded,
          isDownloadedWithRewayat: isDownloadedForPlayback,
          isDownloading,
          isDownloadingWithRewayat,
          setDownloading,
          clearDownloading,
          addDownload,
          setDownloadProgress,
        },
      );
      if (summary.failed > 0) {
        showToast(
          t('systemPlaylist.downloadFailedTitle'),
          t('systemPlaylist.downloadFailedMessage', {
            downloaded: summary.downloaded,
            failed: summary.failed,
          }),
          'error',
        );
      } else if (summary.downloaded > 0) {
        showToast(t('systemPlaylist.downloadDone'), playlist.title);
      }
    } catch (error) {
      console.error('System playlist download failed:', error);
      showToast(t('systemPlaylist.downloadFailedTitle'), undefined, 'error');
    } finally {
      downloadInFlightRef.current = false;
    }
  }, [
    resolvedItems,
    playlist.title,
    t,
    isDownloaded,
    isDownloadedForPlayback,
    isDownloading,
    isDownloadingWithRewayat,
    setDownloading,
    clearDownloading,
    addDownload,
    setDownloadProgress,
  ]);

  // "Add to Collection": a copy in the person's own playlists, with the
  // reciters this page plays. Once there (same name), it says so instead.
  const {
    playlists: userPlaylists,
    createPlaylist,
    addToPlaylist,
  } = usePlaylists();
  const alreadyAdded = userPlaylists.some(p => p.name === playlist.title);
  const addingRef = useRef(false);
  const handleAddToCollection = useCallback(async () => {
    if (addingRef.current) return;
    if (alreadyAdded) {
      showToast(t('systemPlaylist.alreadyAdded'), playlist.title, 'none');
      return;
    }
    if (resolvedItems.length === 0) return;
    addingRef.current = true;
    try {
      const used = new Set(userPlaylists.map(p => p.color));
      const color =
        PLAYLIST_COLORS.find(c => !used.has(c)) ?? PLAYLIST_COLORS[0];
      const created = await createPlaylist(
        playlist.title,
        color,
        playlist.description,
      );
      for (const item of resolvedItems) {
        await addToPlaylist(
          created.id,
          item.track.surahId,
          item.track.reciterId,
          item.track.rewayatId,
        );
      }
      showToast(t('systemPlaylist.added'), playlist.title);
    } catch (error) {
      console.error('Add system playlist to collection failed:', error);
      showToast(t('systemPlaylist.addFailed'), undefined, 'error');
    } finally {
      addingRef.current = false;
    }
  }, [
    alreadyAdded,
    resolvedItems,
    userPlaylists,
    createPlaylist,
    addToPlaylist,
    playlist.title,
    playlist.description,
    t,
  ]);

  const menuEntries = useMemo<NativeMenuEntry[]>(
    () => [
      {
        id: 'add',
        title: alreadyAdded
          ? t('systemPlaylist.inCollection')
          : t('systemPlaylist.addToCollection'),
        systemImage: alreadyAdded ? 'checkmark.circle' : 'plus.circle',
        disabled: alreadyAdded,
      },
      {
        id: 'download',
        title: downloadState.allDownloaded
          ? t('lovedScreen.allDownloaded')
          : t('lovedScreen.downloadAll'),
        systemImage: downloadState.allDownloaded
          ? 'checkmark.circle'
          : 'arrow.down.circle',
        disabled: downloadState.allDownloaded || downloadState.hasNoTracks,
      },
    ],
    [alreadyAdded, downloadState, t],
  );
  const onMenuSelect = useCallback(
    (id: string) => {
      if (id === 'add') handleAddToCollection();
      else if (id === 'download') handleDownloadAll();
    },
    [handleAddToCollection, handleDownloadAll],
  );

  // The ••• at the top right, as on a playlist of your own. Without native
  // menus (web) it adds to the collection straight away.
  const renderHeaderRight = useCallback(
    () =>
      nativeMenusAvailable ? (
        <NativeMenu
          entries={menuEntries}
          onSelect={onMenuSelect}
          accessibilityLabel={t('collectionScreen.actions.moreOptions')}>
          <Feather
            name="more-horizontal"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </NativeMenu>
      ) : (
        <Pressable
          onPress={handleAddToCollection}
          hitSlop={8}
          accessibilityRole="button"
          accessibilityLabel={t('systemPlaylist.addToCollection')}>
          <Feather
            name="plus"
            size={moderateScale(20)}
            color={theme.colors.text}
          />
        </Pressable>
      ),
    [menuEntries, onMenuSelect, handleAddToCollection, theme.colors.text, t],
  );

  useCollectionNativeHeader({
    title: playlist.title,
    scrollY,
    hasContent: !loading && playlistData.length > 0,
    headerRight: renderHeaderRight,
  });

  const listHeaderComponent = (
    // The same header as a playlist of your own: cover mosaic with the
    // count and blurb, large title, then Shuffle · Play · Download.
    <CollectionScreenHeader
      category="playlists"
      preview={{
        kind: 'mosaic',
        surahIds: playlist.items.slice(0, 4).map(item => item.surahId),
      }}
      title={playlist.title}
      // The blurb is a sentence, too long for the line beside the cover.
      meta={t('common:counts.surahs', {count: playlist.items.length})}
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
        disabled: !canPlay,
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
        {
          label: downloadState.allDownloaded
            ? t('lovedScreen.allDownloaded')
            : t('lovedScreen.downloadAll'),
          icon: (
            <ActionGlyph
              symbol={downloadState.allDownloaded ? 'checkmark' : 'arrow.down'}
              fallback={
                downloadState.allDownloaded ? 'checkmark' : 'arrow-down'
              }
              color={theme.colors.text}
            />
          ),
          onPress: handleDownloadAll,
          disabled: downloadState.allDownloaded || downloadState.hasNoTracks,
        },
      ]}
      actions={
        <View style={styles.headerActions}>
          <Pressable
            onPress={() => router.back()}
            hitSlop={8}
            accessibilityRole="button"
            accessibilityLabel={t('common:actions.back')}>
            <BackIcon
              size={moderateScale(24)}
              color={theme.colors.text}
              style={flipX}
            />
          </Pressable>
          {renderHeaderRight()}
        </View>
      }
    />
  );
  // @ai-end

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
          {useNativeDriver: true},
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
