// @ai-generated
// Find a voice: the reciter collections as chips (featured, a place to
// start, tajweed, memorization, follow along, exclusives) and the rewayat,
// each showing its first few in one panel, with a way to every reciter
// under it. Someone new starts on "Start here".
import React, {useMemo, useState} from 'react';
import {Pressable, ScrollView, StyleSheet, Text, View} from 'react-native';
import {useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import {moderateScale} from '@/utils/scale';
import type {Reciter} from '@/data/reciterData';
import {getAllRewayatTypes, getRecitersByRewayat} from '@/data/rewayat';
import type {RewayatInfo} from '@/data/rewayat';
import {getReciterDisplayName} from '@/i18n/format';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {useTimestampStore} from '@/store/timestampStore';
import type {HomeRowId} from '@/config/branding';
import {ReciterImage} from '@/components/ReciterImage';
import {
  PANEL_ART_GAP,
  PANEL_ART_SIZE,
  PANEL_ROW_PADDING,
  PANEL_ROW_VERTICAL,
  PanelRow,
} from '@/components/collection/CollectionPanel';
import {showSheet} from '@/components/sheets/sheetControl';
import {useNativeOptionsMenu} from '@/components/sheets/options/OptionsMenu';
import {HomeCardMenu} from '@/components/sheets/options/homeCardOptions';
import {
  HOME_MARGIN,
  HomeSectionTitle,
  HomeSymbol,
  PressScale,
  ReciterFaces,
  ignoreHaptics,
  useCatalogVersion,
  useHomeColors,
} from './homeKit';
import {HOME_COLLECTIONS, type HomeCollectionId} from './homeCollections';

/** Rows the panel shows; See all opens the rest of a collection. */
const ROWS = 4;
const FACE = moderateScale(34);
/** Two faces, the second overlapping the first by a third. */
const FACES_WIDTH = FACE * 2 - FACE * 0.32;

type ChipId = HomeCollectionId | 'rewayat';

const CHIP_LABEL: Record<
  ChipId,
  | 'voices.chips.featured'
  | 'voices.chips.startHere'
  | 'voices.chips.tajweed'
  | 'voices.chips.memorization'
  | 'voices.chips.followAlong'
  | 'voices.chips.exclusives'
  | 'voices.chips.rewayat'
> = {
  featured: 'voices.chips.featured',
  'new-to-quran': 'voices.chips.startHere',
  tajweed: 'voices.chips.tajweed',
  memorization: 'voices.chips.memorization',
  'follow-along': 'voices.chips.followAlong',
  exclusives: 'voices.chips.exclusives',
  rewayat: 'voices.chips.rewayat',
};

type Chip =
  | {id: HomeCollectionId; kind: 'reciters'; list: Reciter[]}
  | {id: 'rewayat'; kind: 'rewayat'; list: RewayatInfo[]};

/** Two faces for a rewayah, preferring reciters with a photo. */
function facesFor(list: Reciter[]): Reciter[] {
  const withPhoto = list.filter(r => !!r.image_url);
  return (withPhoto.length >= 2 ? withPhoto : list).slice(0, 2);
}

function ReciterRow({
  reciter,
  first,
  last,
}: {
  reciter: Reciter;
  first: boolean;
  last: boolean;
}) {
  const {t} = useTranslation('home');
  const router = useRouter();
  const colors = useHomeColors();
  const nativeMenu = useNativeOptionsMenu();
  const name = getReciterDisplayName(reciter);
  const payload = {
    reciterId: reciter.id,
    reciterName: name,
    variant: 'reciter' as const,
  };
  return (
    <PanelRow first={first} last={last}>
      <PressScale
        onPress={() => {
          Haptics.selectionAsync().catch(ignoreHaptics);
          router.push({
            pathname: '/(tabs)/(a.home)/reciter/[id]',
            params: {id: reciter.id},
          });
        }}
        scaleTo={0.98}
        accessibilityRole="button"
        accessibilityLabel={name}
        style={styles.row}>
        <View style={[styles.photo, {backgroundColor: colors.chip}]}>
          <ReciterImage
            imageUrl={reciter.image_url ?? undefined}
            reciterName={reciter.name}
            style={styles.photoFill}
            profileIconSize={PANEL_ART_SIZE * 0.4}
          />
        </View>
        <Text style={[styles.name, {color: colors.text}]} numberOfLines={1}>
          {name}
        </Text>
        <Pressable
          onPress={
            nativeMenu
              ? undefined
              : () => showSheet('home-card-options', {payload})
          }
          hitSlop={4}
          accessibilityRole="button"
          accessibilityLabel={t('voices.moreOptions')}
          style={styles.more}>
          <HomeSymbol
            name="more"
            size={moderateScale(17)}
            color={colors.secondary}
          />
          {nativeMenu ? (
            <HomeCardMenu payload={payload} trigger="tap" layout="overlay" />
          ) : null}
        </Pressable>
      </PressScale>
    </PanelRow>
  );
}

function RewayahRow({
  rewayah,
  first,
  last,
}: {
  rewayah: RewayatInfo;
  first: boolean;
  last: boolean;
}) {
  const router = useRouter();
  const colors = useHomeColors();
  const faces = useMemo(
    () => facesFor(getRecitersByRewayat(rewayah.name)),
    [rewayah.name],
  );
  return (
    <PanelRow first={first} last={last} artWidth={FACES_WIDTH}>
      <PressScale
        onPress={() => {
          Haptics.selectionAsync().catch(ignoreHaptics);
          router.push({
            pathname: '/(tabs)/(a.home)/reciter/browse',
            params: {
              teacher: rewayah.teacher,
              student: rewayah.student,
              rewayatName: rewayah.displayName,
            },
          });
        }}
        scaleTo={0.98}
        accessibilityRole="button"
        accessibilityLabel={rewayah.displayName}
        style={[styles.row, styles.rewayahRow]}>
        <View style={styles.faces}>
          <ReciterFaces reciters={faces} size={FACE} ring={colors.card} />
        </View>
        <Text style={[styles.name, {color: colors.text}]} numberOfLines={1}>
          {rewayah.displayName}
        </Text>
        <HomeSymbol
          name="chevron"
          size={moderateScale(13)}
          color={colors.secondary}
          weight="bold"
        />
      </PressScale>
    </PanelRow>
  );
}

export function FindAVoice({enabled}: {enabled: ReadonlySet<HomeRowId>}) {
  const {t} = useTranslation('home');
  const router = useRouter();
  const colors = useHomeColors();
  const catalogVersion = useCatalogVersion();
  const registryLoaded = useTimestampStore(s => s.registryLoaded);
  const isNew = useRecentlyPlayedStore(s => s.recentTracks.length === 0);

  const chips = useMemo(() => {
    const out: Chip[] = HOME_COLLECTIONS.filter(c => enabled.has(c.id))
      .map(c => ({id: c.id, kind: 'reciters' as const, list: c.reciters()}))
      .filter(c => c.list.length > 0);
    if (enabled.has('rewayat')) {
      const rewayat = [...getAllRewayatTypes()].sort(
        (a, b) => b.reciterCount - a.reciterCount,
      );
      if (rewayat.length > 0) {
        out.push({id: 'rewayat', kind: 'rewayat', list: rewayat});
      }
    }
    return out;
    // The catalogue fills after launch, and the follow-along list once the
    // timestamp registry loads.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [enabled, catalogVersion, registryLoaded]);

  const [picked, setPicked] = useState<ChipId | null>(null);
  // Someone new starts where the app suggests starting.
  const fallback: ChipId = isNew ? 'new-to-quran' : 'featured';
  const chip =
    chips.find(c => c.id === (picked ?? fallback)) ??
    chips.find(c => c.id === fallback) ??
    chips[0];
  if (!chip) return null;

  const more =
    chip.kind === 'reciters' && chip.list.length > ROWS ? chip.id : null;

  return (
    <View>
      <HomeSectionTitle
        title={t('voices.title')}
        action={more ? t('seeAll') : undefined}
        onAction={() => {
          if (!more) return;
          router.push({
            pathname: '/(tabs)/(a.home)/reciters/[collection]',
            params: {collection: more},
          });
        }}
      />
      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        contentContainerStyle={styles.chips}>
        {chips.map(c => {
          const on = c.id === chip.id;
          return (
            <Pressable
              key={c.id}
              onPress={() => {
                Haptics.selectionAsync().catch(ignoreHaptics);
                setPicked(c.id);
              }}
              hitSlop={{top: 7, bottom: 7}}
              accessibilityRole="button"
              accessibilityState={{selected: on}}
              style={[
                styles.chip,
                {backgroundColor: on ? colors.text : colors.chip},
              ]}>
              <Text
                style={[
                  styles.chipText,
                  {color: on ? colors.background : colors.text},
                ]}
                numberOfLines={1}>
                {t(CHIP_LABEL[c.id])}
              </Text>
            </Pressable>
          );
        })}
      </ScrollView>
      <View style={styles.panel}>
        {chip.kind === 'reciters'
          ? chip.list
              .slice(0, ROWS)
              .map((reciter, i, shown) => (
                <ReciterRow
                  key={reciter.id}
                  reciter={reciter}
                  first={i === 0}
                  last={i === shown.length - 1}
                />
              ))
          : chip.list
              .slice(0, ROWS)
              .map((rewayah, i, shown) => (
                <RewayahRow
                  key={rewayah.id}
                  rewayah={rewayah}
                  first={i === 0}
                  last={i === shown.length - 1}
                />
              ))}
      </View>
      <PressScale
        onPress={() => {
          Haptics.selectionAsync().catch(ignoreHaptics);
          router.push('/(tabs)/(a.home)/browse-all');
        }}
        scaleTo={0.98}
        accessibilityRole="button"
        style={[styles.all, {backgroundColor: colors.chip}]}>
        <Text style={[styles.allText, {color: colors.text}]} numberOfLines={1}>
          {t('find.allReciters')}
        </Text>
      </PressScale>
    </View>
  );
}

const CHIP = moderateScale(30);
const ALL = moderateScale(45);

const styles = StyleSheet.create({
  chips: {
    paddingHorizontal: HOME_MARGIN,
    gap: moderateScale(6),
  },
  chip: {
    height: CHIP,
    borderRadius: CHIP / 2,
    paddingHorizontal: moderateScale(12.5),
    alignItems: 'center',
    justifyContent: 'center',
  },
  chipText: {
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(12.5),
  },
  panel: {
    marginTop: moderateScale(13),
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    paddingVertical: PANEL_ROW_VERTICAL,
    paddingStart: PANEL_ROW_PADDING,
    paddingEnd: moderateScale(4),
    gap: PANEL_ART_GAP,
  },
  rewayahRow: {
    paddingEnd: PANEL_ROW_PADDING,
    minHeight: PANEL_ART_SIZE + PANEL_ROW_VERTICAL * 2,
  },
  photo: {
    width: PANEL_ART_SIZE,
    height: PANEL_ART_SIZE,
    borderRadius: PANEL_ART_SIZE / 2,
    overflow: 'hidden',
  },
  photoFill: {
    width: '100%',
    height: '100%',
  },
  faces: {
    width: FACES_WIDTH,
  },
  name: {
    flex: 1,
    minWidth: 0,
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(14.5),
    textAlign: 'left',
  },
  more: {
    width: moderateScale(44),
    height: moderateScale(44),
    alignItems: 'center',
    justifyContent: 'center',
  },
  all: {
    marginTop: moderateScale(11),
    marginHorizontal: HOME_MARGIN,
    height: ALL,
    borderRadius: ALL / 2,
    alignItems: 'center',
    justifyContent: 'center',
  },
  allText: {
    fontFamily: 'Manrope-SemiBold',
    fontSize: moderateScale(14.5),
  },
});
