// @ai-generated
import React, {useEffect, useMemo, useState} from 'react';
import {Keyboard, Pressable, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useAdhkarRoot} from '@/hooks/useAdhkarStack';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import {flipX} from '@/utils/rtl';
import type {Theme} from '@/utils/themeUtils';
import {localizeDigits} from '@/i18n/format';
import {
  getAllSystemPlaylists,
  type SystemPlaylist,
} from '@/data/systemPlaylists';
import {
  CollectionPreview,
  SurahMosaic,
} from '@/components/collection/CollectionArt';
import {
  CollectionGridTile,
  GRID_GAP,
  GRID_PADDING,
  useGridTileWidth,
} from '@/components/collection/CollectionGridTile';
import {
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
  usePanelColor,
} from '@/components/collection/CollectionPanel';
import {MicrophoneIcon} from '@/components/Icons';
import {AdhkarArt} from '@/components/search/AdhkarArt';
import {showSheet} from '@/components/sheets/sheetControl';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import {getAllReciters} from '@/services/dataService';
import {adhkarService} from '@/services/adhkar/AdhkarService';
import {useUploadsStore} from '@/store/uploadsStore';
import type {Reciter} from '@/data/reciterData';
import {openReciteToSearch, ReciteTile} from './ReciteCard';

export {openReciteToSearch, ReciteTile};

/** Corner of the grid artwork, as the Collection grids. */
const TILE_ART_RADIUS = moderateScale(18);
/** Surahs shown on the All surahs tile. */
const SURAH_TILE_IDS = [18, 36, 55, 67];
/** The adhkar collection whose artwork stands for all of them. */
const ADHKAR_TILE_ID = 'morning-adhkar';

/** Up to four surahs of a playlist, for its mosaic. */
function playlistSurahs(p: SystemPlaylist): number[] {
  return [...new Set(p.items.map(i => i.surahId))].slice(0, 4);
}

/**
 * The Search tab before anything is typed (direction E, Mosaic), in the
 * Collection grid's language: Recite to search, then square artwork tiles
 * with their titles under them for all reciters, all surahs, adhkar and
 * duas, the person's uploads, and every curated playlist. Colour comes
 * from the artwork only (reciter photos, surah covers, adhkar images).
 */
export function SearchMosaic() {
  const adhkarRoot = useAdhkarRoot(); // Stays in the Search tab.
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const router = useRouter();
  const tile = useGridTileWidth(2);

  const [faces, setFaces] = useState<Reciter[]>([]);
  const [reciterCount, setReciterCount] = useState(0);
  const [adhkarCount, setAdhkarCount] = useState(0);
  useEffect(() => {
    let live = true;
    getAllReciters()
      .then(all => {
        if (!live) return;
        setReciterCount(all.length);
        setFaces(all.filter(r => r.image_url).slice(0, 4));
      })
      .catch(() => undefined);
    adhkarService
      .getAllSuperCategories()
      .then(all => live && setAdhkarCount(all.length))
      .catch(() => undefined);
    return () => {
      live = false;
    };
  }, []);

  const uploads = useUploadsStore(s => s.recitations);
  const uploadsLoading = useUploadsStore(s => s.loading);
  useEffect(() => {
    if (uploadsLoading)
      useUploadsStore
        .getState()
        .loadRecitations()
        .catch(() => undefined);
  }, [uploadsLoading]);
  const uploadSurah = uploads.find(u => u.surahNumber)?.surahNumber;

  const playlists = useMemo(() => getAllSystemPlaylists(), []);

  return (
    <View style={styles.root}>
      <ReciteTile />
      <View style={styles.grid}>
        <CollectionGridTile
          width={tile}
          art={
            <CollectionPreview
              category="reciters"
              data={faces.length ? {kind: 'faces', reciters: faces} : null}
              size={tile}
              radius={TILE_ART_RADIUS}
            />
          }
          title={t('search.allReciters')}
          subtitle={
            reciterCount
              ? t('common:counts.reciters', {count: reciterCount})
              : undefined
          }
          onPress={() => router.push('/(tabs)/(b.search)/browse-all')}
        />
        <CollectionGridTile
          width={tile}
          art={
            <SurahMosaic
              surahIds={SURAH_TILE_IDS}
              size={tile}
              radius={TILE_ART_RADIUS}
            />
          }
          title={t('search.allSurahs')}
          subtitle={t('common:counts.surahs', {count: 114})}
          onPress={() => router.push('/(tabs)/(b.search)/browse-all-surahs')}
        />
        <CollectionGridTile
          width={tile}
          art={
            <AdhkarArt
              superId={ADHKAR_TILE_ID}
              size={tile}
              radius={TILE_ART_RADIUS}
            />
          }
          title={t('search.adhkarAndDuas')}
          subtitle={
            adhkarCount
              ? t('search.collectionsCount', {
                  count: adhkarCount,
                  n: localizeDigits(adhkarCount),
                })
              : undefined
          }
          onPress={() => router.push(adhkarRoot)}
        />
        <CollectionGridTile
          width={tile}
          art={
            <CollectionPreview
              category="uploads"
              data={
                uploadSurah
                  ? {kind: 'cover', surahId: uploadSurah, badge: 'upload'}
                  : null
              }
              size={tile}
              radius={TILE_ART_RADIUS}
            />
          }
          title={t('search.yourUploads')}
          subtitle={
            uploads.length
              ? t('search.recitationsCount', {
                  count: uploads.length,
                  n: localizeDigits(uploads.length),
                })
              : t('search.addYourOwn')
          }
          // Another tab: withAnchor puts Library's home under Uploads when
          // that tab is not opened yet, or it would hold Uploads only.
          onPress={() =>
            router.push('/(tabs)/(c.collection)/collection/uploads', {
              withAnchor: true,
            })
          }
        />
        {playlists.map(p => (
          <CollectionGridTile
            key={p.id}
            width={tile}
            art={
              <SurahMosaic
                surahIds={playlistSurahs(p)}
                size={tile}
                radius={TILE_ART_RADIUS}
              />
            }
            title={p.title}
            subtitle={p.subtitle}
            onPress={() =>
              router.push(`/(tabs)/(b.search)/system-playlist/${p.id}`)
            }
          />
        ))}
      </View>
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    root: {paddingHorizontal: GRID_PADDING, gap: '20@ms'},
    flex: {flex: 1},
    pressed: {opacity: 0.7},
    recite: {
      minHeight: '72@ms',
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      flexDirection: 'row',
      alignItems: 'center',
      gap: '12@ms',
      paddingHorizontal: PANEL_ROW_PADDING,
      paddingVertical: '12@ms',
    },
    reciteCompact: {minHeight: '64@ms'},
    reciteIcon: {
      width: '44@ms',
      height: '44@ms',
      borderRadius: '22@ms',
      backgroundColor: Color(theme.colors.text).alpha(0.07).string(),
      alignItems: 'center',
      justifyContent: 'center',
    },
    reciteTitle: {
      fontFamily: theme.fonts.bold,
      fontSize: '15@ms',
      color: theme.colors.text,
      textAlign: 'left',
    },
    reciteHint: {
      fontFamily: theme.fonts.medium,
      fontSize: '12@ms',
      color: theme.colors.textSecondary,
      marginTop: '2@ms',
      textAlign: 'left',
    },
    grid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      columnGap: GRID_GAP,
      rowGap: '18@ms',
    },
  });
