// @ai-generated
import React from 'react';
import {
  Pressable,
  Text,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import {useRouter} from 'expo-router';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import {ScaledSheet, moderateScale} from '@/utils/scale';

/**
 * The home row that opens the hifz coach. Shown only where recitation runs,
 * and always free (the recognition model's licence forbids charging for it).
 */
export function HifzHomeRow({
  style,
}: {
  /** For a Home that spaces its sections its own way. */
  style?: StyleProp<ViewStyle>;
}): React.JSX.Element | null {
  const {theme} = useTheme();
  const {t} = useTranslation('home');
  const router = useRouter();
  if (!RECITATION_AVAILABLE) return null;
  return (
    <View style={[styles.section, style]}>
      <Pressable
        onPress={() => router.push('/hifz')}
        accessibilityRole="button"
        style={({pressed}) => [
          styles.card,
          {
            backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
            opacity: pressed ? 0.7 : 1,
          },
        ]}>
        <Text style={[styles.title, {color: theme.colors.text}]}>
          {t('hifz.home.title')}
        </Text>
        <Text style={[styles.body, {color: theme.colors.textSecondary}]}>
          {t('hifz.home.body')}
        </Text>
      </Pressable>
    </View>
  );
}

const styles = ScaledSheet.create({
  section: {
    marginBottom: moderateScale(24),
    paddingHorizontal: moderateScale(16),
  },
  card: {
    borderRadius: moderateScale(14),
    padding: moderateScale(16),
    gap: moderateScale(4),
  },
  title: {
    fontSize: moderateScale(17),
    fontFamily: 'Manrope-SemiBold',
  },
  body: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Regular',
    lineHeight: moderateScale(18),
  },
});
