// @ai-generated
/**
 * A QuranReflect reflection's comments, or its report form, opened from the
 * inline card under an ayah; or one of the reader's own reflections to
 * edit, opened from Settings → My reflections. The popup in
 * VerseActionsSheet shows its views inside itself instead.
 *
 * Android's back steps out of a comment's report form first. Closing the
 * sheet (back, a swipe or a backdrop tap) asks first when it would throw
 * away a draft, a comment that may already be posted included.
 */
import React, {useCallback, useMemo, useRef} from 'react';
import {Text, View} from 'react-native';
import {SheetManager, type SheetProps} from 'react-native-actions-sheet';
import Color from 'color';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {EditReflectionForm} from '@/components/reflections/EditReflectionForm';
import {ReflectionComments} from '@/components/reflections/ReflectionComments';
import {ReflectionReportForm} from '@/components/reflections/ReflectionReportForm';
import {confirmDiscardDraft} from '@/components/reflections/draftGuards';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {SheetScrollView} from './SheetGestures';
import {
  SHEET_CLOSE,
  SheetBackContext,
  useSheetBackStack,
  type SheetCloseRequest,
} from './sheetBack';

export const ReflectionSheet = (props: SheetProps<'reflection'>) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const payload = props.payload;
  const close = useCallback(() => {
    SheetManager.hide(props.sheetId).catch(() => undefined);
  }, [props.sheetId]);
  const back = useSheetBackStack();
  const dirty = useRef(false);
  const setDirty = useCallback((value: boolean) => {
    dirty.current = value;
  }, []);
  // The library can call an older onRequestClose: this one reads refs only.
  const closeRef = useRef(close);
  closeRef.current = close;
  const handleRequestClose = useCallback(
    (type: SheetCloseRequest) => {
      if (type === SHEET_CLOSE.BACK_PRESS && back.handle()) return false;
      if (!dirty.current) return true;
      confirmDiscardDraft(() => closeRef.current());
      return false;
    },
    [back],
  );

  return (
    <ActionSheet
      id={props.sheetId}
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      gestureEnabled={true}
      onRequestClose={handleRequestClose}>
      {payload ? (
        <SheetScrollView
          style={styles.container}
          contentContainerStyle={styles.content}
          keyboardShouldPersistTaps="handled"
          showsVerticalScrollIndicator={false}>
          {payload.mode === 'edit' ? (
            <EditReflectionForm
              key={payload.reflection.id}
              reflection={payload.reflection}
              surface="reflections_mine"
              onSaved={payload.onSaved}
              onDone={close}
              onDirtyChange={setDirty}
            />
          ) : payload.mode === 'report' ? (
            <ReflectionReportForm
              key={payload.reflection.id}
              postId={payload.reflection.id}
              onDone={close}
              onDirtyChange={setDirty}
            />
          ) : (
            <>
              <View style={styles.excerpt}>
                <Text style={styles.author} numberOfLines={1}>
                  {payload.reflection.author.name}
                </Text>
                <Text style={styles.body} numberOfLines={4}>
                  {payload.reflection.body}
                </Text>
              </View>
              <SheetBackContext.Provider value={back}>
                <ReflectionComments
                  key={payload.reflection.id}
                  postId={payload.reflection.id}
                  onDirtyChange={setDirty}
                />
              </SheetBackContext.Provider>
            </>
          )}
        </SheetScrollView>
      ) : null}
    </ActionSheet>
  );
};

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    sheetContainer: {
      backgroundColor: theme.colors.background,
      borderTopLeftRadius: moderateScale(20),
      borderTopRightRadius: moderateScale(20),
      paddingTop: moderateScale(8),
    },
    indicator: {
      backgroundColor: Color(theme.colors.text).alpha(0.3).toString(),
      width: moderateScale(40),
      height: 2.5,
    },
    container: {
      padding: moderateScale(16),
    },
    content: {
      gap: verticalScale(14),
      paddingBottom: moderateScale(40),
    },
    excerpt: {
      gap: verticalScale(4),
    },
    author: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.textSecondary,
    },
    body: {
      fontSize: moderateScale(13.5),
      lineHeight: moderateScale(20),
      fontFamily: 'Manrope-Regular',
      color: Color(theme.colors.text).alpha(0.85).toString(),
    },
  });
