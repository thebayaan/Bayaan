// @ai-generated
import React, {useEffect, useMemo, useState} from 'react';
import {
  Keyboard,
  Pressable,
  Text,
  View,
  useWindowDimensions,
} from 'react-native';
import {useRouter} from 'expo-router';
import {Feather} from '@expo/vector-icons';
import {LinearGradient} from 'expo-linear-gradient';
import Color from 'color';
import {useAdhkarRoot} from '@/hooks/useAdhkarStack';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {localizeDigits} from '@/i18n/format';
import {
  getAllSystemPlaylists,
  type SystemPlaylist,
} from '@/data/systemPlaylists';
import {SurahCover} from '@/components/collection/CollectionArt';
import {ReciterImage} from '@/components/ReciterImage';
import {showSheet} from '@/components/sheets/sheetControl';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import {getAllReciters} from '@/services/dataService';
import {adhkarService} from '@/services/adhkar/AdhkarService';
import {useUploadsStore} from '@/store/uploadsStore';
import {PANEL_RADIUS} from '@/components/collection/CollectionPanel';
import {
  ADHKAR_COLOR,
  UPLOADS_COLOR,
} from '@/components/search/SearchResultsPhone';
import type {Reciter} from '@/data/reciterData';

/** The violet of the Recite tile (the app's accent family). */
const RECITE_COLOR = '#5645a1';
const GAP = moderateScale(10);
const SIDE = moderateScale(16);
/** Inset inside a tile; with the 24pt tile corner, inner art gets 12pt. */
const TILE_PAD = moderateScale(12);
const INNER_RADIUS = PANEL_RADIUS - TILE_PAD;

/** Surahs shown on the All surahs tile. */
const SURAH_TILE_IDS = [18, 36, 55, 67];
/** Surahs a playlist tile shows: the first two of its surahs. */
function playlistSurahs(p: SystemPlaylist): number[] {
  return [...new Set(p.items.map(i => i.surahId))].slice(0, 2);
}

/** Opens Which ayah? (Recite to search). */
export function openReciteToSearch() {
  Keyboard.dismiss();
  showSheet('which-ayah');
}

/** The wide violet Recite to search tile. */
export function ReciteTile({compact = false}: {compact?: boolean}) {
  const {theme} = useTheme();
  const {t} = useTranslation('home');
  const styles = useMemo(() => createStyles(theme), [theme]);
  if (!RECITATION_AVAILABLE) return null;
  return (
    <Pressable
      onPress={openReciteToSearch}
      accessibilityRole="button"
      accessibilityLabel={t('search.reciteToSearch')}
      accessibilityHint={t('search.reciteToSearchHint')}
      style={({pressed}) => [
        styles.recite,
        compact && styles.reciteCompact,
        pressed && styles.pressed,
      ]}>
      <LinearGradient
        colors={['#8b7bff', RECITE_COLOR, '#3a2d86']}
        start={{x: 0, y: 0}}
        end={{x: 1, y: 1}}
        style={styles.fill}
      />
      <View style={styles.reciteIcon}>
        <Feather name="mic" size={moderateScale(20)} color="#fff" />
      </View>
      <View style={styles.flex}>
        <Text style={styles.reciteTitle}>{t('search.reciteToSearch')}</Text>
        <Text style={styles.reciteHint} numberOfLines={2}>
          {t('search.reciteToSearchHint')}
        </Text>
      </View>
    </Pressable>
  );
}

function Tile({
  onPress,
  label,
  colors,
  children,
  height,
  title,
  subtitle,
  width,
}: {
  onPress: () => void;
  label: string;
  colors?: [string, string];
  children?: React.ReactNode;
  height: number;
  width: number;
  /** Text at the tile's bottom; without it, `label` sits on a glass bar. */
  title?: string;
  subtitle?: string;
}) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={subtitle ? `${label}, ${subtitle}` : label}
      style={({pressed}) => [
        styles.tile,
        {width, height},
        pressed && styles.pressed,
      ]}>
      {colors ? (
        <LinearGradient
          colors={colors}
          start={{x: 0, y: 0}}
          end={{x: 1, y: 1}}
          style={styles.fill}
        />
      ) : null}
      {children}
      {title ? (
        <View style={styles.tileText}>
          <Text style={styles.tileTitle} numberOfLines={2}>
            {title}
          </Text>
          {subtitle ? (
            <Text style={styles.tileSubtitle} numberOfLines={1}>
              {subtitle}
            </Text>
          ) : null}
        </View>
      ) : (
        <View style={styles.glassLabel}>
          <Text style={styles.glassText} numberOfLines={1}>
            {label}
          </Text>
        </View>
      )}
    </Pressable>
  );
}

const darker = (c: string) => Color(c).mix(Color('#000'), 0.5).hex();

/**
 * The Search tab before anything is typed (direction E, Mosaic): the Recite
 * to search tile, then large tiles for all reciters, all surahs, adhkar and
 * duas, the person's uploads, and every curated playlist, each drawn with
 * its own artwork.
 */
export function SearchMosaic() {
  const adhkarRoot = useAdhkarRoot(); // Stays in the Search tab.
  const {theme} = useTheme();
  const {t} = useTranslation(['home', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const router = useRouter();
  const {width} = useWindowDimensions();
  const col = Math.floor((width - SIDE * 2 - GAP) / 2);

  const [faces, setFaces] = useState<Reciter[]>([]);
  const [reciterCount, setReciterCount] = useState(0);
  const [adhkarCount, setAdhkarCount] = useState(0);
  useEffect(() => {
    let live = true;
    getAllReciters()
      .then(all => {
        if (!live) return;
        setReciterCount(all.length);
        setFaces(all.filter(r => r.image_url).slice(0, 3));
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

  const uploadCount = useUploadsStore(s => s.recitations.length);
  const uploadsLoading = useUploadsStore(s => s.loading);
  useEffect(() => {
    if (uploadsLoading)
      useUploadsStore
        .getState()
        .loadRecitations()
        .catch(() => undefined);
  }, [uploadsLoading]);

  const playlists = useMemo(() => getAllSystemPlaylists(), []);
  const faceSize = moderateScale(40);

  return (
    <View style={styles.root}>
      <Text style={styles.largeTitle} accessibilityRole="header">
        {t('search.title')}
      </Text>
      <ReciteTile />
      <View style={styles.grid}>
        <Tile
          width={col}
          height={moderateScale(118)}
          label={t('search.allReciters')}
          colors={['#1E40AF', '#0b1d55']}
          onPress={() => router.push('/(tabs)/(b.search)/browse-all')}>
          <View style={styles.faces}>
            {faces.map((r, i) => (
              <ReciterImage
                key={r.id}
                imageUrl={r.image_url ?? undefined}
                reciterName={r.name}
                style={[
                  styles.face,
                  {
                    width: faceSize,
                    height: faceSize,
                    borderRadius: faceSize / 2,
                  },
                  i > 0 && styles.faceOverlap,
                ]}
                profileIconSize={faceSize * 0.4}
              />
            ))}
          </View>
          {reciterCount > 0 ? (
            <Text style={styles.cornerCount}>
              {localizeDigits(reciterCount)}
            </Text>
          ) : null}
        </Tile>
        <Tile
          width={col}
          height={moderateScale(118)}
          label={t('search.allSurahs')}
          onPress={() => router.push('/(tabs)/(b.search)/browse-all-surahs')}>
          <View style={styles.coverGrid}>
            {SURAH_TILE_IDS.map(id => (
              <SurahCover key={id} surahId={id} size={col / 2} radius={0} />
            ))}
          </View>
        </Tile>
        <Tile
          width={col}
          height={moderateScale(100)}
          label={t('search.adhkarAndDuas')}
          title={t('search.adhkarAndDuas')}
          subtitle={
            adhkarCount
              ? t('search.collectionsCount', {
                  count: adhkarCount,
                  n: localizeDigits(adhkarCount),
                })
              : undefined
          }
          colors={[ADHKAR_COLOR, darker(ADHKAR_COLOR)]}
          onPress={() => router.push(adhkarRoot)}>
          <Feather
            name="sun"
            size={moderateScale(20)}
            color="#fff"
            style={styles.tileIcon}
          />
        </Tile>
        <Tile
          width={col}
          height={moderateScale(100)}
          label={t('search.yourUploads')}
          title={t('search.yourUploads')}
          subtitle={
            uploadCount
              ? t('search.recitationsCount', {
                  count: uploadCount,
                  n: localizeDigits(uploadCount),
                })
              : t('search.addYourOwn')
          }
          colors={[UPLOADS_COLOR, darker(UPLOADS_COLOR)]}
          onPress={() =>
            router.push('/(tabs)/(c.collection)/collection/uploads')
          }>
          <Feather
            name="upload"
            size={moderateScale(20)}
            color="#fff"
            style={styles.tileIcon}
          />
        </Tile>
        {playlists.map(p => (
          <Tile
            key={p.id}
            width={col}
            height={moderateScale(100)}
            label={p.title}
            title={p.title}
            subtitle={p.subtitle}
            colors={[p.backgroundColor, darker(p.backgroundColor)]}
            onPress={() =>
              router.push(`/(tabs)/(b.search)/system-playlist/${p.id}`)
            }>
            <View style={styles.playlistArt}>
              {playlistSurahs(p).map(id => (
                <SurahCover
                  key={id}
                  surahId={id}
                  size={moderateScale(30)}
                  radius={moderateScale(8)}
                />
              ))}
            </View>
          </Tile>
        ))}
      </View>
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    root: {paddingHorizontal: SIDE, gap: GAP},
    flex: {flex: 1},
    fill: {...{position: 'absolute', top: 0, left: 0, right: 0, bottom: 0}},
    pressed: {opacity: 0.85},
    largeTitle: {
      fontFamily: theme.fonts.extraBold,
      fontSize: '32@ms',
      color: theme.colors.text,
      marginTop: '4@ms',
      marginBottom: '4@ms',
      textAlign: 'left',
    },
    recite: {
      height: '76@ms',
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      overflow: 'hidden',
      flexDirection: 'row',
      alignItems: 'center',
      gap: '12@ms',
      paddingHorizontal: TILE_PAD + 4,
    },
    reciteCompact: {height: '64@ms'},
    reciteIcon: {
      width: '44@ms',
      height: '44@ms',
      borderRadius: '22@ms',
      backgroundColor: 'rgba(255,255,255,0.18)',
      borderWidth: 1,
      borderColor: 'rgba(255,255,255,0.3)',
      alignItems: 'center',
      justifyContent: 'center',
    },
    reciteTitle: {
      fontFamily: theme.fonts.extraBold,
      fontSize: '15@ms',
      color: '#fff',
      textAlign: 'left',
    },
    reciteHint: {
      fontFamily: theme.fonts.medium,
      fontSize: '11.5@ms',
      color: 'rgba(255,255,255,0.82)',
      marginTop: '2@ms',
      textAlign: 'left',
    },
    grid: {flexDirection: 'row', flexWrap: 'wrap', gap: GAP},
    tile: {
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      overflow: 'hidden',
      padding: TILE_PAD,
      backgroundColor: Color(theme.colors.text).alpha(0.06).string(),
    },
    tileIcon: {opacity: 0.9},
    tileText: {
      position: 'absolute',
      start: TILE_PAD,
      end: TILE_PAD,
      bottom: TILE_PAD,
    },
    tileTitle: {
      fontFamily: theme.fonts.extraBold,
      fontSize: '13.5@ms',
      lineHeight: '17@ms',
      color: '#fff',
      textAlign: 'left',
    },
    tileSubtitle: {
      fontFamily: theme.fonts.medium,
      fontSize: '11@ms',
      color: 'rgba(255,255,255,0.8)',
      marginTop: '2@ms',
      textAlign: 'left',
    },
    glassLabel: {
      position: 'absolute',
      start: TILE_PAD,
      end: TILE_PAD,
      bottom: TILE_PAD,
      borderRadius: INNER_RADIUS,
      borderCurve: 'continuous',
      backgroundColor: 'rgba(255,255,255,0.22)',
      borderWidth: 1,
      borderColor: 'rgba(255,255,255,0.35)',
      paddingHorizontal: '10@ms',
      paddingVertical: '6@ms',
    },
    glassText: {
      fontFamily: theme.fonts.extraBold,
      fontSize: '12.5@ms',
      color: '#fff',
      textAlign: 'left',
    },
    faces: {flexDirection: 'row'},
    face: {borderWidth: 2, borderColor: '#1E40AF'},
    faceOverlap: {marginStart: '-12@ms'},
    cornerCount: {
      position: 'absolute',
      top: TILE_PAD,
      end: TILE_PAD,
      fontFamily: theme.fonts.extraBold,
      fontSize: '12@ms',
      color: 'rgba(255,255,255,0.75)',
    },
    coverGrid: {
      position: 'absolute',
      top: 0,
      left: 0,
      right: 0,
      bottom: 0,
      flexDirection: 'row',
      flexWrap: 'wrap',
    },
    playlistArt: {
      position: 'absolute',
      top: TILE_PAD,
      end: TILE_PAD,
      flexDirection: 'row',
      gap: '4@ms',
    },
  });
