import React from 'react';
import {View, Text} from 'react-native';
import {moderateScale} from 'react-native-size-matters';
import {ScaledSheet} from 'react-native-size-matters';
import {Theme} from '@/utils/themeUtils';
import {useTheme} from '@/hooks/useTheme';
import {ReciterImage} from '@/components/ReciterImage';
import {ReciterHeaderProps} from '@/components/reciter-profile/types';
import {Link} from 'expo-router';
import {USE_GLASS} from '@/hooks/useGlassProps';

export const ReciterHeader: React.FC<ReciterHeaderProps> = ({
  reciter,
  showSearch,
  insets,
}) => {
  const {theme} = useTheme();
  const styles = createStyles(theme);

  const topPadding = showSearch
    ? moderateScale(15)
    : USE_GLASS
      ? moderateScale(10)
      : insets.top + moderateScale(50);

  // Sprint 6 — surface post-filter recitations count + narration tag line.
  // Optional fields, hidden when missing.
  const recitationsCount = reciter.recitationsCount ?? null;
  const narrationLabels = reciter.rewayat
    .map(r => r.name)
    .filter((n): n is string => Boolean(n));
  // Show narration tag line only if there's >1 narration to disambiguate.
  const narrationTagLine =
    narrationLabels.length > 1 ? narrationLabels.join(' · ') : null;

  return (
    <View style={[styles.container, {paddingTop: topPadding}]}>
      {USE_GLASS ? (
        <Link.AppleZoomTarget>
          <View>
            <ReciterImage
              reciterName={reciter.name}
              imageUrl={reciter.image_url || undefined}
              style={styles.reciterImage}
              profileIconSize={moderateScale(48)}
            />
          </View>
        </Link.AppleZoomTarget>
      ) : (
        <View>
          <ReciterImage
            reciterName={reciter.name}
            imageUrl={reciter.image_url || undefined}
            style={styles.reciterImage}
            profileIconSize={moderateScale(48)}
          />
        </View>
      )}
      <Text style={styles.reciterName} numberOfLines={2}>
        {reciter.name}
      </Text>
      {recitationsCount !== null && recitationsCount > 0 ? (
        <Text style={styles.reciterMeta} numberOfLines={1}>
          {recitationsCount === 1
            ? '1 recitation'
            : `${recitationsCount} recitations`}
        </Text>
      ) : null}
      {narrationTagLine ? (
        <Text style={styles.reciterNarrations} numberOfLines={1}>
          {narrationTagLine}
        </Text>
      ) : null}
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      alignItems: 'center',
      paddingHorizontal: moderateScale(20),
      paddingBottom: moderateScale(6),
      backgroundColor: theme.colors.background,
    },
    reciterImage: {
      width: moderateScale(110),
      height: moderateScale(110),
      borderRadius: moderateScale(14),
    },
    reciterName: {
      fontSize: moderateScale(20),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'center',
      marginTop: moderateScale(10),
      lineHeight: moderateScale(26),
    },
    reciterMeta: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary ?? theme.colors.text,
      opacity: 0.7,
      textAlign: 'center',
      marginTop: moderateScale(4),
      lineHeight: moderateScale(18),
    },
    reciterNarrations: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary ?? theme.colors.text,
      opacity: 0.55,
      textAlign: 'center',
      marginTop: moderateScale(2),
      lineHeight: moderateScale(16),
    },
  });
