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

import React, {useState, useMemo, useEffect, useCallback, useRef} from 'react'; // @ai
import {qfAction} from '@/services/analytics/qf/qfAction'; // @ai
import {View, Text, Pressable, ActivityIndicator, Linking} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import branding from '@/config/branding';
import {
  isFinalReflectionsFailure, // @ai
  type CommunityReflection,
} from '@/types/CommunityReflection';
// @ai-start
import {useTranslation} from 'react-i18next';
import {flipX, latinLetterSpacing} from '@/utils/rtl';
import {
  isWebReflectionUrl,
  LessonChip,
  openReflectionLabelKey,
} from '@/components/mushaf/reflectionCardParts';
// @ai-end
import {SheetScrollView} from './sheetGestures';
// @ai-start
import {ReflectionActionBar} from '@/components/reflections/ReflectionActionBar';
import {ReflectionComments} from '@/components/reflections/ReflectionComments';
import {ReflectionReportForm} from '@/components/reflections/ReflectionReportForm';
import {WriteReflectionForm} from '@/components/reflections/WriteReflectionForm';
import {confirmDiscardDraft} from '@/components/reflections/draftGuards';
import {discardReflectionDraft} from '@/components/reflections/useReflectionDraft';
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {
  useSheetBack,
  useSheetBackPress,
  useSheetDraftGuard,
} from '../sheetBack';
import {qfReflectCommentsOpened} from '@/services/analytics/qf/qfReflectEvents';
import {
  isAuthorBlocked,
  useReflectionBlocksStore,
} from '@/store/reflectionBlocksStore';
// @ai-end
import {useQfContentTime, useSheetFront} from '@/hooks/useQfContentTime'; // @ai
import {reflectionsContent} from '@/services/analytics/qf/qfContentTime'; // @ai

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

// @ai-start
/** What the popup shows: the list, or one post's comments or report form,
 *  or the form to write a reflection on this ayah. */
type Screen =
  | {kind: 'list'}
  | {kind: 'comments'; reflection: CommunityReflection}
  | {kind: 'report'; reflection: CommunityReflection}
  | {kind: 'write'};
// @ai-end

export const CommunityReflectionsContent: React.FC<
  CommunityReflectionsContentProps
> = ({surahNumber, ayahNumber, label}) => {
  const {theme} = useTheme();
  const {t, i18n} = useTranslation('sheets'); // @ai
  const language = i18n.language; // @ai
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseKey = `${surahNumber}:${ayahNumber}`;
  const [state, setState] = useState<FetchState>({kind: 'loading'});
  const [attempt, setAttempt] = useState(0); // @ai
  const retry = useCallback(() => setAttempt(n => n + 1), []); // @ai
  // @ai-start
  const [screen, setScreen] = useState<Screen>({kind: 'list'});
  // Whether the open form or comments hold text the reader wrote.
  const dirty = useRef(false);
  const setDirty = useCallback((value: boolean) => {
    dirty.current = value;
  }, []);
  const backToList = useCallback(() => {
    dirty.current = false;
    setScreen({kind: 'list'});
  }, []);
  // Back (the row below, the sheet's own, Android's) steps back to the list,
  // and asks first when that would throw away a draft.
  const discardDraft = useCallback(() => {
    // Only a reflection being written is saved on the device.
    if (screen.kind === 'write') discardReflectionDraft(verseKey);
  }, [screen.kind, verseKey]);
  const leave = useCallback(() => {
    if (!dirty.current) {
      backToList();
      return;
    }
    confirmDiscardDraft(() => {
      discardDraft();
      backToList();
    });
  }, [backToList, discardDraft]);
  useSheetBack(() => {
    if (screen.kind === 'list') return false;
    leave();
    return true;
  });
  // The row below goes through the sheet's handlers too, so from a
  // comment's report form it returns to the comments first.
  const pressSheetBack = useSheetBackPress();
  const pressBack = useCallback(() => {
    if (!pressSheetBack()) leave();
  }, [pressSheetBack, leave]);
  // A swipe or a backdrop tap asks before closing over a draft.
  useSheetDraftGuard(
    () => screen.kind !== 'list' && dirty.current,
    discardDraft,
  );
  const canWrite = useReflectionInteractionsAvailable();
  const blocked = useReflectionBlocksStore(s => s.blocked);
  // Authors the reader blocked are hidden on this device.
  const shown = useMemo(
    () =>
      state.kind === 'loaded'
        ? state.data.filter(r => !isAuthorBlocked(blocked, r.author))
        : [],
    [blocked, state],
  );
  // @ai-end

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
    // @ai: the app's language, as the inline card asks, so both share the
    // provider's cache. The reader opened this screen (or pressed Retry), so
    // it skips any pause the provider keeps for the passive inline cards.
    provider(surahNumber, ayahNumber, language, {refresh: true}) // @ai
      .then(data => {
        if (cancelled) return;
        setState({kind: 'loaded', data});
      })
      .catch((cause: unknown) => {
        if (cancelled) return;
        setState({kind: 'error', final: isFinalReflectionsFailure(cause)}); // @ai
      });
    return () => {
      cancelled = true;
    };
  }, [surahNumber, ayahNumber, language, attempt]); // @ai

  // @ai-start
  // Reading time while posts are listed (reflectionsContent): not while the
  // comments, a report or the write form take the list's place.
  useQfContentTime(
    screen.kind === 'list' ? reflectionsContent(verseKey, shown) : null, // @ai: the posts shown
    useSheetFront(),
  );
  // @ai-end

  return (
    <View style={styles.container}>
      <SheetScrollView
        style={styles.scrollContent}
        contentContainerStyle={styles.scrollInner}
        keyboardShouldPersistTaps="handled" // @ai: comment and write forms
        showsVerticalScrollIndicator={false}>
        {/* @ai-start */}
        {screen.kind !== 'list' && (
          <Pressable
            accessibilityRole="button"
            onPress={pressBack}
            hitSlop={moderateScale(8)}
            style={({pressed}) => [
              styles.backRow,
              pressed && styles.retryButtonPressed,
            ]}>
            <Feather
              name="chevron-left"
              size={moderateScale(16)}
              color={theme.colors.textSecondary}
              style={flipX}
            />
            <Text style={styles.backText}>{t('reflectionActions.back')}</Text>
          </Pressable>
        )}
        {/* @ai-end */}
        <View style={styles.verseBadge}>
          {/* @ai: the rewayah's own label when given */}
          <Text style={styles.verseBadgeText}>{label ?? verseKey}</Text>
        </View>

        {/* @ai-start */}
        {screen.kind === 'comments' ? (
          <View style={styles.reflectionList}>
            <ReflectionRow
              verseKey={verseKey}
              reflection={screen.reflection}
              styles={styles}
              theme={theme}
            />
            <ReflectionComments
              postId={screen.reflection.id}
              onDirtyChange={setDirty}
            />
          </View>
        ) : screen.kind === 'report' ? (
          <View style={styles.reflectionList}>
            <ReflectionReportForm
              postId={screen.reflection.id}
              onDone={backToList}
              onDirtyChange={setDirty}
            />
          </View>
        ) : screen.kind === 'write' ? (
          <View style={styles.reflectionList}>
            <WriteReflectionForm
              verseKey={verseKey}
              label={label ?? verseKey}
              surface="reflection_community"
              onDone={backToList}
              onDirtyChange={setDirty}
            />
          </View>
        ) : /* @ai-end */ state.kind === 'loading' ? (
          <View style={styles.loadingContainer}>
            <ActivityIndicator size="small" color={theme.colors.text} />
          </View>
        ) : state.kind === 'error' ? (
          <LoadFailed
            onRetry={state.final ? undefined : retry}
            styles={styles}
          /> // @ai
        ) : shown.length === 0 /* @ai */ ? (
          <View style={styles.emptyContainer}>
            <Feather
              name="message-square"
              size={moderateScale(28)}
              color={Color(theme.colors.text).alpha(0.2).toString()}
            />
            <Text style={styles.emptyTitle}>
              {t('communityReflections.empty')}
            </Text>
            {/* @ai-start */}
            {canWrite && (
              <WriteButton
                onPress={() => setScreen({kind: 'write'})}
                styles={styles}
              />
            )}
            {/* @ai-end */}
          </View>
        ) : (
          <>
            <Text style={styles.sectionLabel}>
              {t('communityReflections.count', {count: shown.length})}
            </Text>
            <View style={styles.reflectionList}>
              {shown.map(r => (
                <ReflectionRow
                  key={r.id}
                  verseKey={verseKey} // @ai
                  reflection={r}
                  styles={styles}
                  theme={theme}
                  // @ai-start
                  onOpenComments={() => {
                    setScreen({kind: 'comments', reflection: r});
                    qfReflectCommentsOpened(r);
                  }}
                  onReport={() => setScreen({kind: 'report', reflection: r})}
                  // @ai-end
                />
              ))}
              {/* @ai-start */}
              {canWrite && (
                <WriteButton
                  onPress={() => setScreen({kind: 'write'})}
                  styles={styles}
                />
              )}
              {/* @ai-end */}
            </View>
          </>
        )}
      </SheetScrollView>
    </View>
  );
};

// @ai-start
function WriteButton({
  onPress,
  styles,
}: {
  onPress: () => void;
  styles: ReturnType<typeof createStyles>;
}) {
  const {t} = useTranslation('sheets');
  return (
    <Pressable
      accessibilityRole="button"
      onPress={onPress}
      style={({pressed}) => [
        styles.writeButton,
        pressed && styles.retryButtonPressed,
      ]}>
      <Text style={styles.writeButtonText}>
        {t('reflectionActions.writeReflection')}
      </Text>
    </Pressable>
  );
}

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
  verseKey: string; // @ai
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
  // @ai-start
  /** Absent on the comments screen, where the row heads the comments. */
  onOpenComments?: () => void;
  onReport?: () => void;
  // @ai-end
}

function ReflectionRow({
  reflection,
  styles,
  theme,
  verseKey, // @ai
  onOpenComments, // @ai
  onReport, // @ai
}: ReflectionRowProps) {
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
        {reflection.type === 'lesson' && (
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
    backRow: {
      flexDirection: 'row',
      alignItems: 'center',
      alignSelf: 'flex-start',
      gap: moderateScale(2),
      paddingHorizontal: moderateScale(12),
      marginBottom: verticalScale(8),
    },
    backText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    writeButton: {
      alignSelf: 'center',
      marginTop: verticalScale(8),
      paddingHorizontal: moderateScale(16),
      paddingVertical: verticalScale(9),
      borderRadius: moderateScale(10),
      backgroundColor: theme.colors.text,
    },
    writeButtonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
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
