// @ai-generated
import React from 'react';
import {View, Pressable, Text} from 'react-native';
import {ACTION_ROW, ActionGlyph} from '@/components/ActionRow';
import {useTranslation} from 'react-i18next';
import Color from 'color';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import {Theme} from '@/utils/themeUtils';
import {useTheme} from '@/hooks/useTheme';
import {CircularProgress} from '@/components/CircularProgress';
import {ActionButtonsProps} from '@/components/reciter-profile/types';

const CIRCLE = ACTION_ROW.circle;
const PILL_WIDTH = ACTION_ROW.pillWidth;
const GAP = ACTION_ROW.gap;
const GLYPH = ACTION_ROW.glyph;
const Glyph = ActionGlyph;

/**
 * The reciter page's action row: Shuffle, Play, and a "+" that adds the
 * reciter to favorites (a checkmark once added). Download all lives in the
 * header menu where native menus exist; elsewhere it gets a fourth circle
 * (`showDownload`).
 */
export const ActionButtons: React.FC<ActionButtonsProps> = ({
  onFavoritePress,
  onShufflePress,
  onPlayPress,
  isFavoriteReciter,
  onDownloadAllPress,
  isDownloadingAll = false,
  downloadAllProgress = 0,
  allDownloaded = false,
  showDownload = true,
  align = 'center',
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['player', 'common']);
  const styles = createStyles(theme);
  const ink = theme.colors.text;

  const downloadLabel = isDownloadingAll
    ? t('player:reciterProfile.downloadAll.a11yCancel')
    : allDownloaded
      ? t('player:reciterProfile.downloadAll.a11yDone')
      : t('player:reciterProfile.downloadAll.a11yStart');

  return (
    <View style={[styles.row, align === 'start' && styles.rowStart]}>
      <Pressable
        style={({pressed}) => [styles.circle, pressed && styles.pressed]}
        onPress={onShufflePress}
        hitSlop={4}
        accessibilityRole="button"
        accessibilityLabel={t('player:reciterProfile.shuffle')}>
        <Glyph symbol="shuffle" fallback="shuffle" color={ink} />
      </Pressable>

      <Pressable
        style={({pressed}) => [styles.pill, pressed && styles.pressed]}
        onPress={onPlayPress}
        accessibilityRole="button"
        accessibilityLabel={t('player:reciterProfile.playAll')}>
        <Glyph
          symbol="play.fill"
          fallback="play"
          color={theme.colors.background}
          size={17}
        />
        <Text style={styles.pillText} numberOfLines={1}>
          {t('common:actions.play')}
        </Text>
      </Pressable>

      <Pressable
        style={({pressed}) => [styles.circle, pressed && styles.pressed]}
        onPress={onFavoritePress}
        hitSlop={4}
        accessibilityRole="button"
        accessibilityLabel={
          isFavoriteReciter
            ? t('player:reciterProfile.removeFromFavorites')
            : t('player:reciterProfile.addToFavorites')
        }
        accessibilityState={{selected: isFavoriteReciter}}>
        <Glyph
          symbol={isFavoriteReciter ? 'checkmark' : 'plus'}
          fallback={isFavoriteReciter ? 'checkmark' : 'add'}
          color={ink}
        />
      </Pressable>

      {showDownload && onDownloadAllPress ? (
        <Pressable
          style={({pressed}) => [styles.circle, pressed && styles.pressed]}
          onPress={onDownloadAllPress}
          hitSlop={4}
          accessibilityRole="button"
          accessibilityLabel={downloadLabel}>
          {isDownloadingAll ? (
            <CircularProgress
              progress={downloadAllProgress}
              size={moderateScale(GLYPH)}
              strokeWidth={moderateScale(2)}
              color={ink}
            />
          ) : (
            <Glyph
              symbol={allDownloaded ? 'arrow.down.circle.fill' : 'arrow.down'}
              fallback={allDownloaded ? 'arrow-down-circle' : 'arrow-down'}
              color={ink}
            />
          )}
        </Pressable>
      ) : null}
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      gap: GAP,
      paddingTop: moderateScale(8),
    },
    circle: {
      width: CIRCLE,
      height: CIRCLE,
      borderRadius: CIRCLE / 2,
      backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
      alignItems: 'center',
      justifyContent: 'center',
    },
    pill: {
      width: PILL_WIDTH,
      height: CIRCLE,
      borderRadius: CIRCLE / 2,
      backgroundColor: theme.colors.text,
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'center',
      gap: moderateScale(6),
      paddingHorizontal: moderateScale(16),
    },
    pillText: {
      fontSize: moderateScale(17),
      fontFamily: 'Manrope-Bold',
      color: theme.colors.background,
    },
    rowStart: {
      justifyContent: 'flex-start',
      paddingTop: 0,
    },
    pressed: {
      opacity: 0.7,
    },
  });
