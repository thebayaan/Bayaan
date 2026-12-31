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
 *
 * It shows the most popular reflection whose author the reader has not
 * blocked, with a small like, comments and more bar; comments and the report
 * form open in the 'reflection' sheet.
 */
import React, {
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
} from 'react';
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {Linking, Pressable, Text, View} from 'react-native';
import {SheetManager} from 'react-native-actions-sheet';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import branding from '@/config/branding';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {ReflectionLinkContext} from './reflectionLinkAction';
import {ReflectionActionBar} from '@/components/reflections/ReflectionActionBar';
import {qfReflectCommentsOpened} from '@/services/analytics/qf/qfReflectEvents';
import {
  isAuthorBlocked,
  useReflectionBlocksStore,
} from '@/store/reflectionBlocksStore';
import {
  isWebReflectionUrl,
  LessonChip,
  openReflectionLabelKey,
} from './reflectionCardParts';
import {
  reflectionsResumeSignal,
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
  /** The ayah and language it answers, e.g. "2:255|en". */
  key: string;
  reflections: CommunityReflection[];
}

export const QuranReflectAyahReflection: React.FC<
  QuranReflectAyahReflectionProps
> = ({surahNumber, ayahNumber, isVisible = true}) => {
  const {theme} = useTheme();
  const {t, i18n} = useTranslation('reader');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseKey = `${surahNumber}:${ayahNumber}`;
  // The app's language: a change asks again instead of keeping the old one.
  const language = i18n.language;
  const key = `${verseKey}|${language}`;
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  // Bumped when the provider's pause ends, to ask again while still shown.
  const [attempt, setAttempt] = useState(0);
  const answered = loaded?.key === key;

  // The wait runs only while the row is on screen: a row drawn ahead of the
  // reader, or one scrolled away before the wait ends, asks for nothing.
  // Only a successful answer (an empty one too) settles the ayah. A failure
  // leaves it unanswered: the row asks again the next time it is on screen,
  // or, if it stays on screen (the paged reader), when the provider's pause
  // ends (`resumed`). The pause keeps that from becoming a request storm, and
  // an answer the popup fetched meanwhile comes from its cache. Leaving the
  // screen aborts the request, so a queued one is never sent.
  useEffect(() => {
    const provider = branding.communityReflectionsProvider;
    if (!provider || !isVisible || answered) return;
    let current = true;
    const controller = new AbortController();
    const timer = setTimeout(() => {
      provider(surahNumber, ayahNumber, language, {signal: controller.signal})
        .then(reflections => {
          if (current) setLoaded({key, reflections});
        })
        .catch((cause: unknown) => {
          // Unanswered: render nothing now; ask again as above.
          reflectionsResumeSignal(cause)?.then(() => {
            if (current) setAttempt(value => value + 1);
          });
        });
    }, FETCH_DELAY_MS);
    return () => {
      current = false;
      clearTimeout(timer);
      controller.abort();
    };
  }, [surahNumber, ayahNumber, language, key, isVisible, answered, attempt]);

  // A recycled row keeps the previous ayah's state until its own answer lands.
  // The first reflection by an author the reader has not blocked.
  const blocked = useReflectionBlocksStore(state => state.blocked);
  const reflection = useMemo(
    () =>
      loaded?.key === key
        ? (loaded.reflections.find(r => !isAuthorBlocked(blocked, r.author)) ??
          null)
        : null,
    [blocked, key, loaded],
  );
  const openSheet = useCallback(
    (mode: 'comments' | 'report') => {
      if (!reflection) return;
      SheetManager.show('reflection', {payload: {reflection, mode}}).catch(
        () => undefined,
      );
      if (mode === 'comments') qfReflectCommentsOpened(reflection);
    },
    [reflection],
  );
  const openComments = useCallback(() => openSheet('comments'), [openSheet]);
  const openReport = useCallback(() => openSheet('report'), [openSheet]);
  const isWebUrl = reflection ? isWebReflectionUrl(reflection.url) : false;
  const handleOpen = useCallback(() => {
    if (reflection && isWebUrl) {
      Linking.openURL(reflection.url);
      // @ai: a link out to QuranReflect
      qfAction('reflection_opened', {
        ayah_key: verseKey,
        post_id: reflection.id,
      });
    }
  }, [isWebUrl, reflection, verseKey]);
  const openLabel = reflection
    ? t(openReflectionLabelKey(reflection), {author: reflection.author.name})
    : '';

  // The verse row is one element to VoiceOver, so it offers the link (and,
  // through the action bar, like, comments and more) as actions of its own
  // (see reflectionLinkAction.ts).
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
      {reflection.type === 'lesson' ? (
        <LessonChip
          label={t('communityReflections.lesson')}
          style={styles.lessonChip}
        />
      ) : (
        <Text style={styles.label}>{t('communityReflections.title')}</Text>
      )}
      <Text style={styles.body} numberOfLines={4}>
        {reflection.body}
      </Text>
      <View style={styles.actions}>
        <ReflectionActionBar
          reflection={reflection}
          onOpenComments={openComments}
          onReport={openReport}
          surface="quran_reader"
          compact
          rowActionsVerseKey={verseKey}
        />
      </View>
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
    actions: {
      marginTop: verticalScale(8),
    },
    cardPressed: {
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    label: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
      marginBottom: verticalScale(6),
    },
    lessonChip: {
      alignSelf: 'flex-start',
      marginBottom: verticalScale(6),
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
