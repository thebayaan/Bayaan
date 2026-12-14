// @ai-generated
/**
 * Bayaan's RFC-018 inline render slot (`branding.ayahCommunityReflectionsComponent`):
 * the most popular reviewed QuranReflect reflection on an ayah, shown under
 * its verse row when the reader turns on Community Reflections.
 *
 * Hot-path contract (RFC-018 §3): it never blocks the row (nothing renders
 * until the provider answers, and nothing at all when the ayah has no
 * reflections or the request fails), and it ignores a late answer for an ayah
 * a recycled row no longer shows. It asks only once its row has been on
 * screen (`isVisible`, from the list's viewability) for `FETCH_DELAY_MS`, so
 * rows drawn ahead of the reader and a fast scroll past many ayahs send no
 * requests. The mount site wraps it in a silent error
 * boundary.
 *
 * Screen readers read the excerpt as text; the link to the post is its own
 * "Read on QuranReflect" control.
 */
import React, {
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
} from 'react';
import {Linking, Pressable, Text, View} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import branding from '@/config/branding';
import {useTheme} from '@/hooks/useTheme';
import {latinLetterSpacing} from '@/utils/rtl';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {ReflectionLinkContext} from './reflectionLinkAction';
import {
  reflectionsFailureHints,
  type CommunityReflection,
} from '@/types/CommunityReflection';

/** How long a row must stay on screen before it asks for its reflection. */
export const FETCH_DELAY_MS = 400;

interface QuranReflectAyahReflectionProps {
  surahNumber: number;
  ayahNumber: number;
  /** Whether the row is on screen (RFC-018 slot prop); absent means yes. */
  isVisible?: boolean;
}

interface Loaded {
  verseKey: string;
  reflection: CommunityReflection | null;
}

export const QuranReflectAyahReflection: React.FC<
  QuranReflectAyahReflectionProps
> = ({surahNumber, ayahNumber, isVisible = true}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('reader');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseKey = `${surahNumber}:${ayahNumber}`;
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [attempt, setAttempt] = useState(0);
  const answered = loaded?.verseKey === verseKey;

  // The wait runs only while the row is on screen: a row drawn ahead of the
  // reader, or one scrolled away before the wait ends, asks for nothing.
  // Only a successful answer (an empty one too) settles the ayah. A failure
  // leaves it unanswered: the next time the row is on screen it asks again,
  // and a row that stays on screen (a page of the paged reader) asks once
  // more when the provider says it will (`retryInMs`). The provider's
  // backoff keeps that from becoming a request storm, and an answer the
  // popup fetched meanwhile comes from its cache.
  useEffect(() => {
    const provider = branding.communityReflectionsProvider;
    if (!provider || !isVisible || answered) return;
    let current = true;
    let retryTimer: ReturnType<typeof setTimeout> | undefined;
    const timer = setTimeout(() => {
      provider(surahNumber, ayahNumber)
        .then(reflections => {
          if (current) {
            setLoaded({verseKey, reflection: reflections[0] ?? null});
          }
        })
        .catch((cause: unknown) => {
          // Unanswered: render nothing now.
          const {final, retryInMs} = reflectionsFailureHints(cause);
          if (!current || final || retryInMs === null) return;
          retryTimer = setTimeout(() => setAttempt(n => n + 1), retryInMs);
        });
    }, FETCH_DELAY_MS);
    return () => {
      current = false;
      clearTimeout(timer);
      clearTimeout(retryTimer);
    };
  }, [surahNumber, ayahNumber, verseKey, isVisible, answered, attempt]);

  // A recycled row keeps the previous ayah's state until its own answer lands.
  const reflection = loaded?.verseKey === verseKey ? loaded.reflection : null;
  // Only web links may reach Linking.openURL.
  const isWebUrl = reflection ? /^https:\/\//i.test(reflection.url) : false;
  const handleOpen = useCallback(() => {
    if (reflection && isWebUrl) Linking.openURL(reflection.url);
  }, [isWebUrl, reflection]);
  const isLesson = reflection?.type === 'lesson';
  const openLabel = reflection
    ? t(
        isLesson
          ? 'communityReflections.openLessonLabel'
          : 'communityReflections.openLabel',
        {author: reflection.author.name},
      )
    : '';

  // The verse row is one element to VoiceOver, so it offers the link as an
  // action of its own (see reflectionLinkAction.ts).
  const registerLink = useContext(ReflectionLinkContext);
  useEffect(() => {
    if (!registerLink || !isWebUrl) return undefined;
    return registerLink({verseKey, label: openLabel, open: handleOpen});
  }, [registerLink, isWebUrl, verseKey, openLabel, handleOpen]);

  if (!reflection) return null;

  // The whole card opens the post for a tap, but screen readers skip it as
  // a target (`accessible={false}`) so they read the heading, the excerpt
  // and the author, then reach the separate "Read on QuranReflect" link.
  return (
    <Pressable
      accessible={false}
      disabled={!isWebUrl}
      onPress={handleOpen}
      style={({pressed}) => [styles.card, pressed && styles.cardPressed]}>
      {isLesson ? (
        <View style={styles.lessonChip}>
          <Text style={styles.lessonChipText}>
            {t('communityReflections.lesson')}
          </Text>
        </View>
      ) : (
        <Text style={styles.label}>{t('communityReflections.title')}</Text>
      )}
      <Text style={styles.body} numberOfLines={4}>
        {reflection.body}
      </Text>
      <View style={styles.footer}>
        <View style={styles.author}>
          <Text style={styles.authorName} numberOfLines={1}>
            {reflection.author.name}
          </Text>
          {reflection.author.verified && (
            <Feather
              name="check-circle"
              size={moderateScale(11)}
              color={Color(theme.colors.text).alpha(0.6).toString()}
            />
          )}
        </View>
        {isWebUrl && (
          <Pressable
            accessibilityRole="link"
            accessibilityLabel={openLabel}
            hitSlop={moderateScale(8)}
            onPress={handleOpen}>
            <Text style={styles.readOn} numberOfLines={1}>
              {t('communityReflections.readOn')}
            </Text>
          </Pressable>
        )}
      </View>
    </Pressable>
  );
};

QuranReflectAyahReflection.displayName = 'QuranReflectAyahReflection';

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      marginTop: verticalScale(10),
      paddingVertical: moderateScale(10),
      paddingHorizontal: moderateScale(12),
      borderRadius: moderateScale(12),
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    cardPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    label: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
      marginBottom: verticalScale(6),
    },
    lessonChip: {
      alignSelf: 'flex-start',
      paddingHorizontal: moderateScale(7),
      paddingVertical: moderateScale(2),
      borderRadius: moderateScale(6),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
      marginBottom: verticalScale(6),
    },
    lessonChipText: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      letterSpacing: latinLetterSpacing(1.2),
      textTransform: 'uppercase',
    },
    body: {
      fontSize: moderateScale(13),
      lineHeight: moderateScale(19),
      color: Color(theme.colors.text).alpha(0.85).toString(),
      fontFamily: 'Manrope-Regular',
    },
    footer: {
      flexDirection: 'row',
      alignItems: 'center',
      justifyContent: 'space-between',
      gap: moderateScale(10),
      marginTop: verticalScale(8),
    },
    author: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(5),
      flexShrink: 1,
    },
    authorName: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      flexShrink: 1,
    },
    readOn: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
