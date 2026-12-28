// @ai-generated
// Two doors under Bayaan Now, to read: the Mushaf where it was left (or its
// first page, for someone who hasn't opened it yet) and the adhkar for this
// part of the day. When Bayaan Now already offers those adhkar, the second
// door opens the whole adhkar library instead.
import React, {useCallback, useState} from 'react';
import {Image, StyleSheet, Text, View} from 'react-native';
import {useFocusEffect, useRouter} from 'expo-router';
import {useTranslation} from 'react-i18next';
import * as Haptics from 'expo-haptics';
import {moderateScale} from '@/utils/scale';
import {SURAHS} from '@/data/surahData';
import {getSurahDisplayName, localizeDigits} from '@/i18n/format';
import {isFeatureEnabled} from '@/config/featureFlags';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {pageToSurahFor} from '@/components/hero/ContinueReadingHero';
import {getLastReadSurah} from '@/utils/quranPages';
import {editionParams} from '@/utils/pageEditionParams';
import {NOW_ADHKAR} from '@/services/bayaanNow/moments';
import {useBayaanNow} from '@/hooks/useBayaanNow';
import {
  PANEL_RADIUS,
  PANEL_ROW_PADDING,
} from '@/components/collection/CollectionPanel';
import {
  HOME_MARGIN,
  HomeSymbol,
  PressScale,
  ignoreHaptics,
  useHomeColors,
  type HomeSymbolName,
} from './homeKit';

const ICON = moderateScale(23);
const MUSHAF_ICON = require('@/assets/images/tab-icons/surahs-default.png');

type TimeAdhkar = {
  superId: string;
  titleKey: 'now.adhkar.morning' | 'now.adhkar.evening' | 'now.adhkar.sleep';
  symbol: HomeSymbolName;
};

/** The Adhkar widget's hours: morning until noon, then evening, then sleep. */
function adhkarForHour(hour: number): TimeAdhkar {
  if (hour >= 4 && hour < 12) {
    return {
      superId: NOW_ADHKAR.morning,
      titleKey: 'now.adhkar.morning',
      symbol: 'sunLine',
    };
  }
  if (hour >= 12 && hour < 21) {
    return {
      superId: NOW_ADHKAR.evening,
      titleKey: 'now.adhkar.evening',
      symbol: 'moonLine',
    };
  }
  return {
    superId: NOW_ADHKAR.sleep,
    titleKey: 'now.adhkar.sleep',
    symbol: 'sleepLine',
  };
}

function Door({
  icon,
  title,
  subtitle,
  onPress,
}: {
  icon: React.ReactNode;
  title: string;
  subtitle: string;
  onPress: () => void;
}) {
  const colors = useHomeColors();
  return (
    <PressScale
      onPress={onPress}
      scaleTo={0.97}
      accessibilityRole="button"
      accessibilityLabel={`${title}. ${subtitle}`}
      style={[styles.door, {backgroundColor: colors.card}]}>
      {icon}
      {/* A long title ("Adhkar before sleep") takes a second line; the words
          sit at the bottom so both doors' lines still meet. */}
      <View style={styles.words}>
        <Text style={[styles.title, {color: colors.text}]} numberOfLines={2}>
          {title}
        </Text>
        <Text
          style={[styles.subtitle, {color: colors.secondary}]}
          numberOfLines={1}>
          {subtitle}
        </Text>
      </View>
    </PressScale>
  );
}

/** The saved page with its edition: the same number is another page in the other. */
function readPosition() {
  const page = mushafSessionStore.getLastReadPage();
  const edition = mushafSessionStore.getLastReadEdition();
  return {
    page,
    edition,
    surahId: mushafSessionStore.getLastReadSurahId(edition),
  };
}

/** The Mushaf where it was left, or its first page. */
function ReadingDoor() {
  const {t} = useTranslation('home');
  const router = useRouter();
  const colors = useHomeColors();
  // The Mushaf position lives in MMKV, which is not reactive: read it again
  // whenever Home comes back into view (after closing the reader).
  const [reading, setReading] = useState(readPosition);
  useFocusEffect(
    useCallback(() => {
      const next = readPosition();
      setReading(prev =>
        prev.page === next.page &&
        prev.edition === next.edition &&
        prev.surahId === next.surahId
          ? prev
          : next,
      );
    }, []),
  );

  const icon = (
    <Image
      source={MUSHAF_ICON}
      style={[styles.icon, {tintColor: colors.text}]}
      accessibilityIgnoresInvertColors
    />
  );
  const page = reading.page;
  if (page === null || page <= 0) {
    return (
      <Door
        icon={icon}
        title={t('door.openMushaf')}
        subtitle={t('door.startAt', {surah: getSurahDisplayName(SURAHS[0])})}
        onPress={() => {
          Haptics.selectionAsync().catch(ignoreHaptics);
          router.push({pathname: '/mushaf', params: {surah: '1'}});
        }}
      />
    );
  }
  const surah = getLastReadSurah(
    page,
    reading.surahId,
    pageToSurahFor(page, reading.edition),
    reading.edition,
  );
  return (
    <Door
      icon={icon}
      title={t('jump.continueReadingPlain')}
      subtitle={
        surah
          ? t('door.readingLine', {
              surah: getSurahDisplayName(surah),
              page: localizeDigits(page),
            })
          : t('door.pageLine', {page: localizeDigits(page)})
      }
      onPress={() => {
        Haptics.selectionAsync().catch(ignoreHaptics);
        router.push({
          pathname: '/mushaf',
          params: {page: String(page), ...editionParams(reading.edition)},
        });
      }}
    />
  );
}

/** This part of the day's adhkar, or the library when Bayaan Now has them. */
function AdhkarDoor({besideHero}: {besideHero: boolean}) {
  const {t} = useTranslation('home');
  const router = useRouter();
  const colors = useHomeColors();
  const {moments, now} = useBayaanNow();
  const time = adhkarForHour(now.getHours());
  const hero = besideHero ? moments[0] : undefined;
  const shown = hero?.kind === 'adhkar' && hero.superId === time.superId;

  if (shown) {
    return (
      <Door
        icon={
          <HomeSymbol name="library" size={ICON * 0.9} color={colors.text} />
        }
        title={t('door.allAdhkar')}
        subtitle={t('door.hisn')}
        onPress={() => {
          Haptics.selectionAsync().catch(ignoreHaptics);
          router.push('/(tabs)/(a.home)/adhkar');
        }}
      />
    );
  }
  return (
    <Door
      icon={
        <HomeSymbol name={time.symbol} size={ICON * 0.9} color={colors.text} />
      }
      title={t(time.titleKey)}
      subtitle={t('now.adhkarLine')}
      onPress={() => {
        Haptics.selectionAsync().catch(ignoreHaptics);
        router.push({
          pathname: '/(tabs)/(a.home)/adhkar/[superId]',
          params: {superId: time.superId},
        });
      }}
    />
  );
}

export function HomeDoors({
  showAdhkar,
  besideHero,
}: {
  /** A fork can turn adhkar off; the Mushaf door then spans the row. */
  showAdhkar: boolean;
  /** Bayaan Now is above, so the adhkar door shouldn't repeat it. */
  besideHero: boolean;
}) {
  return (
    <View style={styles.row}>
      <ReadingDoor />
      {showAdhkar && isFeatureEnabled('adhkar') ? (
        <AdhkarDoor besideHero={besideHero} />
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  row: {
    flexDirection: 'row',
    gap: moderateScale(11),
    marginHorizontal: HOME_MARGIN,
  },
  door: {
    flex: 1,
    minWidth: 0,
    padding: PANEL_ROW_PADDING,
    borderRadius: PANEL_RADIUS,
    borderCurve: 'continuous',
    alignItems: 'flex-start',
    justifyContent: 'space-between',
  },
  words: {
    marginTop: moderateScale(11),
    maxWidth: '100%',
  },
  icon: {
    width: ICON,
    height: ICON,
  },
  title: {
    maxWidth: '100%',
    fontFamily: 'Manrope-Bold',
    fontSize: moderateScale(15),
    textAlign: 'left',
  },
  subtitle: {
    marginTop: moderateScale(2),
    maxWidth: '100%',
    fontFamily: 'Manrope-Medium',
    fontSize: moderateScale(12.5),
    textAlign: 'left',
  },
});
