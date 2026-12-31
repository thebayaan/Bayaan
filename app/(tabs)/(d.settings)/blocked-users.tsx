// @ai-generated
/**
 * Settings → Blocked users: the QuranReflect authors the reader blocked.
 * Blocking hides an author's reflections and comments; unblocking shows them
 * again. The list is the signed-in account's, or this device's own while
 * signed out (see reflectionBlocksStore).
 */
import React, {useCallback, useMemo} from 'react';
import {Pressable, ScrollView, Text, View} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {useTheme} from '@/hooks/useTheme';
import {
  useReflectionBlocksStore,
  type BlockedAuthor,
} from '@/store/reflectionBlocksStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {showToast} from '@/utils/toastUtils';

export default function BlockedUsersScreen() {
  const {theme} = useTheme();
  const {t} = useTranslation('settings');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const blocked = useReflectionBlocksStore(state => state.blocked);
  const signedIn = useReflectionBlocksStore(state => state.owner !== null);
  const unblock = useReflectionBlocksStore(state => state.unblock);
  const sorted = useMemo(
    () => [...blocked].sort((a, b) => b.blockedAt - a.blockedAt),
    [blocked],
  );

  const nameOf = useCallback(
    (author: BlockedAuthor) =>
      author.name.trim() || author.handle || t('blockedUsers.unnamed'),
    [t],
  );
  const handleUnblock = useCallback(
    (author: BlockedAuthor) => {
      unblock(author);
      showToast(t('blockedUsers.unblocked', {name: nameOf(author)}));
    },
    [nameOf, t, unblock],
  );

  return (
    <View style={styles.container}>
      <ScrollView
        style={styles.content}
        contentContainerStyle={styles.scrollContent}
        contentInsetAdjustmentBehavior="automatic"
        showsVerticalScrollIndicator={false}>
        <Text style={styles.introText}>
          {t(signedIn ? 'blockedUsers.intro' : 'blockedUsers.introSignedOut')}
        </Text>
        {sorted.length === 0 ? (
          <Text style={styles.emptyText}>{t('blockedUsers.empty')}</Text>
        ) : (
          <View style={styles.card}>
            {sorted.map((author, index) => (
              <React.Fragment
                key={`${author.key ?? ''}|${author.handle}|${
                  author.blockedAt
                }`}>
                {index > 0 && <View style={styles.divider} />}
                <View style={styles.row}>
                  <View style={styles.rowContent}>
                    <Text style={styles.name} numberOfLines={1}>
                      {nameOf(author)}
                    </Text>
                    {author.handle && author.name.trim() ? (
                      <Text style={styles.handle} numberOfLines={1}>
                        @{author.handle}
                      </Text>
                    ) : null}
                  </View>
                  <Pressable
                    accessibilityRole="button"
                    accessibilityLabel={t('blockedUsers.unblockLabel', {
                      name: nameOf(author),
                    })}
                    hitSlop={moderateScale(8)}
                    onPress={() => handleUnblock(author)}
                    style={({pressed}) => [
                      styles.unblockButton,
                      pressed && styles.pressed,
                    ]}>
                    <Text style={styles.unblockText}>
                      {t('blockedUsers.unblock')}
                    </Text>
                  </Pressable>
                </View>
              </React.Fragment>
            ))}
          </View>
        )}
      </ScrollView>
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    container: {
      flex: 1,
      backgroundColor: theme.colors.background,
    },
    content: {
      flex: 1,
    },
    scrollContent: {
      paddingHorizontal: moderateScale(20),
      paddingVertical: moderateScale(20),
      paddingBottom: moderateScale(160),
    },
    introText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      lineHeight: moderateScale(20),
      marginBottom: moderateScale(20),
      textAlign: 'center',
    },
    emptyText: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
      textAlign: 'center',
      marginTop: moderateScale(20),
    },
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(14),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      overflow: 'hidden',
    },
    divider: {
      height: 1,
      backgroundColor: Color(theme.colors.text).alpha(0.06).toString(),
      marginHorizontal: moderateScale(16),
    },
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      paddingVertical: moderateScale(12),
      paddingHorizontal: moderateScale(16),
      gap: moderateScale(12),
    },
    rowContent: {
      flex: 1,
    },
    name: {
      fontSize: moderateScale(14),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    handle: {
      fontSize: moderateScale(12),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
      marginTop: moderateScale(2),
    },
    unblockButton: {
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(6),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    unblockText: {
      fontSize: moderateScale(13),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
    pressed: {
      opacity: 0.7,
    },
  });
