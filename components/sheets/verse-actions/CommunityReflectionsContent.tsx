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
 * With a provider that lists posts by type (Bayaan's), reflections and
 * lessons have a tab each. A list loads when it is first shown, and stays
 * laid out behind the other tab, the comments and the forms, so the reader
 * finds it where they left it. A fork's provider without `listByType` keeps
 * the one list.
 *
 * The action-sheet row is gated on `branding.communityReflectionsProvider`,
 * so a fork without a provider never reaches this screen.
 *
 * See docs/rfcs/018-community-reflections-provider.md.
 */

import React, {useState, useMemo, useCallback} from 'react'; // @ai
import {View, Text, Pressable, ActivityIndicator} from 'react-native';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTheme} from '@/hooks/useTheme';
import {Theme} from '@/utils/themeUtils';
import branding from '@/config/branding';
// @ai-start
import type {CommunityReflectionType} from '@/types/CommunityReflection';
import TabSelector from '@/components/TabSelector';
import {
  useReflectionFeed,
  type ReflectionFeed,
} from '@/hooks/useReflectionFeed';
import {useTranslation} from 'react-i18next';
import {latinLetterSpacing} from '@/utils/rtl';
// @ai-end
import {SheetScrollView} from './sheetGestures';
// @ai-start
import {useReflectionInteractionsAvailable} from '@/hooks/useReflectionInteractionsAvailable';
import {ReflectionRow} from './ReflectionRow';
import {
  ReflectionScreens,
  useReflectionScreens,
  VerseBadge,
  type ReflectionScreen,
} from './ReflectionScreens';
import {qfReflectCommentsOpened} from '@/services/analytics/qf/qfReflectEvents';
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

// @ai-start
/** The tabs, the first one open at first. */
const TABS: CommunityReflectionType[] = ['reflection', 'lesson'];

/** The translation keys that name what a list holds. */
const LIST_TEXTS = {
  reflection: {
    tab: 'communityReflections.reflectionsTab',
    back: 'reflectionActions.back',
    count: 'communityReflections.count',
    empty: 'communityReflections.empty',
    loadFailed: 'communityReflections.loadFailed',
    unavailable: 'communityReflections.unavailable',
    see: 'communityReflections.seeReflections',
  },
  lesson: {
    tab: 'communityReflections.lessonsTab',
    back: 'communityReflections.lessonsTab',
    count: 'communityReflections.lessonCount',
    empty: 'communityReflections.lessonsEmpty',
    loadFailed: 'communityReflections.lessonsLoadFailed',
    unavailable: 'communityReflections.lessonsUnavailable',
    see: 'communityReflections.seeLessons',
  },
} as const;

// @ai-end

export const CommunityReflectionsContent: React.FC<
  CommunityReflectionsContentProps
> = ({surahNumber, ayahNumber, label}) => {
  const {theme} = useTheme();
  const {t, i18n} = useTranslation('sheets'); // @ai
  const language = i18n.language; // @ai
  const styles = useMemo(() => createStyles(theme), [theme]);
  const verseKey = `${surahNumber}:${ayahNumber}`;
  // @ai-start
  const tabbed = !!branding.communityReflectionsProvider?.listByType;
  const [tab, setTab] = useState<CommunityReflectionType>('reflection');
  const [lessonsOpened, setLessonsOpened] = useState(false);
  const openTab = useCallback((next: CommunityReflectionType) => {
    setTab(next);
    if (next === 'lesson') setLessonsOpened(true);
  }, []);
  // The app's language, as the inline card asks.
  const verse = {surahNumber, ayahNumber, language};
  const feeds: Record<CommunityReflectionType, ReflectionFeed> = {
    reflection: useReflectionFeed({
      ...verse,
      type: tabbed ? 'reflection' : undefined,
    }),
    lesson: useReflectionFeed({
      ...verse,
      type: 'lesson',
      enabled: tabbed && lessonsOpened,
    }),
  };
  const screens = useReflectionScreens(verseKey);
  const {screen} = screens;
  const canWrite = useReflectionInteractionsAvailable();
  // Reading time while posts are listed (reflectionsContent): not while the
  // comments, a report or the write form take the list's place.
  useQfContentTime(
    screen.kind === 'list'
      ? reflectionsContent(verseKey, feeds[tab].shown)
      : null,
    useSheetFront(),
  );
  // @ai-end

  return (
    <View style={styles.container}>
      {/* @ai-start */}
      <Layer hidden={screen.kind !== 'list'} styles={styles}>
        <View style={styles.listHeader}>
          <VerseBadge label={label ?? verseKey} />
          {tabbed && (
            <TabSelector
              options={TABS}
              selectedOption={tab}
              onSelect={openTab}
              getLabel={type => t(LIST_TEXTS[type].tab)}
              width={moderateScale(260)}
            />
          )}
        </View>
        <View style={styles.container}>
          {(tabbed ? TABS : TABS.slice(0, 1)).map(type => (
            <Layer key={type} hidden={type !== tab} styles={styles}>
              <FeedList
                type={type}
                feed={feeds[type]}
                inFront={screen.kind === 'list' && type === tab}
                verseKey={verseKey}
                onOpenTab={tabbed ? openTab : undefined}
                onOpenScreen={screens.open}
                canWrite={canWrite}
                styles={styles}
                theme={theme}
              />
            </Layer>
          ))}
        </View>
      </Layer>
      <ReflectionScreens
        screens={screens}
        verseKey={verseKey}
        label={label ?? verseKey}
        backLabel={t(LIST_TEXTS[tab].back)}
      />
      {/* @ai-end */}
    </View>
  );
};

// @ai-start
/**
 * Fills its parent. Hidden, it stays laid out, so a list in it keeps its
 * scroll position, but nobody sees, touches or hears it.
 */
function Layer({
  hidden,
  styles,
  children,
}: {
  hidden: boolean;
  styles: ReturnType<typeof createStyles>;
  children: React.ReactNode;
}) {
  return (
    <View
      style={[styles.layer, hidden && styles.layerHidden]}
      pointerEvents={hidden ? 'none' : 'auto'}
      accessibilityElementsHidden={hidden}
      importantForAccessibility={hidden ? 'no-hide-descendants' : 'auto'}>
      {children}
    </View>
  );
}

/** One tab's posts, or why there are none. */
function FeedList({
  type,
  feed,
  inFront,
  verseKey,
  onOpenTab,
  onOpenScreen,
  canWrite,
  styles,
  theme,
}: {
  type: CommunityReflectionType;
  feed: ReflectionFeed;
  /** Whether the reader sees this list. */
  inFront: boolean;
  verseKey: string;
  /** Absent when there is only this list. */
  onOpenTab?: (type: CommunityReflectionType) => void;
  onOpenScreen: (screen: ReflectionScreen) => void;
  canWrite: boolean;
  styles: ReturnType<typeof createStyles>;
  theme: Theme;
}) {
  const {t} = useTranslation(['sheets', 'common']);
  const texts = LIST_TEXTS[type];
  const other = type === 'reflection' ? 'lesson' : 'reflection';
  const {state, shown, retry, loadMore} = feed;
  const writeButton = canWrite && (
    <WriteButton
      onPress={() => onOpenScreen({kind: 'write'})}
      styles={styles}
    />
  );

  let content: React.ReactNode;
  if (state.kind === 'loading') {
    content = (
      <View style={styles.loadingContainer}>
        <ActivityIndicator size="small" color={theme.colors.text} />
      </View>
    );
  } else if (state.kind === 'error') {
    content = (
      <LoadFailed
        type={type}
        onRetry={state.final ? undefined : retry}
        styles={styles}
      />
    );
  } else if (shown.length === 0 && !state.more) {
    content = (
      <View style={styles.emptyContainer}>
        <Feather
          name="message-square"
          size={moderateScale(28)}
          color={Color(theme.colors.text).alpha(0.2).toString()}
        />
        <Text style={styles.emptyTitle}>{t(texts.empty)}</Text>
        {onOpenTab && (
          <SmallButton
            label={t(LIST_TEXTS[other].see)}
            onPress={() => onOpenTab(other)}
            styles={styles}
          />
        )}
        {writeButton}
      </View>
    );
  } else {
    content = (
      <>
        {shown.length > 0 && (
          <Text style={styles.sectionLabel}>
            {t(texts.count, {count: shown.length})}
          </Text>
        )}
        <View style={styles.reflectionList}>
          {shown.map(r => (
            <ReflectionRow
              key={r.id}
              verseKey={verseKey}
              reflection={r}
              inLessons={type === 'lesson'}
              inFront={inFront}
              onOpenComments={() => {
                onOpenScreen({kind: 'comments', reflection: r});
                qfReflectCommentsOpened(r);
              }}
              onReport={() => onOpenScreen({kind: 'report', reflection: r})}
            />
          ))}
          {state.next === 'loading' ? (
            <ActivityIndicator size="small" color={theme.colors.text} />
          ) : state.next === 'failed' || state.next === 'unavailable' ? (
            <LoadFailed
              type={type}
              onRetry={state.next === 'failed' ? loadMore : undefined}
              styles={styles}
              compact
            />
          ) : (
            state.more && (
              <SmallButton
                label={t('common:actions.showMore')}
                onPress={loadMore}
                styles={styles}
              />
            )
          )}
          {writeButton}
        </View>
      </>
    );
  }
  return (
    <SheetScrollView
      style={styles.scrollContent}
      contentContainerStyle={styles.scrollInner}
      showsVerticalScrollIndicator={false}>
      {content}
    </SheetScrollView>
  );
}

function SmallButton({
  label,
  onPress,
  styles,
}: {
  label: string;
  onPress: () => void;
  styles: ReturnType<typeof createStyles>;
}) {
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      hitSlop={8}
      style={({pressed}) => [
        styles.retryButton,
        pressed && styles.retryButtonPressed,
      ]}>
      <Text style={styles.retryButtonText}>{label}</Text>
    </Pressable>
  );
}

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
  type,
  onRetry,
  styles,
  compact,
}: {
  type: CommunityReflectionType;
  onRetry?: () => void;
  styles: ReturnType<typeof createStyles>;
  /** Under the posts already listed. */
  compact?: boolean;
}) {
  const {t} = useTranslation(['sheets', 'common']);
  const texts = LIST_TEXTS[type];
  return (
    <View style={[styles.errorContainer, compact && styles.errorCompact]}>
      <Text style={styles.errorText}>
        {t(onRetry ? texts.loadFailed : texts.unavailable)}
      </Text>
      {onRetry && (
        <SmallButton
          label={t('common:actions.tryAgain')}
          onPress={onRetry}
          styles={styles}
        />
      )}
    </View>
  );
}
// @ai-end

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
    },
    scrollContent: {
      flex: 1,
    },
    // @ai-start
    layer: {
      position: 'absolute',
      top: 0,
      bottom: 0,
      left: 0,
      right: 0,
    },
    layerHidden: {
      opacity: 0,
    },
    listHeader: {
      alignItems: 'center',
      paddingTop: verticalScale(16),
      paddingBottom: verticalScale(4),
    },
    scrollInner: {
      paddingTop: verticalScale(10),
      paddingBottom: verticalScale(24),
    },
    // @ai-end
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
    errorCompact: {
      paddingVertical: verticalScale(8),
    },
    errorText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      textAlign: 'center',
      lineHeight: moderateScale(19),
    },
    retryButton: {
      alignSelf: 'center',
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
    // @ai-start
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
    // @ai-end
  });
