// @ai-generated
import React from 'react';
import {View, Pressable, Text, Platform} from 'react-native';
import {SymbolView, type SFSymbol} from 'expo-symbols';
import {Ionicons} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import Color from 'color';
import {moderateScale, ScaledSheet} from '@/utils/scale';
import {Theme} from '@/utils/themeUtils';
import {useTheme} from '@/hooks/useTheme';
import {CircularProgress} from '@/components/CircularProgress';
import {ActionButtonsProps} from '@/components/reciter-profile/types';

/**
 * Sizes from Apple Music's album header: 48pt circles, a 160 by 48pt Play
 * pill, 14pt apart, all on one centred line. Colour roles follow it too:
 * the pill is the solid, inverted button (text colour fill, background
 * colour label) and the circles are a quiet tint of the text colour with
 * no border.
 */
const CIRCLE = 48;
const PILL_WIDTH = 160;
const GAP = 14;
const GLYPH = 20;

function Glyph({
  symbol,
  fallback,
  color,
  size = GLYPH,
}: {
  symbol: SFSymbol;
  fallback: React.ComponentProps<typeof Ionicons>['name'];
  color: string;
  size?: number;
}) {
  const s = moderateScale(size);
  return Platform.OS === 'ios' ? (
    <SymbolView name={symbol} size={s} tintColor={color} weight="semibold" />
  ) : (
    <Ionicons name={fallback} size={s} color={color} />
  );
}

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
    <View style={styles.row}>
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
      gap: moderateScale(GAP),
      paddingTop: moderateScale(8),
    },
    circle: {
      width: moderateScale(CIRCLE),
      height: moderateScale(CIRCLE),
      borderRadius: moderateScale(CIRCLE / 2),
      backgroundColor: Color(theme.colors.text).alpha(0.1).toString(),
      alignItems: 'center',
      justifyContent: 'center',
    },
    pill: {
      width: moderateScale(PILL_WIDTH),
      height: moderateScale(CIRCLE),
      borderRadius: moderateScale(CIRCLE / 2),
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
    pressed: {
      opacity: 0.7,
    },
  });
