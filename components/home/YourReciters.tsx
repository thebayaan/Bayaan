// @ai-generated
// Your reciters: the reciters someone keeps coming back to, as round
// photos. Their favourites first, newest first, then the reciters they
// played lately. Hidden for someone with neither.
import React, {useCallback, useMemo} from 'react';
import {ScrollView, StyleSheet, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import {moderateScale} from '@/utils/scale';
import {RECITERS, type Reciter} from '@/data/reciterData';
import {getReciterDisplayName} from '@/i18n/format';
import {useFavoriteReciters} from '@/hooks/useFavoriteReciters';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {ReciterImage} from '@/components/ReciterImage';
import {
  HOME_MARGIN,
  HomeSectionTitle,
  PressScale,
  ignoreHaptics,
  useCatalogVersion,
  useHomeColors,
} from './homeKit';

const PHOTO = moderateScale(60);
const MAX = 12;

function useYourReciters(): {reciters: Reciter[]; hasFavorites: boolean} {
  const {favoriteReciters} = useFavoriteReciters();
  const recentTracks = useRecentlyPlayedStore(s => s.recentTracks);
  const catalogVersion = useCatalogVersion();
  return useMemo(() => {
    const out: Reciter[] = [];
    const seen = new Set<string>();
    const add = (reciter: Reciter | undefined) => {
      if (!reciter || seen.has(reciter.id) || out.length >= MAX) return;
      seen.add(reciter.id);
      out.push(reciter);
    };
    [...favoriteReciters]
      .sort((a, b) => b.favoritedAt - a.favoritedAt)
      .forEach(add);
    for (const track of recentTracks) {
      if (track.isUserUpload || !track.reciter?.id) continue;
      // The catalogue's entry, with its current photo and name.
      add(RECITERS.find(r => r.id === track.reciter.id));
    }
    return {reciters: out, hasFavorites: favoriteReciters.length > 0};
    // RECITERS fills after launch: read it again when it does.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [favoriteReciters, recentTracks, catalogVersion]);
}

export function YourReciters() {
  const {t} = useTranslation('home');
  const router = useRouter();
  const colors = useHomeColors();
  const {reciters, hasFavorites} = useYourReciters();
  const open = useCallback(
    (reciter: Reciter) => {
      Haptics.selectionAsync().catch(ignoreHaptics);
      router.push({
        pathname: '/(tabs)/(a.home)/reciter/[id]',
        params: {id: reciter.id},
      });
    },
    [router],
  );
  if (reciters.length === 0) return null;

  return (
    <View>
      <HomeSectionTitle
        title={t('reciters.title')}
        action={hasFavorites ? t('seeAll') : undefined}
        onAction={() =>
          // The Collection tab's list, with its home under it.
          router.push('/collection/favorite-reciters', {withAnchor: true})
        }
      />
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        contentContainerStyle={styles.shelf}>
        {reciters.map(reciter => {
          const name = getReciterDisplayName(reciter);
          return (
            <PressScale
              key={reciter.id}
              onPress={() => open(reciter)}
              scaleTo={0.94}
              accessibilityRole="button"
              accessibilityLabel={name}
              style={styles.cell}>
              <View style={[styles.photo, {backgroundColor: colors.chip}]}>
                <ReciterImage
                  imageUrl={reciter.image_url ?? undefined}
                  reciterName={reciter.name}
                  style={styles.photoFill}
                  profileIconSize={PHOTO * 0.4}
                />
              </View>
              <Text
                style={[styles.name, {color: colors.text}]}
                numberOfLines={2}>
                {name}
              </Text>
            </PressScale>
          );
        })}
      </ScrollView>
    </View>
  );
}

const styles = StyleSheet.create({
  shelf: {
    paddingHorizontal: HOME_MARGIN,
    gap: moderateScale(15),
  },
  cell: {
    width: PHOTO,
    alignItems: 'center',
    gap: moderateScale(7.5),
  },
  photo: {
    width: PHOTO,
    height: PHOTO,
    borderRadius: PHOTO / 2,
    overflow: 'hidden',
  },
  photoFill: {
    width: '100%',
    height: '100%',
  },
  name: {
    width: PHOTO + moderateScale(14),
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(11.5),
    lineHeight: moderateScale(14.5),
    textAlign: 'center',
  },
});
