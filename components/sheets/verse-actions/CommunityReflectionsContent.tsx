/**
 * RFC-018 — fullscreen community-reflections popup inside VerseActionsSheet.
 *
 * Opened by the "Community Reflections" row in the action sheet's EXPLORE
 * group (long-press an ayah). Unlike the inline slot
 * (`branding.ayahCommunityReflectionsComponent`, which a fork renders with
 * its own card styling), this popup is a GENERIC upstream list driven only by
 * the existing `branding.communityReflectionsProvider` field — no extra seam
 * (per RFC-018 §4). It renders the typed `CommunityReflection[]` directly.
 *
 * The action-sheet row is gated on `branding.communityReflectionsProvider`,
 * so a fork without a provider never reaches this screen; the early-return
 * below is purely defensive.
 *
 * See docs/rfcs/018-community-reflections-provider.md.
 */

import React, {useState, useMemo, useEffect, useCallback} from 'react';
import {View, Text, Pressable, ActivityIndicator, Linking} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import branding from '@/config/branding';
import {
  reflectionsFailureHints, // @ai
  type CommunityReflection,
} from '@/types/CommunityReflection';
// @ai-start
import {useTranslation} from 'react-i18next';
import {latinLetterSpacing} from '@/utils/rtl';
// @ai-end
import {SheetScrollView} from './sheetGestures';

interface CommunityReflectionsContentProps {
  surahNumber: number;
  ayahNumber: number;
  // @ai-start
  /** The verse's label in the shown rewayah's numbering (the provider is
   *  asked for the Hafs verse surahNumber:ayahNumber). Default "S:A". */
  label?: string;
  // @ai-end
}

type FetchState =
  | {kind: 'loading'}
  | {kind: 'loaded'; data: CommunityReflection[]}
  | {kind: 'error'; final: boolean}; // @ai: final = Try again cannot help

export const CommunityReflectionsContent: React.FC<
  CommunityReflectionsContentProps
> = ({surahNumber, ayahNumber, label}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('sheets'); // @ai
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseKey = `${surahNumber}:${ayahNumber}`;
  const [state, setState] = useState<FetchState>({kind: 'loading'});
  const [attempt, setAttempt] = useState(0); // @ai
  const retry = useCallback(() => setAttempt(n => n + 1), []); // @ai

  useEffect(() => {
    const provider = branding.communityReflectionsProvider;
    if (!provider) {
      // A fork without a provider never reaches this screen — the EXPLORE
      // row is gated — but stay defensive.
      setState({kind: 'loaded', data: []});
      return;
    }
    let cancelled = false;
    setState({kind: 'loading'});
    // `locale` is intentionally omitted: stock Bayaan has no reliable BCP-47
    // source (translation-edition ids don't map to language tags), so we lean
    // on the contract's `undefined → provider's own default`. The reader
    // opened this screen (or pressed Retry), so it skips any failure backoff
    // the provider keeps for the passive inline cards.
    provider(surahNumber, ayahNumber, undefined, {refresh: true}) // @ai
      .then(data => {
        if (cancelled) return;
        setState({kind: 'loaded', data});
      })
      .catch((cause: unknown) => {
        if (cancelled) return;
        setState({kind: 'error', final: reflectionsFailureHints(cause).final}); // @ai
      });
    return () => {
      cancelled = true;
    };
  }, [surahNumber, ayahNumber, attempt]); // @ai

  return (
    <View style={styles.container}>
      <SheetScrollView
        style={styles.scrollContent}
        contentContainerStyle={styles.scrollInner}
        showsVerticalScrollIndicator={false}>
        <View style={styles.verseBadge}>
          {/* @ai: the rewayah's own label when given */}
          <Text style={styles.verseBadgeText}>{label ?? verseKey}</Text>
        </View>

        {state.kind === 'loading' ? (
          <View style={styles.loadingContainer}>
            <ActivityIndicator size="small" color={theme.colors.text} />
          </View>
        ) : state.kind === 'error' ? (
          <LoadFailed
            onRetry={state.final ? undefined : retry}
            styles={styles}
          /> // @ai
        ) : state.data.length === 0 ? (
          <View style={styles.emptyContainer}>
            <Feather
              name="message-square"
              size={moderateScale(28)}
              color={Color(theme.colors.text).alpha(0.2).toString()}
            />
            <Text style={styles.emptyTitle}>
              {t('communityReflections.empty')}
            </Text>
          </View>
        ) : (
          <>
            <Text style={styles.sectionLabel}>
              {t('communityReflections.count', {count: state.data.length})}
            </Text>
            <View style={styles.reflectionList}>
              {state.data.map(r => (
                <ReflectionRow
                  key={r.id}
                  reflection={r}
                  styles={styles}
                  theme={theme}
                />
              ))}
            </View>
          </>
        )}
      </SheetScrollView>
    </View>
  );
};

// @ai-start
/** A failed load; without `onRetry`, asking again this session cannot help. */
function LoadFailed({
  onRetry,
  styles,
}: {
  onRetry?: () => void;
  styles: ReturnType<typeof createStyles>;
}) {
  const {t} = useTranslation(['sheets', 'common']);
  if (!onRetry) {
    return (
      <View style={styles.errorContainer}>
        <Text style={styles.errorText}>
          {t('communityReflections.unavailable')}
        </Text>
      </View>
    );
  }
  return (
    <View style={styles.errorContainer}>
      <Text style={styles.errorText}>
        {t('communityReflections.loadFailed')}
      </Text>
      <Pressable
        onPress={onRetry}
        accessibilityRole="button"
        hitSlop={8}
        style={({pressed}) => [
          styles.retryButton,
          pressed && styles.retryButtonPressed,
        ]}>
        <Text style={styles.retryButtonText}>
          {t('common:actions.tryAgain')}
        </Text>
      </Pressable>
    </View>
  );
}
// @ai-end

interface ReflectionRowProps {
  reflection: CommunityReflection;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}

function ReflectionRow({reflection, styles, theme}: ReflectionRowProps) {
  const {t} = useTranslation('sheets'); // @ai
  // Community-authored URL supplied by a fork's provider — only web schemes
  // may reach Linking.openURL (blocks intent://, javascript:, file:, …).
  const isWebUrl = /^https?:\/\//i.test(reflection.url);
  const isLesson = reflection.type === 'lesson'; // @ai
  const handleOpen = useCallback(() => {
    if (isWebUrl) Linking.openURL(reflection.url);
  }, [isWebUrl, reflection.url]);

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
        {isLesson && (
          <View style={styles.lessonChip}>
            <Text style={styles.lessonChipText}>
              {t('communityReflections.lesson')}
            </Text>
          </View>
        )}
        {/* @ai-end */}
      </View>
      <Text style={styles.reflectionBody}>{reflection.body.trim()}</Text>
      <View style={styles.metaRow}>
        {reflection.likesCount > 0 && (
          <View style={styles.metaItem}>
            <Feather
              name="heart"
              size={moderateScale(11)}
              color={theme.colors.textSecondary}
            />
            <Text style={styles.metaText}>{reflection.likesCount}</Text>
          </View>
        )}
        {reflection.commentsCount > 0 && (
          <View style={styles.metaItem}>
            <Feather
              name="message-circle"
              size={moderateScale(11)}
              color={theme.colors.textSecondary}
            />
            <Text style={styles.metaText}>{reflection.commentsCount}</Text>
          </View>
        )}
        {/* @ai-start */}
        {isWebUrl && (
          <Pressable
            accessibilityRole="link"
            accessibilityLabel={t(
              isLesson
                ? 'communityReflections.openLessonLabel'
                : 'communityReflections.openLabel',
              {author: reflection.author.name},
            )}
            hitSlop={moderateScale(8)}
            onPress={handleOpen}
            style={styles.openLink}>
            <Text style={styles.openLinkText} numberOfLines={1}>
              {t('communityReflections.open')}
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
    container: {
      flex: 1,
    },
    scrollContent: {
      flex: 1,
    },
    scrollInner: {
      paddingTop: verticalScale(16),
      paddingBottom: verticalScale(24),
    },
    verseBadge: {
      alignSelf: 'center',
      backgroundColor: Color(theme.colors.text).alpha(0.05).toString(),
      borderRadius: moderateScale(8),
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(4),
      marginBottom: verticalScale(14),
    },
    verseBadgeText: {
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.textSecondary).alpha(0.7).toString(),
      letterSpacing: 0.3,
    },
    loadingContainer: {
      paddingVertical: verticalScale(40),
      alignItems: 'center',
    },
    emptyContainer: {
      paddingVertical: verticalScale(40),
      alignItems: 'center',
      gap: moderateScale(10),
      paddingHorizontal: moderateScale(20),
    },
    emptyTitle: {
      fontSize: moderateScale(15),
      fontFamily: 'Manrope-SemiBold',
      color: Color(theme.colors.text).alpha(0.7).toString(),
      marginTop: verticalScale(4),
    },
    // @ai-start
    errorContainer: {
      paddingVertical: verticalScale(40),
      paddingHorizontal: moderateScale(20),
      alignItems: 'center',
      gap: verticalScale(12),
    },
    errorText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      lineHeight: moderateScale(19),
    },
    retryButton: {
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    retryButtonPressed: {
      opacity: 0.7,
    },
    retryButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    // @ai-end
    sectionLabel: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textTertiary,
      letterSpacing: latinLetterSpacing(1.2), // @ai
      textTransform: 'uppercase',
      marginBottom: verticalScale(10),
      paddingHorizontal: moderateScale(16),
    },
    reflectionList: {
      gap: moderateScale(8),
      paddingHorizontal: moderateScale(16),
    },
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
    lessonChip: {
      paddingHorizontal: moderateScale(6),
      paddingVertical: moderateScale(1),
      borderRadius: moderateScale(6),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    lessonChipText: {
      fontSize: moderateScale(10.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    openLink: {
      marginStart: 'auto',
    },
    openLinkText: {
      fontSize: moderateScale(11.5),
      color: theme.colors.textSecondary,
      fontFamily: 'Manrope-Medium',
    },
    // @ai-end
    metaItem: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(4),
    },
    metaText: {
      fontSize: moderateScale(11.5),
      color: theme.colors.textSecondary,
      fontFamily: 'Manrope-Regular',
    },
  });
