// @ai-generated
/**
 * The actions under a QuranReflect reflection, on the inline card and in the
 * popup: like (with its count), comments (with their count) and a menu with
 * Report and "Block this user". Liking, comments and reports need Quran ID;
 * blocking works signed out too, since it only hides the author on this
 * device. Without a backend that offers them, only the counts and Block show.
 */
import React, {useCallback, useMemo} from 'react';
import {Alert, Pressable, Text, View} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import type {QfReflectSurface} from '@/services/analytics/qf/qfEventCatalog';
import {HeartIcon} from '@/components/Icons';
import {useTheme} from '@/hooks/useTheme';
import {useReflectionLike} from '@/hooks/useReflectionLike';
import {formatNumber} from '@/i18n/format';
import {canBlockAuthor} from '@/store/reflectionBlocksStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import type {CommunityReflection} from '@/types/CommunityReflection';
import {confirmBlockAuthor} from './blockAuthor';

interface ReflectionActionBarProps {
  reflection: CommunityReflection;
  onOpenComments: () => void;
  onReport: () => void;
  /** Where the bar is, for the Quran Foundation like events. */
  surface: QfReflectSurface;
  /** The inline card's smaller size. */
  compact?: boolean;
}

export const ReflectionActionBar: React.FC<ReflectionActionBarProps> = ({
  reflection,
  onOpenComments,
  onReport,
  surface,
  compact = false,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme, compact), [theme, compact]);
  const like = useReflectionLike(reflection, surface);
  const iconSize = moderateScale(compact ? 13 : 15);
  const iconColor = Color(theme.colors.text).alpha(0.7).toString();

  const author = useMemo(
    () => ({handle: reflection.author.handle, name: reflection.author.name}),
    [reflection.author.handle, reflection.author.name],
  );
  const blockable = canBlockAuthor(author);

  const openMenu = useCallback(() => {
    const buttons: Parameters<typeof Alert.alert>[2] = [];
    if (like.available) {
      buttons.push({text: t('reflectionActions.report'), onPress: onReport});
    }
    if (blockable) {
      buttons.push({
        text: t('reflectionActions.block', {name: author.name}),
        style: 'destructive',
        onPress: () => {
          confirmBlockAuthor(author).catch(() => undefined);
        },
      });
    }
    buttons.push({text: t('common:actions.cancel'), style: 'cancel'});
    Alert.alert(reflection.author.name, undefined, buttons, {
      cancelable: true,
    });
  }, [author, blockable, like.available, onReport, reflection.author.name, t]);

  const hasMenu = like.available || blockable;

  return (
    <View style={styles.row}>
      {like.available ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={t(
            like.liked ? 'reflectionActions.unlike' : 'reflectionActions.like',
          )}
          accessibilityState={{selected: like.liked}}
          accessibilityValue={{text: formatNumber(like.count)}}
          hitSlop={moderateScale(8)}
          onPress={like.toggle}
          style={({pressed}) => [styles.action, pressed && styles.pressed]}>
          <HeartIcon
            size={iconSize + 2}
            color={like.liked ? theme.colors.text : iconColor}
            filled={like.liked}
          />
          {like.count > 0 && (
            <Text style={styles.count}>{formatNumber(like.count)}</Text>
          )}
        </Pressable>
      ) : (
        reflection.likesCount > 0 && (
          <View style={styles.action}>
            <HeartIcon size={iconSize + 2} color={iconColor} />
            <Text style={styles.count}>
              {formatNumber(reflection.likesCount)}
            </Text>
          </View>
        )
      )}
      {like.available ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={t('reflectionActions.comments')}
          accessibilityValue={{text: formatNumber(reflection.commentsCount)}}
          hitSlop={moderateScale(8)}
          onPress={onOpenComments}
          style={({pressed}) => [styles.action, pressed && styles.pressed]}>
          <Feather name="message-circle" size={iconSize} color={iconColor} />
          {reflection.commentsCount > 0 && (
            <Text style={styles.count}>
              {formatNumber(reflection.commentsCount)}
            </Text>
          )}
        </Pressable>
      ) : (
        reflection.commentsCount > 0 && (
          <View style={styles.action}>
            <Feather name="message-circle" size={iconSize} color={iconColor} />
            <Text style={styles.count}>
              {formatNumber(reflection.commentsCount)}
            </Text>
          </View>
        )
      )}
      {hasMenu && (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={t('reflectionActions.more')}
          hitSlop={moderateScale(8)}
          onPress={openMenu}
          style={({pressed}) => [styles.action, pressed && styles.pressed]}>
          <Feather name="more-horizontal" size={iconSize} color={iconColor} />
        </Pressable>
      )}
    </View>
  );
};

const createStyles = (theme: Theme, compact: boolean) =>
  ScaledSheet.create({
    row: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(compact ? 14 : 18),
    },
    action: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(4),
      paddingVertical: moderateScale(2),
    },
    pressed: {
      opacity: 0.6,
    },
    count: {
      fontSize: moderateScale(compact ? 11 : 11.5),
      fontFamily: 'Manrope-Medium',
      color: theme.colors.textSecondary,
    },
  });
