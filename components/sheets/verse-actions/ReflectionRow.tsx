/**
 * One post in the Community Reflections popup: in its lists, and above its
 * comments.
 */
import React, {useCallback, useMemo} from 'react';
import {View, Text, Pressable, Linking} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next'; // @ai
import {
  isWebReflectionUrl,
  LessonChip,
  openReflectionLabelKey,
} from '@/components/mushaf/reflectionCardParts'; // @ai
import {ReflectionActionBar} from '@/components/reflections/ReflectionActionBar'; // @ai
import {useTheme} from '@/hooks/useTheme';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import type {CommunityReflection} from '@/types/CommunityReflection';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

interface ReflectionRowProps {
  reflection: CommunityReflection;
  verseKey: string; // @ai
  // @ai-start
  /** Listed under Lessons, where the Lesson label would say nothing new. */
  inLessons?: boolean;
  /** Whether the reader sees the list the row is in. */
  inFront?: boolean;
  /** Absent on the comments screen, where the row heads the comments. */
  onOpenComments?: () => void;
  onReport?: () => void;
  // @ai-end
}

export function ReflectionRow({
  reflection,
  verseKey, // @ai
  inLessons, // @ai
  inFront, // @ai
  onOpenComments, // @ai
  onReport, // @ai
}: ReflectionRowProps) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const {t} = useTranslation('sheets'); // @ai
  // Community-authored URL supplied by a fork's provider — only web schemes
  // may reach Linking.openURL (blocks intent://, javascript:, file:, …).
  const isWebUrl = isWebReflectionUrl(reflection.url); // @ai
  const handleOpen = useCallback(() => {
    if (isWebUrl) {
      Linking.openURL(reflection.url);
      // @ai: a link out to QuranReflect
      qfAction('reflection_opened', {
        ayah_key: verseKey,
        post_id: reflection.id,
      });
    }
  }, [isWebUrl, reflection.url, reflection.id, verseKey]); // @ai

  // @ai: the card opens the post for a tap, but screen readers skip it as a
  // target (`accessible={false}`): they read the author and the reflection as
  // text, then reach the separate labelled link.
  return (
    <Pressable
      accessible={false} // @ai
      disabled={!isWebUrl}
      style={({pressed}) => [
        styles.reflectionCard,
        pressed && styles.reflectionCardPressed,
      ]}
      onPress={handleOpen}>
      <View style={styles.reflectionHeader}>
        <Text style={styles.authorName} numberOfLines={1}>
          {reflection.author.name}
        </Text>
        {reflection.author.verified && (
          <Feather
            name="check-circle"
            size={moderateScale(12)}
            color={Color(theme.colors.text).alpha(0.6).toString()}
          />
        )}
        {/* @ai-start */}
        {reflection.type === 'lesson' && !inLessons && (
          <LessonChip label={t('communityReflections.lesson')} />
        )}
        {/* @ai-end */}
      </View>
      <Text style={styles.reflectionBody}>{reflection.body.trim()}</Text>
      <View style={styles.metaRow}>
        {/* @ai-start */}
        {onOpenComments && onReport && (
          <ReflectionActionBar
            reflection={reflection}
            onOpenComments={onOpenComments}
            onReport={onReport}
            surface="reflection_community"
            inFront={inFront}
          />
        )}
        {isWebUrl && (
          <Pressable
            accessibilityRole="link"
            accessibilityLabel={t(openReflectionLabelKey(reflection), {
              author: reflection.author.name,
            })}
            hitSlop={moderateScale(8)}
            onPress={handleOpen}
            style={styles.openLink}>
            <Text style={styles.openLinkText} numberOfLines={1}>
              {t(
                reflection.type === 'lesson'
                  ? 'communityReflections.openLesson'
                  : 'communityReflections.open',
              )}
            </Text>
          </Pressable>
        )}
        {/* @ai-end */}
      </View>
    </Pressable>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    reflectionCard: {
      paddingVertical: moderateScale(12),
      paddingHorizontal: moderateScale(14),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    reflectionCardPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    reflectionHeader: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
      marginBottom: verticalScale(6),
    },
    authorName: {
      fontSize: moderateScale(13),
      color: theme.colors.text,
      fontFamily: 'Manrope-SemiBold',
      flexShrink: 1,
    },
    reflectionBody: {
      fontSize: moderateScale(13.5),
      lineHeight: moderateScale(20),
      color: theme.colors.text,
      fontFamily: 'Manrope-Regular',
    },
    metaRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(14),
      marginTop: verticalScale(10),
    },
    // @ai-start
    openLink: {
      marginStart: 'auto',
    },
    openLinkText: {
      fontSize: moderateScale(11.5),
      color: theme.colors.textSecondary,
      fontFamily: 'Manrope-Medium',
    },
    // @ai-end
  });
