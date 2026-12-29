// @ai-generated
/**
 * A QuranReflect reflection's comments, or its report form, opened from the
 * inline card under an ayah. The popup in VerseActionsSheet shows the same
 * views inside itself instead.
 */
import React, {useCallback, useMemo} from 'react';
import {Text, View} from 'react-native';
import {SheetManager, type SheetProps} from 'react-native-actions-sheet';
import Color from 'color';
import ActionSheet from '@/components/sheets/AdaptiveActionSheet';
import {ReflectionComments} from '@/components/reflections/ReflectionComments';
import {ReflectionReportForm} from '@/components/reflections/ReflectionReportForm';
import {useTheme} from '@/hooks/useTheme';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {SheetScrollView} from './SheetGestures';

export const ReflectionSheet = (props: SheetProps<'reflection'>) => {
  const {theme} = useTheme();
  const styles = useMemo(() => createStyles(theme), [theme]);
  const reflection = props.payload?.reflection;
  const mode = props.payload?.mode ?? 'comments';
  const close = useCallback(() => {
    SheetManager.hide(props.sheetId).catch(() => undefined);
  }, [props.sheetId]);

  return (
    <ActionSheet
      id={props.sheetId}
      containerStyle={styles.sheetContainer}
      indicatorStyle={styles.indicator}
      gestureEnabled={true}>
      {reflection ? (
        <SheetScrollView
          style={styles.container}
          contentContainerStyle={styles.content}
          keyboardShouldPersistTaps="handled"
          showsVerticalScrollIndicator={false}>
          {mode === 'report' ? (
            <ReflectionReportForm postId={reflection.id} onDone={close} />
          ) : (
            <>
              <View style={styles.excerpt}>
                <Text style={styles.author} numberOfLines={1}>
                  {reflection.author.name}
                </Text>
                <Text style={styles.body} numberOfLines={4}>
                  {reflection.body}
                </Text>
              </View>
              <ReflectionComments postId={reflection.id} />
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
