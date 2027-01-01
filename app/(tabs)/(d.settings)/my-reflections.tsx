// @ai-generated
/**
 * Settings → My reflections: what the reader wrote on QuranReflect, newest
 * first, the ones under review included, to edit or delete. The edit form
 * opens in a sheet over the list (ReflectionSheet).
 */
import React, {useCallback, useMemo} from 'react';
import {ActivityIndicator, Pressable, Text, View} from 'react-native';
import {FlashList, type ListRenderItemInfo} from '@shopify/flash-list';
import {SheetManager} from 'react-native-actions-sheet';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {MyReflectionCard} from '@/components/reflections/MyReflectionCard';
import {ReflectionSignInCard} from '@/components/reflections/ReflectionSignInCard';
import {confirmDelete} from '@/components/reflections/confirmDelete';
import {forgetPostedReflection} from '@/components/reflections/useReflectionDraft';
import {useBottomInset} from '@/hooks/useBottomInset';
import {useMyReflections} from '@/hooks/useMyReflections';
import {useTheme} from '@/hooks/useTheme';
import {qfReflectEditClicked} from '@/services/analytics/qf/qfReflectEvents';
import {
  reflectionInteractions,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import {ScaledSheet, moderateScale, verticalScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

/** This text is no longer posted there: writing it again posts it anew. */
function forgetPosted(
  reflection: MyReflection,
  accountId?: string | null,
): void {
  for (const {surah, from} of reflection.ranges) {
    forgetPostedReflection(`${surah}:${from}`, reflection, accountId);
  }
}

export default function MyReflectionsScreen() {
  const {theme} = useTheme();
  const {t} = useTranslation(['settings', 'common']);
  const styles = useMemo(() => createStyles(theme), [theme]);
  const bottomInset = useBottomInset();
  const {
    state,
    hasMore,
    refreshing,
    loadingMore,
    reload,
    refresh,
    loadMore,
    showSaved,
    showDeleted,
  } = useMyReflections();

  const edit = useCallback(
    (reflection: MyReflection) => {
      qfReflectEditClicked(reflection.id, 'reflections_mine');
      SheetManager.show('reflection', {
        payload: {
          mode: 'edit',
          reflection,
          onSaved: saved => {
            forgetPosted(reflection);
            showSaved(saved);
          },
        },
      });
    },
    [showSaved],
  );

  const remove = useCallback(
    (reflection: MyReflection) =>
      confirmDelete({
        title: t('myReflections.deleteTitle'),
        message: t('myReflections.deleteMessage'),
        failedTitle: t('myReflections.deleteFailed'),
        send: () => reflectionInteractions.deleteReflection(reflection.id),
        onDeleted: accountId => {
          forgetPosted(reflection, accountId);
          showDeleted(reflection.id);
        },
      }),
    [showDeleted, t],
  );

  const renderItem = useCallback(
    ({item}: ListRenderItemInfo<MyReflection>) => (
      <MyReflectionCard reflection={item} onEdit={edit} onDelete={remove} />
    ),
    [edit, remove],
  );

  let placeholder: React.ReactElement | null = null;
  if (state.kind === 'loading') {
    placeholder = <ActivityIndicator size="small" color={theme.colors.text} />;
  } else if (state.kind === 'signIn') {
    placeholder = (
      <ReflectionSignInCard
        reason={state.reason}
        messages={{
          signed_out: t('myReflections.signIn'),
          scope_required: t('myReflections.signInAgain'),
        }}
        onSignedIn={reload}
      />
    );
  } else if (state.kind === 'error') {
    placeholder = (
      <View style={styles.centered}>
        <Text style={styles.muted}>{t('myReflections.loadFailed')}</Text>
        <Pressable
          accessibilityRole="button"
          onPress={reload}
          hitSlop={moderateScale(8)}
          style={({pressed}) => [styles.button, pressed && styles.pressed]}>
          <Text style={styles.buttonText}>{t('common:actions.tryAgain')}</Text>
        </Pressable>
      </View>
    );
  } else if (!hasMore) {
    // A page can come back without any while later pages have some.
    placeholder = <Text style={styles.muted}>{t('myReflections.empty')}</Text>;
  }

  return (
    <View style={styles.container}>
      <FlashList
        data={state.kind === 'ready' ? state.reflections : []}
        keyExtractor={item => item.id}
        renderItem={renderItem}
        contentInsetAdjustmentBehavior="automatic"
        contentContainerStyle={{
          paddingHorizontal: moderateScale(16),
          paddingTop: moderateScale(16),
          paddingBottom: bottomInset + moderateScale(16),
        }}
        showsVerticalScrollIndicator={false}
        refreshing={refreshing}
        onRefresh={state.kind === 'ready' ? refresh : reload}
        ListEmptyComponent={placeholder}
        ListFooterComponent={
          hasMore ? (
            <Pressable
              accessibilityRole="button"
              onPress={loadMore}
              disabled={loadingMore || refreshing}
              hitSlop={moderateScale(8)}
              style={({pressed}) => [styles.button, pressed && styles.pressed]}>
              {loadingMore ? (
                <ActivityIndicator size="small" color={theme.colors.text} />
              ) : (
                <Text style={styles.buttonText}>
                  {t('common:actions.showMore')}
                </Text>
              )}
            </Pressable>
          ) : null
        }
      />
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
      backgroundColor: theme.colors.background,
    },
    centered: {
      alignItems: 'center',
      gap: verticalScale(10),
    },
    muted: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
    },
    button: {
      alignSelf: 'center',
      paddingHorizontal: moderateScale(14),
      paddingVertical: verticalScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    buttonText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    pressed: {
      opacity: 0.7,
    },
  });
