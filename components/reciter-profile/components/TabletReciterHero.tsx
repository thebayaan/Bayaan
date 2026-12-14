// @ai-generated
import React, {useMemo} from 'react';
import {View, Text, StyleSheet} from 'react-native';
import {Link} from 'expo-router';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {useResponsive} from '@/hooks/useResponsive';
import {USE_GLASS} from '@/hooks/useGlassProps';
import {ReciterImage} from '@/components/ReciterImage';
import {nativeMenusAvailable} from '@/components/native/nativeMenus';
import {ActionButtons} from './ActionButtons';
import {getReciterDisplayName} from '@/i18n/format';
import {latinLetterSpacing} from '@/utils/rtl';
import type {Reciter} from '@/data/reciterData';
import type {Theme} from '@/utils/themeUtils';
import type {ActionButtonsProps} from '@/components/reciter-profile/types';
import {countUniqueSurahs} from './ReciterHeader';

/** Windows this wide use the `expanded` hero (ipad-standards §2, §10.2). */
const EXPANDED_MIN_WIDTH = 900;

interface TabletReciterHeroProps extends ActionButtonsProps {
  reciter: Reciter;
  /** Top padding, which depends on the header style (see ReciterHeader). */
  paddingTop: number;
  /** Page margin, so the hero lines up with the table below it. */
  margin: number;
  /**
   * `row` puts the photo beside the name, above the table. `column` stacks
   * the photo above the name, for the pinned hero column at `large`.
   */
  layout?: 'row' | 'column';
}

/**
 * The reciter page header on iPad (mockup L9): a large round photo beside
 * the name, then the Apple Music row: Shuffle, Play and + (Favorite).
 * It replaces ReciterHeader and ActionButtons on tablets; phones keep those.
 * From the `large` class the profile pins it as a leading column, with the
 * photo above the name (`layout="column"`).
 */
export function TabletReciterHero({
  reciter,
  paddingTop,
  margin,
  layout = 'row',
  onPlayPress,
  onShufflePress,
  onFavoritePress,
  isFavoriteReciter,
  onDownloadAllPress,
  isDownloadingAll = false,
  downloadAllProgress = 0,
  allDownloaded = false,
}: TabletReciterHeroProps) {
  const {theme} = useTheme();
  const {t} = useTranslation(['player', 'common']);
  const {width} = useResponsive();
  const photoSize = width >= EXPANDED_MIN_WIDTH ? 240 : 200;
  const styles = useMemo(() => createStyles(theme), [theme]);

  const surahCount = useMemo(() => countUniqueSurahs(reciter), [reciter]);
  const metaParts: string[] = [];
  if (surahCount > 0) {
    metaParts.push(t('reciterProfile.surahCount', {count: surahCount}));
  }
  if (reciter.rewayat.length > 0) {
    metaParts.push(
      t('reciterProfile.rewayatCount', {count: reciter.rewayat.length}),
    );
  }

  const photo = (
    <View>
      <ReciterImage
        reciterName={reciter.name}
        imageUrl={reciter.image_url || undefined}
        style={{
          width: photoSize,
          height: photoSize,
          borderRadius: photoSize / 2,
        }}
        profileIconSize={photoSize * 0.3}
      />
    </View>
  );

  return (
    <View
      style={[
        styles.container,
        layout === 'column' && styles.columnContainer,
        {paddingTop, paddingHorizontal: margin},
      ]}>
      {USE_GLASS ? <Link.AppleZoomTarget>{photo}</Link.AppleZoomTarget> : photo}
      <View
        style={[styles.details, layout === 'column' && styles.columnDetails]}>
        <Text style={styles.overline}>{t('common:terms.reciter')}</Text>
        <Text style={styles.name} numberOfLines={2}>
          {getReciterDisplayName(reciter)}
        </Text>
        {metaParts.length > 0 && (
          <Text style={styles.meta} numberOfLines={1}>
            {metaParts.join(' · ')}
          </Text>
        )}
        <View style={styles.actions}>
          {/* @ai: the same Apple Music row as phones; Download all is in
              the header menu where native menus exist. */}
          <ActionButtons
            align="start"
            onPlayPress={onPlayPress}
            onShufflePress={onShufflePress}
            onFavoritePress={onFavoritePress}
            isFavoriteReciter={isFavoriteReciter}
            onDownloadAllPress={onDownloadAllPress}
            isDownloadingAll={isDownloadingAll}
            downloadAllProgress={downloadAllProgress}
            allDownloaded={allDownloaded}
            showDownload={!nativeMenusAvailable}
          />
        </View>
      </View>
    </View>
  );
}

const createStyles = (theme: Theme) => {
  return StyleSheet.create({
    container: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: 28,
      paddingBottom: 20,
      backgroundColor: theme.colors.background,
    },
    columnContainer: {
      flexDirection: 'column',
      alignItems: 'flex-start',
      gap: 20,
    },
    details: {
      flex: 1,
      minWidth: 0,
      gap: 6,
    },
    columnDetails: {
      flex: 0,
      alignSelf: 'stretch',
    },
    overline: {
      fontSize: 12,
      fontFamily: theme.fonts.bold,
      color: theme.colors.textSecondary,
      textTransform: 'uppercase',
      letterSpacing: latinLetterSpacing(0.8),
    },
    name: {
      fontSize: 34,
      lineHeight: 40,
      fontFamily: 'Manrope-ExtraBold',
      color: theme.colors.text,
      letterSpacing: latinLetterSpacing(-0.5),
    },
    meta: {
      fontSize: 13,
      fontFamily: theme.fonts.semiBold,
      color: theme.colors.textSecondary,
    },
    actions: {
      marginTop: 12,
    },
  });
};
