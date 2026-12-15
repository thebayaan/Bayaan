import React, {useCallback, useMemo, useState} from 'react';
import {StyleSheet, View, ViewStyle} from 'react-native';
import {moderateScale} from '@/utils/scale';
import {useFocusEffect} from 'expo-router';
import {Surah} from '@/data/surahData';
import {useTranslation} from 'react-i18next';
import {mushafSessionStore} from '@/services/mushaf/MushafSessionStore';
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
function pageToSurahFor(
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
  // MMKV reads aren't reactive, and this component is typically cached
  // inside a memoized FlashList header — so re-read the session value
  // every time the Surahs tab regains focus (e.g. after backing out of
  // the mushaf) to keep "Continue Reading" in sync with the latest page.
  const [lastReadPage, setLastReadPage] = useState<number | null>(() =>
    mushafSessionStore.getLastReadPage(),
  );
  // The page edition of that page: an IndoPak page and a Madani page can
  // have the same number.
  const [lastReadEdition, setLastReadEdition] = useState<PageEdition>(() =>
    mushafSessionStore.getLastReadEdition(),
  );
  // The surah the reader's header showed on that page, saved with it.
  const [lastReadSurahId, setLastReadSurahId] = useState<number | null>(() =>
    mushafSessionStore.getLastReadSurahId(lastReadEdition),
  );
  useFocusEffect(
    useCallback(() => {
      const edition = mushafSessionStore.getLastReadEdition();
      setLastReadPage(mushafSessionStore.getLastReadPage());
      setLastReadEdition(edition);
      setLastReadSurahId(mushafSessionStore.getLastReadSurahId(edition));
    }, []),
  );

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

  const displaySurah = lastReadSurah ?? surahOfTheDay;
  const title = lastReadSurah
    ? t('hero.continueReading')
    : t('hero.surahOfTheDay');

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
