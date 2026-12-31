import React from 'react';
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  Text,
  View,
  type StyleProp,
  type ViewStyle,
} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {moderateScale} from '@/utils/scale';
import {useTheme} from '@/hooks/useTheme';
import {formatNumber, localizeDigits} from '@/i18n/format';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useRecitationTrackingStore} from '@/store/recitationTrackingStore';
import {useRecitationModelUpdateStore} from '@/store/recitationModelUpdateStore';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';

interface RecitationModelUpdateBannerProps {
  style?: StyleProp<ViewStyle>;
}

/**
 * Non-intrusive dismissible pill shown in the Mushaf only when a newer
 * cloud-compatible recitation model is available for a user who already has a
 * model installed. Never blocks the mic or interrupts an active take.
 */
export const RecitationModelUpdateBanner: React.FC<
  RecitationModelUpdateBannerProps
> = ({style}) => {
  const {theme} = useTheme();
  const {t} = useTranslation('reader');
  const enabled = useMushafSettingsStore(
    s =>
      RECITATION_AVAILABLE &&
      s.rewayah === 'hafs' &&
      s.recitationEngine === 'v1',
  );
  const trackingStatus = useRecitationTrackingStore(s => s.status);
  const availableUpdate = useRecitationModelUpdateStore(s => s.availableUpdate);
  const dismissedVersion = useRecitationModelUpdateStore(
    s => s.dismissedUpdateVersion,
  );
  const updateStatus = useRecitationModelUpdateStore(s => s.updateStatus);
  const updateProgress = useRecitationModelUpdateStore(s => s.updateProgress);
  const applyUpdate = useRecitationModelUpdateStore(s => s.applyUpdate);
  const dismissUpdate = useRecitationModelUpdateStore(s => s.dismissUpdate);

  const isUpdating =
    updateStatus === 'downloading' ||
    updateStatus === 'verifying' ||
    updateStatus === 'applying';

  if (!enabled || trackingStatus !== 'off' || !availableUpdate) {
    return null;
  }
  if (!isUpdating && dismissedVersion === availableUpdate.targetVersion) {
    return null;
  }

  const size = formatNumber(availableUpdate.downloadMb);
  const statusLabel =
    updateStatus === 'downloading'
      ? t('recitation.modelUpdatingPercent', {
          percent: localizeDigits(Math.round(updateProgress * 100)),
        })
      : updateStatus === 'verifying'
        ? t('recitation.modelVerifying')
        : updateStatus === 'applying'
          ? t('recitation.modelApplying')
          : t('recitation.modelUpdateBanner', {
              version: availableUpdate.targetVersion,
              size,
            });

  return (
    <View
      style={[
        styles.container,
        {
          backgroundColor: theme.colors.card,
          borderColor: Color(theme.colors.text).alpha(0.12).toString(),
        },
        style,
      ]}>
      {isUpdating && (
        <ActivityIndicator size="small" color={theme.colors.text} />
      )}
      <Text
        style={[styles.label, {color: theme.colors.text}]}
        numberOfLines={1}>
        {statusLabel}
      </Text>
      {!isUpdating && (
        <View style={styles.actions}>
          <Pressable
            onPress={() => void dismissUpdate()}
            hitSlop={8}
            accessibilityRole="button">
            <Text
              style={[styles.laterText, {color: theme.colors.textSecondary}]}>
              {t('recitation.modelUpdateLater')}
            </Text>
          </Pressable>
          <Pressable
            style={[
              styles.updateButton,
              {backgroundColor: theme.colors.text},
            ]}
            onPress={() => void applyUpdate()}
            hitSlop={6}
            accessibilityRole="button">
            <Text
              style={[
                styles.updateButtonText,
                {color: theme.colors.background},
              ]}>
              {t('recitation.modelUpdateNow')}
            </Text>
          </Pressable>
        </View>
      )}
    </View>
  );
};

const styles = StyleSheet.create({
  container: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(10),
    paddingHorizontal: moderateScale(14),
    paddingVertical: moderateScale(9),
    borderRadius: moderateScale(14),
    borderWidth: StyleSheet.hairlineWidth,
    shadowColor: '#000',
    shadowOffset: {width: 0, height: 2},
    shadowOpacity: 0.08,
    shadowRadius: 8,
    elevation: 3,
  },
  label: {
    flex: 1,
    fontSize: moderateScale(12.5),
    fontFamily: 'Manrope-Medium',
  },
  actions: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: moderateScale(10),
  },
  laterText: {
    fontSize: moderateScale(12.5),
    fontFamily: 'Manrope-Medium',
  },
  updateButton: {
    paddingHorizontal: moderateScale(10),
    paddingVertical: moderateScale(5),
    borderRadius: moderateScale(8),
  },
  updateButtonText: {
    fontSize: moderateScale(12),
    fontFamily: 'Manrope-SemiBold',
  },
});
