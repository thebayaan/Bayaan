// @ai-generated
import React, {useMemo} from 'react';
import {Pressable, Text, View, useWindowDimensions} from 'react-native';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import type {Surah} from '@/data/surahData';
import type {Reciter} from '@/data/reciterData';
import {getReciterDisplayName, getSurahDisplayName} from '@/i18n/format';
import {SurahCover} from '@/components/collection/CollectionArt';
import {ReciterImage} from '@/components/ReciterImage';
import {
  PANEL_MARGIN,
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
  usePanelColor,
} from '@/components/collection/CollectionPanel';
import {useRecentVerseLabel} from '@/components/search/quran/RecentVerseRow';
import type {RecentSearchItem} from '@/components/search/recentSearchStore';

const GAP = moderateScale(10);
const ART = moderateScale(52);
/** Card corner 24 minus its 16pt inset. */
const ART_RADIUS = PANEL_RADIUS - PANEL_ROW_PADDING;
const RECITE_COLOR = '#5645a1';
/** As the Adhkar & duas tile and rows. */
const ADHKAR_COLOR = '#10AC84';

/**
 * Recent searches as a two-column grid of cards (Mosaic): surah covers,
 * round reciter photos, and ayahs with their surah's cover; an ayah placed
 * by Recite to search carries a small microphone badge.
 */
export function RecentSearchGrid({
  items,
  onPress,
}: {
  items: RecentSearchItem[];
  onPress: (item: RecentSearchItem) => void;
}) {
  const {theme} = useTheme();
  const {t} = useTranslation('home');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const panel = usePanelColor();
  const {width} = useWindowDimensions();
  const col = Math.floor((width - PANEL_MARGIN * 2 - GAP) / 2);

  return (
    <View style={styles.grid}>
      {items.map(item => {
        let art: React.ReactNode;
        let title: string;
        let subtitle: string | undefined;
        if (item.type === 'verse') {
          const surahId = Number(item.verseKey.split(':')[0]);
          art = (
            <View>
              <SurahCover surahId={surahId} size={ART} radius={ART_RADIUS} />
              {item.recited ? (
                <View style={[styles.badge, {borderColor: panel}]}>
                  <Feather name="mic" size={moderateScale(10)} color="#fff" />
                </View>
              ) : null}
            </View>
          );
          title = '';
          subtitle = item.recited ? t('search.recited') : undefined;
        } else if (item.type === 'adhkar') {
          art = (
            <View style={[styles.adhkarArt, {width: ART, height: ART}]}>
              <Feather
                name={item.dhikrId ? 'sun' : 'book-open'}
                size={moderateScale(22)}
                color="#fff"
              />
            </View>
          );
          title = item.title;
          subtitle = item.subtitle;
        } else if (item.type === 'surah') {
          const surah = item.item as Surah;
          art = (
            <SurahCover surahId={surah.id} size={ART} radius={ART_RADIUS} />
          );
          title = getSurahDisplayName(surah);
        } else {
          const reciter = item.item as Reciter;
          art = (
            <ReciterImage
              imageUrl={reciter.image_url ?? undefined}
              reciterName={reciter.name}
              style={{width: ART, height: ART, borderRadius: ART / 2}}
              profileIconSize={ART * 0.4}
            />
          );
          title = getReciterDisplayName(reciter);
        }
        const key =
          item.type === 'verse'
            ? `v-${item.verseKey}`
            : item.type === 'adhkar'
              ? `a-${item.superId}-${item.dhikrId ?? ''}`
              : `${item.type}-${(item.item as Surah | Reciter).id}`;
        return (
          <Pressable
            key={key}
            onPress={() => onPress(item)}
            accessibilityRole="button"
            // Ayah cards are read from their text (the label loads in place).
            accessibilityLabel={
              !title ? undefined : subtitle ? `${title}, ${subtitle}` : title
            }
            style={({pressed}) => [
              styles.card,
              {width: col, backgroundColor: panel},
              pressed && styles.pressed,
            ]}>
            {art}
            <View>
              {item.type === 'verse' ? (
                <VerseTitle
                  verseKey={item.verseKey}
                  positions={item.positions}
                  style={styles.title}
                />
              ) : (
                <Text style={styles.title} numberOfLines={2}>
                  {title}
                </Text>
              )}
              {subtitle ? (
                <Text style={styles.subtitle} numberOfLines={1}>
                  {subtitle}
                </Text>
              ) : null}
            </View>
          </Pressable>
        );
      })}
    </View>
  );
}

/** An ayah's name, in the mushaf's rewayah (see useRecentVerseLabel). */
function VerseTitle({
  verseKey,
  positions,
  style,
}: {
  verseKey: string;
  positions: readonly number[];
  style: object;
}) {
  return (
    <Text style={style} numberOfLines={2}>
      {useRecentVerseLabel(verseKey, positions)}
    </Text>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    adhkarArt: {
      borderRadius: ART_RADIUS,
      backgroundColor: ADHKAR_COLOR,
      alignItems: 'center',
      justifyContent: 'center',
    },
    grid: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      gap: GAP,
      marginHorizontal: PANEL_MARGIN,
    },
    card: {
      borderRadius: PANEL_RADIUS,
      borderCurve: 'continuous',
      padding: PANEL_ROW_PADDING,
      gap: '10@ms',
    },
    pressed: {opacity: 0.8},
    title: {
      fontFamily: theme.fonts.semiBold,
      fontSize: '13@ms',
      color: theme.colors.text,
      textAlign: 'left',
    },
    subtitle: {
      fontFamily: theme.fonts.medium,
      fontSize: '11.5@ms',
      color: Color(theme.colors.text).alpha(0.55).string(),
      marginTop: '2@ms',
      textAlign: 'left',
    },
    badge: {
      position: 'absolute',
      end: -5,
      bottom: -5,
      width: '22@ms',
      height: '22@ms',
      borderRadius: '11@ms',
      backgroundColor: RECITE_COLOR,
      borderWidth: 2,
      alignItems: 'center',
      justifyContent: 'center',
    },
  });
