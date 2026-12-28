// @ai-generated
import React, {useCallback, useMemo, useState} from 'react';
import {Pressable, Text, View} from 'react-native';
import {useFocusEffect, useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import {SETTINGS_ROW_INSET} from '@/components/settings/SettingsList';
import {Theme} from '@/utils/themeUtils';
import {flipX} from '@/utils/rtl';
import {useLoved} from '@/hooks/useLoved';
import {usePlaylists} from '@/hooks/usePlaylists';
import {usePlaylistCovers} from '@/hooks/useCollectionPreviews';
import {useFavoriteReciters} from '@/hooks/useFavoriteReciters';
import {useDownloads} from '@/services/player/store/downloadSelectors';
import {useUploadsStore, getCustomReciterName} from '@/store/uploadsStore';
import {getReciterByIdSync, getSurahById} from '@/services/dataService';
import {verseAnnotationService} from '@/services/verse-annotations/VerseAnnotationService';
import {
  getReciterDisplayName,
  getSurahDisplayName,
  localizeDigits,
} from '@/i18n/format';
import {
  rankCollectionItems,
  rankList,
  rankReciters,
  rankVerseItems,
} from '@/utils/search/filterList';
import type {SearchField as IndexField} from '@/utils/search/createSearchIndex';
import {
  CollectionPreview,
  type CollectionCategoryId,
  type CollectionPreviewData,
} from '@/components/collection/CollectionArt';
import {ReciterImage} from '@/components/ReciterImage';
import {SearchEmptyState} from '@/components/search/SearchEmptyState';
import {
  SearchScopePills,
  type SearchScopePillItem,
} from '@/components/search/SearchScopePills';
import {SearchResultGroup} from '@/components/search/SearchResultGroup';
import type {UserPlaylist} from '@/services/playlist/PlaylistService';
import type {VerseBookmark, VerseNote} from '@/types/verse-annotations';

interface Result {
  key: string;
  title: string;
  subtitle?: string;
  art: React.ReactNode;
  onPress: () => void;
}

interface Group {
  id: CollectionCategoryId;
  label: string;
  results: Result[];
  /** Opens the category's own screen with the same search. */
  seeAll: () => void;
}

const PER_GROUP = 4;

const PLAYLIST_FIELDS: readonly IndexField<UserPlaylist>[] = [
  {get: p => p.name, weight: 1},
  {get: p => p.description ?? '', weight: 0.7},
];

/**
 * Search across everything saved in the Collection tab, grouped by where
 * each result lives. Uses the shared fuzzy ranker (`rankSurahs`, `rankReciters`,
 * `rankList`) and the shared Quran reference parser (`matchesVerseReference`),
 * returning results in relevance order.
 */
export function CollectionSearchResults({query}: {query: string}) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation(['collection', 'common']);
  const router = useRouter();
  const {lovedTracks} = useLoved();
  const {playlists} = usePlaylists();
  const playlistCovers = usePlaylistCovers(playlists);
  const {favoriteReciters} = useFavoriteReciters();
  const downloads = useDownloads();
  const uploads = useUploadsStore(s => s.recitations);
  const [bookmarks, setBookmarks] = useState<VerseBookmark[]>([]);
  const [notes, setNotes] = useState<VerseNote[]>([]);
  const [scope, setScope] = useState<CollectionCategoryId | 'all'>('all');

  useFocusEffect(
    useCallback(() => {
      let live = true;
      verseAnnotationService
        .getAllBookmarks()
        .then(b => live && setBookmarks(b))
        .catch(() => undefined);
      verseAnnotationService
        .getAllNotes()
        .then(n => live && setNotes(n))
        .catch(() => undefined);
      return () => {
        live = false;
      };
    }, []),
  );

  const groups = useMemo<Group[]>(() => {
    const q = query.trim();
    const open = (pathname: string) => () =>
      router.push({pathname: pathname as never, params: {q}});
    const art = (
      category: CollectionCategoryId,
      data: CollectionPreviewData,
    ) => (
      <CollectionPreview
        category={category}
        data={data}
        size={moderateScale(40)}
      />
    );
    const verseLabel = (surahNumber: number, ayahNumber: number) => {
      const surah = getSurahById(surahNumber);
      const ref = localizeDigits(`${surahNumber}:${ayahNumber}`);
      return surah ? `${getSurahDisplayName(surah)} ${ref}` : ref;
    };

    const emptyAll: Group[] = [
      {
        id: 'loved',
        label: t('collectionScreen.loved'),
        results: [],
        seeAll: open('/collection/loved'),
      },
      {
        id: 'playlists',
        label: t('common:terms.playlists'),
        results: [],
        seeAll: open('/collection/playlists'),
      },
      {
        id: 'downloads',
        label: t('common:terms.downloads'),
        results: [],
        seeAll: open('/collection/downloads'),
      },
      {
        id: 'bookmarks',
        label: t('common:terms.bookmarks'),
        results: [],
        seeAll: open('/collection/bookmarks'),
      },
      {
        id: 'notes',
        label: t('collectionScreen.notes'),
        results: [],
        seeAll: open('/collection/notes'),
      },
      {
        id: 'reciters',
        label: t('common:terms.reciters'),
        results: [],
        seeAll: open('/collection/favorite-reciters'),
      },
      {
        id: 'uploads',
        label: t('common:terms.uploads'),
        results: [],
        seeAll: open('/collection/uploads'),
      },
    ];
    if (!q) return emptyAll;

    const lovedEnriched = [...lovedTracks]
      .sort((a, b) => b.timestamp - a.timestamp)
      .flatMap(track => {
        const surah = getSurahById(Number(track.surahId));
        if (!surah) return [];
        const reciter = getReciterByIdSync(track.reciterId);
        return [{track, surah, reciter}];
      });

    const loved: Result[] = rankCollectionItems(lovedEnriched, q, {
      getSurah: item => item.surah,
      getReciter: item => item.reciter,
    }).map(({track, surah, reciter}) => ({
      key: `loved-${track.reciterId}-${track.surahId}-${track.rewayatId}-${track.userRecitationId}`,
      title: getSurahDisplayName(surah),
      subtitle: reciter ? getReciterDisplayName(reciter) : '',
      art: art('loved', {kind: 'cover', surahId: surah.id}),
      onPress: open('/collection/loved'),
    }));

    const playlistResults: Result[] = rankList(
      playlists,
      q,
      PLAYLIST_FIELDS,
    ).map(p => ({
      key: `playlist-${p.id}`,
      title: p.name,
      subtitle: t('common:counts.surahs', {count: p.itemCount}),
      art: art(
        'playlists',
        (playlistCovers[p.id]?.length ?? 0) > 0
          ? {kind: 'mosaic', surahIds: playlistCovers[p.id]}
          : null,
      ),
      onPress: () => router.push(`/playlist/${p.id}` as never),
    }));

    const downloadsEnriched = downloads
      .filter(d => d.status === 'completed')
      .flatMap(d => {
        const surah = getSurahById(Number(d.surahId));
        if (!surah) return [];
        const reciter = getReciterByIdSync(d.reciterId);
        return [{download: d, surah, reciter}];
      });

    const downloadResults: Result[] = rankCollectionItems(
      downloadsEnriched,
      q,
      {
        getSurah: item => item.surah,
        getReciter: item => item.reciter,
      },
    ).map(({download: d, surah, reciter}) => ({
      key: `download-${d.reciterId}-${d.surahId}-${d.rewayatId}`,
      title: getSurahDisplayName(surah),
      subtitle: reciter ? getReciterDisplayName(reciter) : '',
      art: art('downloads', {
        kind: 'cover',
        surahId: surah.id,
        badge: 'download',
      }),
      onPress: open('/collection/downloads'),
    }));

    const sortedBookmarks = [...bookmarks].sort(
      (a, b) => b.createdAt - a.createdAt,
    );
    const bookmarkResults: Result[] = rankVerseItems(sortedBookmarks, q, {
      getSurahNumber: b => b.surahNumber,
      getAyahNumber: b => b.ayahNumber,
      getSurah: b => getSurahById(b.surahNumber),
    }).map(b => ({
      key: `bookmark-${b.id}`,
      title: verseLabel(b.surahNumber, b.ayahNumber),
      art: art('bookmarks', {
        kind: 'verse',
        surahNumber: b.surahNumber,
        ayahNumber: b.ayahNumber,
      }),
      onPress: open('/collection/bookmarks'),
    }));

    const sortedNotes = [...notes].sort((a, b) => b.updatedAt - a.updatedAt);
    const noteResults: Result[] = rankVerseItems(sortedNotes, q, {
      getSurahNumber: n => n.surahNumber,
      getAyahNumber: n => n.ayahNumber,
      getSurah: n => getSurahById(n.surahNumber),
      getText: n => n.content,
    }).map(n => ({
      key: `note-${n.id}`,
      title: t('collectionScreen.summary.quote', {
        text: n.content.split('\n')[0],
      }),
      subtitle: verseLabel(n.surahNumber, n.ayahNumber),
      art: art('notes', {kind: 'note'}),
      onPress: open('/collection/notes'),
    }));

    const reciterResults: Result[] = rankReciters(q, favoriteReciters).map(
      r => ({
        key: `reciter-${r.id}`,
        title: getReciterDisplayName(r),
        art: (
          <ReciterImage
            imageUrl={r.image_url ?? undefined}
            reciterName={r.name}
            style={styles.face}
            profileIconSize={moderateScale(18)}
          />
        ),
        onPress: () => router.push(`/reciter/${r.id}` as never),
      }),
    );

    const uploadResults: Result[] = rankCollectionItems(uploads, q, {
      getSurah: u => (u.surahNumber ? getSurahById(u.surahNumber) : undefined),
      getReciter: u =>
        u.reciterId ? getReciterByIdSync(u.reciterId) : undefined,
      getExtraText: u => [
        u.title,
        u.originalFilename,
        u.category,
        // A reciter the person added is not in the catalogue.
        u.customReciterId ? getCustomReciterName(u.customReciterId) : null,
      ],
    }).map(u => {
      const surah = u.surahNumber ? getSurahById(u.surahNumber) : undefined;
      return {
        key: `upload-${u.id}`,
        title:
          u.title ?? (surah ? getSurahDisplayName(surah) : u.originalFilename),
        art: art(
          'uploads',
          u.surahNumber
            ? {kind: 'cover', surahId: u.surahNumber, badge: 'upload'}
            : null,
        ),
        onPress: open('/collection/uploads'),
      };
    });

    return [
      {...emptyAll[0], results: loved},
      {...emptyAll[1], results: playlistResults},
      {...emptyAll[2], results: downloadResults},
      {...emptyAll[3], results: bookmarkResults},
      {...emptyAll[4], results: noteResults},
      {...emptyAll[5], results: reciterResults},
      {...emptyAll[6], results: uploadResults},
    ];
  }, [
    query,
    router,
    lovedTracks,
    playlists,
    playlistCovers,
    downloads,
    bookmarks,
    notes,
    favoriteReciters,
    uploads,
    styles.face,
    t,
  ]);

  const q = query.trim();
  const shown = groups.filter(
    g => g.results.length > 0 && (scope === 'all' || g.id === scope),
  );

  const scopeItems = useMemo<
    SearchScopePillItem<CollectionCategoryId | 'all'>[]
  >(
    () => [
      {id: 'all', label: t('collectionScreen.search.all')},
      ...groups.map(g => ({
        id: g.id,
        label: g.label,
        count: q ? g.results.length : undefined,
      })),
    ],
    [groups, q, t],
  );

  return (
    <View style={styles.root}>
      {/* The category pills are there from the first tap, so a search can
          be narrowed before anything is typed. */}
      <SearchScopePills
        items={scopeItems}
        selectedId={scope}
        onSelect={setScope}
        style={styles.chipsScroller}
      />
      {!q ? (
        <SearchEmptyState
          heading={t('collectionScreen.search.placeholder')}
          hint={t('collectionScreen.search.hint')}
          ghostRows={2}
          style={styles.emptyPanel}
        />
      ) : shown.length === 0 ? (
        <SearchEmptyState
          query={q}
          hint={t('collectionScreen.search.hint')}
          ghostRows={2}
          style={styles.emptyPanel}
        />
      ) : null}
      {shown.map(group => {
        const rows =
          scope === 'all' ? group.results.slice(0, PER_GROUP) : group.results;
        const more = group.results.length - rows.length;
        return (
          <SearchResultGroup
            key={group.id}
            title={group.label}
            seeAllLabel={
              more > 0
                ? t('collectionScreen.search.seeAll', {
                    total: localizeDigits(group.results.length),
                    name: group.label,
                  })
                : undefined
            }
            onSeeAll={more > 0 ? group.seeAll : undefined}>
            {rows.map(r => (
              <Pressable
                key={r.key}
                onPress={r.onPress}
                accessibilityRole="button"
                accessibilityLabel={
                  r.subtitle ? `${r.title}, ${r.subtitle}` : r.title
                }
                style={styles.row}>
                {r.art}
                <View style={styles.text}>
                  <Text style={styles.title} numberOfLines={1}>
                    {r.title}
                  </Text>
                  {r.subtitle ? (
                    <Text style={styles.subtitle} numberOfLines={1}>
                      {r.subtitle}
                    </Text>
                  ) : null}
                </View>
                <Feather
                  name="chevron-right"
                  size={moderateScale(18)}
                  color={Color(theme.colors.text).alpha(0.35).string()}
                  style={flipX}
                />
              </Pressable>
            ))}
          </SearchResultGroup>
        );
      })}
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    root: {gap: '18@ms'},
    // Runs edge to edge under the 16pt screen margin.
    chipsScroller: {marginHorizontal: '-16@ms'},
    emptyPanel: {marginHorizontal: 0},
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: '12@ms',
      minHeight: '58@ms',
      paddingVertical: '9@ms',
      paddingHorizontal: SETTINGS_ROW_INSET,
    },
    face: {width: '40@ms', height: '40@ms', borderRadius: '20@ms'},
    text: {flex: 1, minWidth: 0},
    title: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '14.5@ms',
      color: theme.colors.text,
    },
    subtitle: {
      fontFamily: theme.fonts.regular,
      fontSize: '12@ms',
      color: theme.colors.textSecondary,
      marginTop: '1@ms',
    },
  });
