// @ai-generated
/**
 * The actions under a QuranReflect reflection, on the inline card and in the
 * popup: like (with its count), comments (with their count) and a menu with
 * Report and "Block this user", neither of which the reader's own
 * reflection offers (Block waits until own-ness is known). Liking,
 * comments and reports need Quran ID; blocking works signed out too,
 * since it only hides the author on this device. Without a backend that
 * offers them, only the counts and Block show. While the session is still
 * being restored, like and comments wait.
 *
 * Inside a verse row, which VoiceOver reads as one element, the bar also
 * offers its buttons as actions of the row (`rowActionsVerseKey`).
 */
import React, {useCallback, useContext, useEffect, useMemo} from 'react';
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
import {useIsOwnReflection} from '@/services/reflections/ownAuthor';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import type {CommunityReflection} from '@/types/CommunityReflection';
import {ReflectionLinkContext} from '@/components/mushaf/reflectionLinkAction';
import {confirmBlockAuthor} from './blockAuthor';

interface ReflectionActionBarProps {
  reflection: CommunityReflection;
  onOpenComments: () => void;
  onReport: () => void;
  /** Where the bar is, for the Quran Foundation like events. */
  surface: QfReflectSurface;
  /** The inline card's smaller size. */
  compact?: boolean;
  /**
   * The ayah of the verse row the bar sits in: its buttons are also
   * offered as actions of that row, for screen readers.
   */
  rowActionsVerseKey?: string;
  /** False while the bar is kept behind another list or screen. */
  inFront?: boolean;
}

export const ReflectionActionBar: React.FC<ReflectionActionBarProps> = ({
  reflection,
  onOpenComments,
  onReport,
  surface,
  compact = false,
  rowActionsVerseKey,
  inFront = true,
}) => {
  const {theme} = useTheme();
  const {t} = useTranslation(['sheets', 'common']);
  const styles = useMemo(() => createStyles(theme, compact), [theme, compact]);
  const like = useReflectionLike(reflection, surface, inFront);
  const iconSize = moderateScale(compact ? 13 : 15);
  const iconColor = Color(theme.colors.text).alpha(0.7).toString();

  const author = useMemo(
    () => ({
      ...(reflection.author.key ? {key: reflection.author.key} : {}),
      handle: reflection.author.handle,
      name: reflection.author.name,
    }),
    [reflection.author.key, reflection.author.handle, reflection.author.name],
  );
  // QuranReflect refuses a report on one's own reflection. While own-ness
  // is unknown (null), Block waits: blocking oneself would hide one's own
  // reflections.
  const own = useIsOwnReflection(author);
  const blockable = own === false && canBlockAuthor(author);
  const reportable = like.available && own !== true;

  const openMenu = useCallback(() => {
    const buttons: Parameters<typeof Alert.alert>[2] = [];
    if (reportable) {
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
  }, [author, blockable, reportable, onReport, reflection.author.name, t]);

  const hasMenu = reportable || blockable;
  const waiting = like.pending;

  // The verse row is one element to VoiceOver: it offers these buttons.
  const registerAction = useContext(ReflectionLinkContext);
  const likeLabel = t(
    like.liked ? 'reflectionActions.unlike' : 'reflectionActions.like',
  );
  const commentsLabel = t('reflectionActions.comments');
  const moreLabel = t('reflectionActions.more');
  useEffect(() => {
    if (!registerAction || !rowActionsVerseKey) return undefined;
    const verseKey = rowActionsVerseKey;
    const taken: Array<() => void> = [];
    if (like.available && !waiting) {
      taken.push(
        registerAction({
          verseKey,
          kind: 'like',
          label: likeLabel,
          open: like.toggle,
        }),
        registerAction({
          verseKey,
          kind: 'comments',
          label: commentsLabel,
          open: onOpenComments,
        }),
      );
    }
    if (hasMenu) {
      taken.push(
        registerAction({
          verseKey,
          kind: 'more',
          label: moreLabel,
          open: openMenu,
        }),
      );
    }
    return () => taken.forEach(takeBack => takeBack());
  }, [
    registerAction,
    rowActionsVerseKey,
    like.available,
    like.toggle,
    waiting,
    likeLabel,
    commentsLabel,
    moreLabel,
    onOpenComments,
    hasMenu,
    openMenu,
  ]);

  return (
    <View style={styles.row}>
      {like.available ? (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={likeLabel}
          accessibilityState={{selected: like.liked, disabled: waiting}}
          accessibilityValue={{text: formatNumber(like.count)}}
          hitSlop={moderateScale(8)}
          disabled={waiting}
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
          accessibilityLabel={commentsLabel}
          accessibilityState={{disabled: waiting}}
          accessibilityValue={{text: formatNumber(reflection.commentsCount)}}
          hitSlop={moderateScale(8)}
          disabled={waiting}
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
          accessibilityLabel={moreLabel}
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
