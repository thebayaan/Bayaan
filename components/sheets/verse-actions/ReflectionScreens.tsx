// @ai-generated
/**
 * What takes the place of the lists in the Community Reflections popup: one
 * post's comments, its report form, or the form to write a reflection. The
 * hook says which one is open and how the reader leaves it; the component
 * shows it.
 */
import React, {useCallback, useMemo, useRef, useState} from 'react';
import {View, Text, Pressable} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {confirmDiscardDraft} from '@/components/reflections/draftGuards';
import {ReflectionComments} from '@/components/reflections/ReflectionComments';
import {ReflectionReportForm} from '@/components/reflections/ReflectionReportForm';
import {discardReflectionDraft} from '@/components/reflections/useReflectionDraft';
import {WriteReflectionForm} from '@/components/reflections/WriteReflectionForm';
import {useTheme} from '@/hooks/useTheme';
import type {CommunityReflection} from '@/types/CommunityReflection';
import {flipX} from '@/utils/rtl';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {
  useSheetBack,
  useSheetBackPress,
  useSheetDraftGuard,
} from '../sheetBack';
import {ReflectionRow} from './ReflectionRow';
import {SheetScrollView} from './sheetGestures';

/** What the popup shows: the list, or one post's comments or report form,
 *  or the form to write a reflection on this ayah. */
export type ReflectionScreen =
  | {kind: 'list'}
  | {kind: 'comments'; reflection: CommunityReflection}
  | {kind: 'report'; reflection: CommunityReflection}
  | {kind: 'write'};

interface ReflectionScreensState {
  screen: ReflectionScreen;
  open: (screen: ReflectionScreen) => void;
  backToList: () => void;
  /** Back, from the row on top: a form in the screen goes first. */
  pressBack: () => void;
  /** Whether the open form or comments hold text the reader wrote. */
  setDirty: (dirty: boolean) => void;
}

export function useReflectionScreens(verseKey: string): ReflectionScreensState {
  const [screen, setScreen] = useState<ReflectionScreen>({kind: 'list'});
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
  return {screen, open: setScreen, backToList, pressBack, setDirty};
}

/** The verse the popup is about. */
export function VerseBadge({
  label,
}: {
  /** The rewayah's own label when given. */
  label: string;
}) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  return (
    <View style={styles.verseBadge}>
      <Text style={styles.verseBadgeText}>{label}</Text>
    </View>
  );
}

interface ReflectionScreensProps {
  screens: ReflectionScreensState;
  verseKey: string;
  /** The verse as the reader sees it named. */
  label: string;
  /** Names the list Back returns to. */
  backLabel: string;
}

/** The open screen; nothing while the lists show. */
export function ReflectionScreens({
  screens: {screen, backToList, pressBack, setDirty},
  verseKey,
  label,
  backLabel,
}: ReflectionScreensProps) {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  if (screen.kind === 'list') return null;
  return (
    <SheetScrollView
      style={styles.scrollContent}
      contentContainerStyle={styles.screenInner}
      keyboardShouldPersistTaps="handled" // comment and write forms
      showsVerticalScrollIndicator={false}>
      <Pressable
        accessibilityRole="button"
        onPress={pressBack}
        hitSlop={moderateScale(8)}
        style={({pressed}) => [styles.backRow, pressed && styles.pressed]}>
        <Feather
          name="chevron-left"
          size={moderateScale(16)}
          color={theme.colors.textSecondary}
          style={flipX}
        />
        <Text style={styles.backText}>{backLabel}</Text>
      </Pressable>
      <VerseBadge label={label} />
      <View style={styles.content}>
        {screen.kind === 'comments' ? (
          <>
            <ReflectionRow verseKey={verseKey} reflection={screen.reflection} />
            <ReflectionComments
              postId={screen.reflection.id}
              onDirtyChange={setDirty}
            />
          </>
        ) : screen.kind === 'report' ? (
          <ReflectionReportForm
            postId={screen.reflection.id}
            onDone={backToList}
            onDirtyChange={setDirty}
          />
        ) : (
          <WriteReflectionForm
            verseKey={verseKey}
            label={label}
            surface="reflection_community"
            onDone={backToList}
            onDirtyChange={setDirty}
          />
        )}
      </View>
    </SheetScrollView>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    scrollContent: {
      flex: 1,
    },
    content: {
      gap: moderateScale(8),
      paddingHorizontal: moderateScale(16),
    },
    screenInner: {
      paddingTop: verticalScale(16),
      paddingBottom: verticalScale(24),
    },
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
    pressed: {
      opacity: 0.7,
    },
  });
