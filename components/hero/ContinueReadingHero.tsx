import React, {useCallback, useMemo, useState} from 'react';
import {StyleSheet, View, ViewStyle} from 'react-native';
import {moderateScale} from '@/utils/scale';
import {useFocusEffect} from 'expo-router';
import {Surah} from '@/data/surahData';
import {useTranslation} from 'react-i18next';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
import {useQfSyncStore} from '@/store/qfSyncStore';
import {getSurahOfTheDay, getLastReadSurah} from '@/utils/quranPages'; // @ai
import {digitalKhattDataService} from '@/services/mushaf/DigitalKhattDataService'; // @ai
import {HeroSection} from './HeroSection';
import {SurahHeroSection} from './SurahsHero';
// @ai-start
import {getServedPageEdition} from '@/hooks/useServedPageEdition';
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {headerSurahOfPage} from '@/services/mushaf/pageEditions';
import {useResponsive} from '@/hooks/useResponsive';
import {useRecentlyPlayedStore} from '@/services/player/store/recentlyPlayedStore';
import {
  ContinueListeningHero,
  findResumableIndex,
} from './ContinueListeningHero';
// @ai-end

interface ContinueReadingHeroProps {
  onSurahLongPress?: (surah: Surah) => void;
}

const SECTION_HEIGHT = moderateScale(150);

// @ai-start
/**
 * The page → surah map that names the surah of a last-read page of
 * `edition`: the reader's own, when the Mushaf data has loaded and serves
 * that edition. Otherwise a Madani page gets none, and getLastReadSurah reads
 * the bundled surah list, which numbers Madani pages; an IndoPak page gets
 * the surah the reader's header names on that IndoPak page.
 */
export function pageToSurahFor(
  page: number,
  edition: PageEdition,
): Record<number, number> {
  if (
    digitalKhattDataService.initialized &&
    getServedPageEdition() === edition
  ) {
    return digitalKhattDataService.getPageToSurah();
  }
  if (edition === 'madani') return {};
  const header = headerSurahOfPage(page, edition);
  return header === undefined ? {} : {[page]: header};
}

/**
 * The surah the reader last showed and its page + edition, re-read whenever
 * the screen regains focus or QF sync updates; Surah of the Day when nothing
 * has been read.
 */
export function useContinueReading(): {
  surah: Surah;
  page: number | null;
  edition: PageEdition;
  resumed: boolean;
} {
  // MMKV reads aren't reactive, so the last-read page and its edition are read
  // during render. These subscriptions re-render when the account scope or its
  // synced data changes, and a focus change re-renders after leaving the Mushaf.
  useQfSyncStore(state => state.scopeRevision);
  useQfSyncStore(state => state.dataRevision);
  const [, setFocusRevision] = useState(0);
  useFocusEffect(
    useCallback(() => {
      setFocusRevision(revision => revision + 1);
    }, []),
  );
  const lastReadPage = mushafSessionStore.getLastReadPage();
  // The page edition of that page: an IndoPak page and a Madani page can
  // have the same number.
  const lastReadEdition = mushafSessionStore.getLastReadEdition();
  // The surah the reader's header showed on that page, saved with it.
  const lastReadSurahId =
    mushafSessionStore.getLastReadSurahId(lastReadEdition);

  const surahOfTheDay = useMemo(() => getSurahOfTheDay(new Date()), []);

  // Names the surah the reader named. The page alone used to pick the first
  // surah on it: the one before, for every surah that starts mid-page.
  const lastReadSurah = lastReadPage
    ? getLastReadSurah(
        lastReadPage,
        lastReadSurahId,
        pageToSurahFor(lastReadPage, lastReadEdition),
        lastReadEdition,
      )
    : undefined;

  return {
    surah: lastReadSurah ?? surahOfTheDay,
    page: lastReadSurah ? lastReadPage : null,
    edition: lastReadEdition,
    resumed: !!lastReadSurah,
  };
}
// @ai-end

/**
 * Hero section for the Surahs tab.
 * Shows "Continue Reading" with the last-read surah if the user has history,
 * otherwise falls back to Surah of the Day.
 */
// @ai-start
export function ContinueReadingHero({
  onSurahLongPress,
}: ContinueReadingHeroProps) {
  const {t} = useTranslation('home');
  const {isTablet} = useResponsive();
  // iPad shows Continue listening beside it once something has been played.
  const showListening = useRecentlyPlayedStore(
    state => isTablet && findResumableIndex(state.recentTracks) >= 0,
  );
  const {
    surah: displaySurah,
    page: lastReadPage,
    edition: lastReadEdition,
    resumed,
  } = useContinueReading();
  const title = resumed ? t('hero.continueReading') : t('hero.surahOfTheDay');

  const cardStyle: ViewStyle = useMemo(
    () => ({width: '100%', height: SECTION_HEIGHT}),
    [],
  );

  const readingHero = (
    <SurahHeroSection
      surah={displaySurah}
      onLongPress={onSurahLongPress}
      title={title}
      style={cardStyle}
      // Only wire the resume page when the user actually has
      // reading history; otherwise the hero falls back to
      // Surah of the Day and should open at page 1.
      resumePage={lastReadPage ?? undefined}
      resumeEdition={lastReadEdition}
    />
  );

  return (
    <HeroSection
      mainHero={
        showListening ? (
          <View style={styles.tabletRow}>
            <View style={styles.tabletCell}>{readingHero}</View>
            <View style={styles.tabletCell}>
              <ContinueListeningHero style={styles.fill} />
            </View>
          </View>
        ) : (
          <View style={{paddingHorizontal: moderateScale(16)}}>
            {readingHero}
          </View>
        )
      }
      randomHero={false}
    />
  );
}

const styles = StyleSheet.create({
  tabletRow: {
    flexDirection: 'row',
    gap: moderateScale(16),
    paddingHorizontal: moderateScale(16),
  },
  tabletCell: {
    flex: 1,
    height: SECTION_HEIGHT,
  },
  fill: {
    flex: 1,
  },
});
// @ai-end
