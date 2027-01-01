// @ai-generated
/**
 * One of the reader's own reflections on the My reflections page: where it
 * is in the Quran, its text, date and counts, whether others see it, and
 * Edit (where QuranReflect takes one) and Delete.
 */
import React, {useMemo} from 'react';
import {Pressable, Text, View} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {HeartIcon} from '@/components/Icons';
import {useQuranVerseLabel} from '@/components/search/quran/quranVerseLabel';
import {useTheme} from '@/hooks/useTheme';
import {formatNumber, localizeDigits} from '@/i18n/format';
import {currentLanguage} from '@/i18n/language';
import {getIntlLocale} from '@/i18n/languages';
import type {
  MyReflection,
  ReflectionRange,
} from '@/services/reflections/reflectionInteractions';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

const STATUS_LABEL_KEYS = {
  under_review: 'myReflections.underReview',
  published: 'myReflections.published',
  hidden: 'myReflections.hidden',
} as const;

/** `2:255`, or `2:255-257` for several verses. */
function verseKeyOf({surah, from, to}: ReflectionRange): string {
  return from === to ? `${surah}:${from}` : `${surah}:${from}-${to}`;
}

function formatDate(isoDate: string): string {
  // Hermes formats some locales with Western digits; match the UI's digits.
  return localizeDigits(
    new Date(isoDate).toLocaleDateString(getIntlLocale(currentLanguage), {
      year: 'numeric',
      month: 'short',
      day: 'numeric',
    }),
  );
}

interface MyReflectionCardProps {
  reflection: MyReflection;
  onEdit: (reflection: MyReflection) => void;
  onDelete: (reflection: MyReflection) => void;
}

export const MyReflectionCard: React.FC<MyReflectionCardProps> = ({
  reflection,
  onEdit,
  onDelete,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['settings', 'sheets', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseLabel = useQuranVerseLabel();
  const iconColor = Color(theme.colors.text).alpha(0.5).toString();
  const likes = formatNumber(reflection.likesCount);
  const comments = formatNumber(reflection.commentsCount);

  return (
    <View style={styles.card}>
      {reflection.ranges.map(range => (
        <Text key={verseKeyOf(range)} style={styles.verse}>
          {verseLabel(verseKeyOf(range))}
        </Text>
      ))}
      <View style={styles.meta}>
        <Text style={styles.pill}>
          {t(STATUS_LABEL_KEYS[reflection.status])}
        </Text>
        {reflection.visibility === 'members' && (
          <Text style={styles.pill}>{t('myReflections.membersOnly')}</Text>
        )}
        <Text style={styles.muted}>{formatDate(reflection.createdAt)}</Text>
      </View>
      <Text style={styles.body}>{reflection.body}</Text>
      <View style={styles.footer}>
        <View
          style={styles.count}
          accessible
          accessibilityLabel={t('myReflections.likes')}
          accessibilityValue={{text: likes}}>
          <HeartIcon size={moderateScale(16)} color={iconColor} />
          <Text style={styles.muted}>{likes}</Text>
        </View>
        <View
          style={styles.count}
          accessible
          accessibilityLabel={t('sheets:reflectionActions.comments')}
          accessibilityValue={{text: comments}}>
          <Feather
            name="message-circle"
            size={moderateScale(14)}
            color={iconColor}
          />
          <Text style={styles.muted}>{comments}</Text>
        </View>
        <View style={styles.actions}>
          {reflection.editable !== false && (
            <Pressable
              accessibilityRole="button"
              hitSlop={moderateScale(8)}
              onPress={() => onEdit(reflection)}
              style={({pressed}) => [styles.action, pressed && styles.pressed]}>
              <Text style={styles.actionText}>{t('common:actions.edit')}</Text>
            </Pressable>
          )}
          <Pressable
            accessibilityRole="button"
            hitSlop={moderateScale(8)}
            onPress={() => onDelete(reflection)}
            style={({pressed}) => [styles.action, pressed && styles.pressed]}>
            <Text style={styles.actionText}>{t('common:actions.delete')}</Text>
          </Pressable>
        </View>
      </View>
    </View>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      gap: verticalScale(8),
      padding: moderateScale(14),
      marginBottom: verticalScale(10),
      borderRadius: moderateScale(14),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    verse: {
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
      textAlign: 'left',
    },
    meta: {
      flexDirection: 'row',
      flexWrap: 'wrap',
      alignItems: 'center',
      gap: moderateScale(8),
    },
    pill: {
      paddingHorizontal: moderateScale(8),
      paddingVertical: verticalScale(2),
      borderRadius: moderateScale(6),
      overflow: 'hidden',
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    muted: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    body: {
      fontSize: moderateScale(14),
      lineHeight: moderateScale(21),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.text,
    },
    footer: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(14),
    },
    count: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(4),
    },
    actions: {
      flexDirection: 'row',
      gap: moderateScale(16),
      marginStart: 'auto',
    },
    action: {
      paddingVertical: verticalScale(6),
    },
    actionText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    pressed: {
      opacity: 0.7,
    },
  });
