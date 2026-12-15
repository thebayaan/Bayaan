// @ai-generated
// Home's two image shelves: the adhkar categories (the shelves Home's cards,
// with See all opening the library and Saved adhkar), and the listener's
// own playlists, drawn as the Collection tab draws them.
import React, {useMemo} from 'react';
import {ScrollView, StyleSheet, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import Color from 'color';
import {moderateScale} from '@/utils/scale';
import {useAdhkarStore} from '@/store/adhkarStore';
import {AdhkarBentoCard} from '@/components/adhkar/AdhkarBentoCard';
import type {SuperCategory} from '@/types/adhkar';
import {usePlaylists} from '@/hooks/usePlaylists';
import {usePlaylistCovers} from '@/hooks/useCollectionPreviews';
import {SurahMosaic} from '@/components/collection/CollectionArt';
import {PlaylistIcon} from '@/components/Icons';
import {
  HOME_MARGIN,
  HomeSectionTitle,
  PressScale,
  ignoreHaptics,
  useHomeColors,
} from './homeKit';

const PLAYLIST_TILE = moderateScale(132);
const PLAYLIST_FALLBACK = '#6366F1';

function Shelf({gap, children}: {gap: number; children: React.ReactNode}) {
  return (
    <ScrollView
      horizontal
      showsHorizontalScrollIndicator={false}
      contentContainerStyle={[styles.shelf, {gap}]}>
      {children}
    </ScrollView>
  );
}

export function AdhkarShelf() {
  const {t} = useTranslation(['home', 'common']);
  const router = useRouter();
  const main = useAdhkarStore(s => s.mainSuperCategories);
  const loaded = useAdhkarStore(s => s.superCategoriesLoaded);
  // The adhkar screen's two columns, read across: morning, evening…
  const categories = useMemo(() => {
    const byColumn = (column: 'left' | 'right') =>
      main
        .filter(c => c.column === column)
        .sort((a, b) => a.sortOrder - b.sortOrder);
    const left = byColumn('left');
    const right = byColumn('right');
    const out: SuperCategory[] = [];
    for (let i = 0; i < Math.max(left.length, right.length); i++) {
      if (left[i]) out.push(left[i]);
      if (right[i]) out.push(right[i]);
    }
    return out;
  }, [main]);
  if (!loaded || categories.length === 0) return null;
  return (
    <View>
      <HomeSectionTitle
        title={t('common:terms.adhkar')}
        action={t('seeAll')}
        onAction={() => router.push('/(tabs)/(a.home)/adhkar')}
      />
      <Shelf gap={moderateScale(8)}>
        {categories.map(category => (
          <AdhkarBentoCard
            key={category.id}
            category={category}
            width={moderateScale(140)}
            height={moderateScale(100)}
          />
        ))}
      </Shelf>
    </View>
  );
}

export function PlaylistsShelf() {
  const {t} = useTranslation(['home', 'common']);
  const router = useRouter();
  const colors = useHomeColors();
  const {playlists} = usePlaylists();
  const shown = useMemo(() => playlists.slice(0, 12), [playlists]);
  const covers = usePlaylistCovers(shown);
  if (shown.length === 0) return null;
  return (
    <View>
      <HomeSectionTitle
        title={t('sections.yourPlaylists')}
        action={t('seeAll')}
        onAction={() =>
          // The Collection tab's list, with its home under it.
          router.push('/collection/playlists', {withAnchor: true})
        }
      />
      <Shelf gap={moderateScale(11.5)}>
        {shown.map(playlist => {
          const surahIds = covers[playlist.id] ?? [];
          const tint = playlist.color || PLAYLIST_FALLBACK;
          return (
            <PressScale
              key={playlist.id}
              onPress={() => {
                Haptics.selectionAsync().catch(ignoreHaptics);
                router.push({
                  pathname: '/(tabs)/(a.home)/playlist/[id]',
                  params: {id: playlist.id},
                });
              }}
              scaleTo={0.96}
              accessibilityRole="button"
              accessibilityLabel={playlist.name}
              style={styles.playlist}>
              {surahIds.length > 0 ? (
                <SurahMosaic surahIds={surahIds} size={PLAYLIST_TILE} />
              ) : (
                <View
                  style={[
                    styles.emptyArt,
                    {backgroundColor: Color(tint).alpha(0.18).string()},
                  ]}>
                  <PlaylistIcon color={tint} size={PLAYLIST_TILE * 0.3} />
                </View>
              )}
              <Text
                style={[styles.playlistName, {color: colors.text}]}
                numberOfLines={1}>
                {playlist.name}
              </Text>
              <Text
                style={[styles.playlistCount, {color: colors.secondary}]}
                numberOfLines={1}>
                {t('common:counts.surahs', {count: playlist.itemCount})}
              </Text>
            </PressScale>
          );
        })}
      </Shelf>
    </View>
  );
}

const styles = StyleSheet.create({
  shelf: {
    paddingHorizontal: HOME_MARGIN,
  },
  playlist: {
    width: PLAYLIST_TILE,
  },
  emptyArt: {
    width: PLAYLIST_TILE,
    height: PLAYLIST_TILE,
    borderRadius: Math.round(PLAYLIST_TILE * 0.2),
    borderCurve: 'continuous',
    alignItems: 'center',
    justifyContent: 'center',
  },
  playlistName: {
    marginTop: moderateScale(7.5),
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(13.5),
    textAlign: 'left',
  },
  playlistCount: {
    marginTop: moderateScale(2),
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(11.5),
    textAlign: 'left',
  },
});
