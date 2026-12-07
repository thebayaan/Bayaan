// @ai-generated
import React from 'react';
import {ActivityIndicator, Pressable, Text, View} from 'react-native';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
import {Feather} from '@expo/vector-icons';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {surahName} from '@/components/hifz/labels';
import {useTheme} from '@/hooks/useTheme';
import {localizeDigits} from '@/i18n/format';
import {
  useQuickIdentifyStore,
  type QuickIdentifyCard as Card,
} from '@/store/quickIdentifyStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';

// The flow pulls in the recognition engine, so it loads on first tap, not
// with the root layout.
function quickIdentify(): typeof import('@/services/recitation/identify/quickIdentify') {
  return require('@/services/recitation/identify/quickIdentify');
}

const FAILED_KEYS = {
  notFound: 'whichAyah.notFound',
  stopped: 'whichAyah.stopped',
  permission: 'whichAyah.errors.permission',
  download: 'whichAyah.errors.download',
  mic: 'whichAyah.errors.mic',
  interrupted: 'whichAyah.errors.interrupted',
  other: 'whichAyah.errors.other',
} as const;

/**
 * The card at the top of the screen for a quick "Which ayah?": listening,
 * then the ayah found while the Mushaf opens it. Mounted once at the root.
 */
export function QuickIdentifyCard(): React.JSX.Element | null {
  const card = useQuickIdentifyStore();
  return card.phase === 'off' ? null : <ShownCard card={card} />;
}

function ShownCard({
  card,
}: {
  card: Exclude<Card, {phase: 'off'}>;
}): React.JSX.Element {
  const {theme} = useTheme();
  const insets = useSafeAreaInsets();
  const {t} = useTranslation(['sheets', 'common']);

  const tint = Color(theme.colors.text).alpha(0.08).toString();
  let title: string;
  let detail: string | null = null;
  switch (card.phase) {
    case 'listening':
      title =
        card.downloading !== null
          ? t('whichAyah.downloading', {
              percent: localizeDigits(Math.round(card.downloading * 100)),
            })
          : t('whichAyah.listening');
      detail = t('whichAyah.listeningHint');
      break;
    case 'found':
      title = t('whichAyah.ayahHeading', {
        surah: surahName(card.ayah.surah),
        ayah: localizeDigits(card.ayah.ayah),
      });
      detail =
        card.twins > 0
          ? t('whichAyah.quick.twins', {n: localizeDigits(card.twins)})
          : t('whichAyah.quick.opening');
      break;
    case 'failed':
      title = t(FAILED_KEYS[card.reason]);
      detail = card.reason === 'notFound' ? t('whichAyah.notFoundHint') : null;
      break;
  }

  return (
    <View
      pointerEvents="box-none"
      style={[styles.wrap, {top: insets.top + moderateScale(6)}]}>
      <View
        accessibilityLiveRegion="polite"
        style={[
          styles.card,
          {backgroundColor: theme.colors.background, borderColor: tint},
        ]}>
        <View style={styles.icon}>
          {card.phase === 'listening' ? (
            <ActivityIndicator color={theme.colors.text} />
          ) : (
            <Feather
              name={card.phase === 'found' ? 'book-open' : 'mic-off'}
              size={moderateScale(20)}
              color={theme.colors.text}
            />
          )}
        </View>
        <View style={styles.texts}>
          <Text style={[styles.title, {color: theme.colors.text}]}>
            {title}
          </Text>
          {detail ? (
            <Text style={[styles.detail, {color: theme.colors.textSecondary}]}>
              {detail}
            </Text>
          ) : null}
        </View>
        {card.phase === 'failed' ? (
          <Pressable
            onPress={() => void quickIdentify().retryQuickIdentify()}
            accessibilityRole="button"
            hitSlop={8}>
            <Text style={[styles.action, {color: theme.colors.text}]}>
              {t('common:actions.tryAgain')}
            </Text>
          </Pressable>
        ) : null}
        {card.phase !== 'found' ? (
          <Pressable
            onPress={() => quickIdentify().cancelQuickIdentify()}
            accessibilityRole="button"
            accessibilityLabel={t('common:actions.close')}
            hitSlop={8}>
            <Feather
              name="x"
              size={moderateScale(18)}
              color={theme.colors.textSecondary}
            />
          </Pressable>
        ) : null}
      </View>
    </View>
  );
}

const styles = ScaledSheet.create({
  wrap: {
    position: 'absolute',
    left: moderateScale(12),
    right: moderateScale(12),
    zIndex: 1000,
    elevation: 12,
  },
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(12),
    padding: moderateScale(14),
    borderRadius: moderateScale(18),
    borderWidth: 1,
    shadowColor: '#000',
    shadowOpacity: 0.15,
    shadowRadius: 12,
    shadowOffset: {width: 0, height: 4},
  },
  icon: {
    width: moderateScale(28),
    alignItems: 'center',
  },
  texts: {
    flex: 1,
    gap: moderateScale(2),
  },
  title: {
    fontSize: moderateScale(15),
    fontFamily: 'Manrope-SemiBold',
  },
  detail: {
    fontSize: moderateScale(13),
    fontFamily: 'Manrope-Regular',
  },
  action: {
    fontSize: moderateScale(14),
    fontFamily: 'Manrope-SemiBold',
  },
});
