// @ai-generated
import React, {useEffect, useMemo, useState} from 'react';
import {
  ActivityIndicator,
  Alert,
  Pressable,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {NativeSwitch} from '@/components/native/NativeSwitch';
import {recitationDownloadMb} from '@/constants/recitation';
import {useTheme} from '@/hooks/useTheme';
import {formatNumber, localizeDigits} from '@/i18n/format';
import {RECITATION_AVAILABLE} from '@/services/recitation/recitationAvailability';
import {localizedReleaseNote} from '@/services/recitation/v1/compatibility';
import {useMushafSettingsStore} from '@/store/mushafSettingsStore';
import {useRecitationModelUpdateStore} from '@/store/recitationModelUpdateStore';
import {
  isTakeActive,
  useRecitationTrackingStore,
} from '@/store/recitationTrackingStore';
import {moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';
import {FoldHeader, Separator, SwitchRow} from './OptionRows';
import {Collapsible} from './motion';
import {ROW_INSET, textAlpha, useOptionStyles} from './optionStyles';

function BadgeSwitchRow({
  title,
  badge,
  subtitle,
  value,
  onValueChange,
  testID,
}: {
  title: string;
  badge: string;
  subtitle: string;
  value: boolean;
  onValueChange: (next: boolean) => void;
  testID?: string;
}): React.JSX.Element {
  const styles = useOptionStyles();
  const {theme} = useTheme();
  const local = useMemo(() => createStyles(theme), [theme]);

  return (
    <View style={styles.row}>
      <View style={styles.texts}>
        <View style={local.badgeTitleRow}>
          <Text style={styles.title}>{title}</Text>
          <View style={local.badge}>
            <Text style={local.badgeText}>{badge}</Text>
          </View>
        </View>
        <Text style={styles.subtitle}>{subtitle}</Text>
      </View>
      <NativeSwitch
        value={value}
        onValueChange={onValueChange}
        accessibilityLabel={`${title} (${badge})`}
        testID={testID}
      />
    </View>
  );
}

/**
 * Recitation follow-along, mistake checking (including opt-in Tashkeel Beta &
 * Tajweed Alpha), on-device model status + Cloud OTA update, and local
 * recitation history — folded cleanly inside the Reading options card stack.
 */
export function RecitationCard({
  open,
  onToggle,
}: {
  open: boolean;
  onToggle: () => void;
}): React.JSX.Element | null {
  const styles = useOptionStyles();
  const {theme} = useTheme();
  const local = useMemo(() => createStyles(theme), [theme]);
  const {t, i18n} = useTranslation(['settings', 'common', 'sheets']);

  const follower = useMushafSettingsStore(s => s.recitationEngine);
  const checkMistakes = useMushafSettingsStore(s => s.recitationCheckMistakes);
  const toggleCheckMistakes = useMushafSettingsStore(
    s => s.toggleRecitationCheckMistakes,
  );
  const checkTashkeel = useMushafSettingsStore(s => s.recitationCheckTashkeel);
  const toggleCheckTashkeel = useMushafSettingsStore(
    s => s.toggleRecitationCheckTashkeel,
  );
  const checkTajweed = useMushafSettingsStore(s => s.recitationCheckTajweed);
  const toggleCheckTajweed = useMushafSettingsStore(
    s => s.toggleRecitationCheckTajweed,
  );
  const mistakeHaptics = useMushafSettingsStore(
    s => s.recitationMistakeHaptics,
  );
  const toggleMistakeHaptics = useMushafSettingsStore(
    s => s.toggleRecitationMistakeHaptics,
  );

  const status = useRecitationTrackingStore(s => s.status);
  const progress = useRecitationTrackingStore(s => s.downloadProgress);
  const installedVersion = useRecitationModelUpdateStore(
    s => s.installedVersion,
  );
  const planSizeMb = useRecitationModelUpdateStore(s => s.planSizeMb);
  const availableUpdate = useRecitationModelUpdateStore(s => s.availableUpdate);
  const updateStatus = useRecitationModelUpdateStore(s => s.updateStatus);
  const updateProgress = useRecitationModelUpdateStore(s => s.updateProgress);
  const checkForUpdate = useRecitationModelUpdateStore(s => s.checkForUpdate);
  const refreshInstalledState = useRecitationModelUpdateStore(
    s => s.refreshInstalledState,
  );
  const applyUpdate = useRecitationModelUpdateStore(s => s.applyUpdate);

  const [downloaded, setDownloaded] = useState<boolean | null>(null);
  const [sizeMb, setSizeMb] = useState(
    follower === 'v1' ? planSizeMb : recitationDownloadMb(follower),
  );

  const isUpdating =
    updateStatus === 'downloading' ||
    updateStatus === 'verifying' ||
    updateStatus === 'applying';
  const busyTaking = isTakeActive(status);

  useEffect(() => {
    if (!RECITATION_AVAILABLE || !open) return;
    let cancelled = false;
    try {
      const {recitationModelOnPhone} =
        require('@/services/recitation/engineHost') as typeof import('@/services/recitation/engineHost');
      recitationModelOnPhone(follower)
        .then(onPhone => {
          if (cancelled || !onPhone || typeof onPhone !== 'object') return;
          setDownloaded(onPhone.downloaded);
          setSizeMb(onPhone.sizeMb);
        })
        .catch(() => undefined);
    } catch {
      // Non-fatal in minimal test environments.
    }
    if (follower === 'v1') {
      void checkForUpdate({force: true});
    }
    return () => {
      cancelled = true;
    };
  }, [open, status, follower, updateStatus, checkForUpdate]);

  if (!RECITATION_AVAILABLE) return null;

  const size = formatNumber(sizeMb);

  const modelLabel =
    status === 'downloading'
      ? t('settings:mushafSettings.recitation.modelDownloading', {
          percent: localizeDigits(Math.round(progress * 100)),
        })
      : updateStatus === 'downloading'
        ? t('settings:mushafSettings.recitation.modelDownloading', {
            percent: localizeDigits(Math.round(updateProgress * 100)),
          })
        : updateStatus === 'verifying'
          ? t('settings:mushafSettings.recitation.modelVerifying')
          : updateStatus === 'applying'
            ? t('settings:mushafSettings.recitation.modelApplying')
            : downloaded
              ? follower === 'v1' && installedVersion
                ? t(
                    'settings:mushafSettings.recitation.modelDownloadedWithVersion',
                    {
                      version: installedVersion,
                      size,
                    },
                  )
                : t('settings:mushafSettings.recitation.modelDownloaded', {
                    size,
                  })
              : t('settings:mushafSettings.recitation.modelNotDownloaded', {
                  size,
                });

  const showUpdateRow =
    follower === 'v1' && downloaded === true && availableUpdate !== null;
  const updateNote = showUpdateRow
    ? localizedReleaseNote(availableUpdate.releaseNotes, i18n.language)
    : null;

  const summary = showUpdateRow
    ? t('settings:mushafSettings.recitation.updateAvailableTitle', {
        version: availableUpdate.targetVersion,
      })
    : [
        checkMistakes ? t('settings:mushafSettings.recitation.checkLabel') : null,
        checkMistakes && checkTashkeel
          ? t('settings:mushafSettings.recitation.tashkeelLabel')
          : null,
        checkMistakes && checkTajweed
          ? t('settings:mushafSettings.recitation.tajweedLabel')
          : null,
        modelLabel,
      ]
        .filter((part): part is string => Boolean(part))
        .join(t('sheets:mushafOptions.listSeparator'));

  function confirmRemove(): void {
    Alert.alert(
      t('settings:mushafSettings.recitation.removeTitle'),
      t('settings:mushafSettings.recitation.removeMessage', {size}),
      [
        {text: t('common:actions.cancel'), style: 'cancel'},
        {
          text: t('common:actions.remove'),
          style: 'destructive',
          onPress: () => {
            const {removeRecitationModel} =
              require('@/services/recitation/sessionRunner') as typeof import('@/services/recitation/sessionRunner');
            void removeRecitationModel().then(() => {
              setDownloaded(false);
              setSizeMb(
                follower === 'v1' ? planSizeMb : recitationDownloadMb(follower),
              );
              void refreshInstalledState();
            });
          },
        },
      ],
    );
  }

  function confirmClearHistory(): void {
    Alert.alert(
      t('settings:mushafSettings.recitation.historyConfirmTitle'),
      t('settings:mushafSettings.recitation.historyConfirmMessage'),
      [
        {text: t('common:actions.cancel'), style: 'cancel'},
        {
          text: t('common:actions.clear'),
          style: 'destructive',
          onPress: () => {
            const {recitationLogDatabase} =
              require('@/services/recitation/RecitationLogDatabase') as typeof import('@/services/recitation/RecitationLogDatabase');
            recitationLogDatabase.clearHistory().catch(error => {
              console.warn('[recitation] could not clear the history', error);
            });
          },
        },
      ],
    );
  }

  return (
    <View style={[styles.card, styles.section]}>
      <FoldHeader
        title={t('settings:mushafSettings.recitationHeader')}
        summary={summary}
        open={open}
        onPress={onToggle}
        testID="mushaf-options-card-recitation"
      />
      <Collapsible open={open}>
        <View style={local.body}>
          <Separator />
          <SwitchRow
            title={t('settings:mushafSettings.recitation.checkLabel')}
            subtitle={t('settings:mushafSettings.recitation.checkHelper')}
            value={checkMistakes}
            onValueChange={toggleCheckMistakes}
            testID="mushaf-options-recitation-check"
          />
          {checkMistakes ? (
            <>
              <Separator />
              <BadgeSwitchRow
                title={t('settings:mushafSettings.recitation.tashkeelLabel')}
                badge={t('settings:mushafSettings.recitation.betaBadge')}
                subtitle={t(
                  'settings:mushafSettings.recitation.tashkeelHelper',
                )}
                value={checkTashkeel}
                onValueChange={toggleCheckTashkeel}
                testID="mushaf-options-recitation-tashkeel"
              />
              <Separator />
              <BadgeSwitchRow
                title={t('settings:mushafSettings.recitation.tajweedLabel')}
                badge={t('settings:mushafSettings.recitation.alphaBadge')}
                subtitle={t('settings:mushafSettings.recitation.tajweedHelper')}
                value={checkTajweed}
                onValueChange={toggleCheckTajweed}
                testID="mushaf-options-recitation-tajweed"
              />
              <Separator />
              <SwitchRow
                title={t('settings:mushafSettings.recitation.hapticsLabel')}
                value={mistakeHaptics}
                onValueChange={toggleMistakeHaptics}
                testID="mushaf-options-recitation-haptics"
              />
            </>
          ) : null}

          <Separator />
          <View style={styles.row}>
            <View style={styles.texts}>
              <Text style={styles.title}>
                {t('settings:mushafSettings.recitation.modelLabel')}
              </Text>
              <Text style={styles.subtitle}>
                {t('settings:mushafSettings.recitation.modelHelper')}
              </Text>
            </View>
            <View style={local.modelState}>
              {(status === 'downloading' || isUpdating) && (
                <ActivityIndicator size="small" color={theme.colors.text} />
              )}
              <Text style={local.trailingText}>{modelLabel}</Text>
              {downloaded && status !== 'downloading' && !isUpdating && (
                <Pressable
                  onPress={confirmRemove}
                  hitSlop={8}
                  accessibilityRole="button"
                  accessibilityLabel={t(
                    'settings:mushafSettings.recitation.removeModel',
                  )}
                  testID="mushaf-options-recitation-remove-model">
                  <Feather
                    name="minus-circle"
                    size={moderateScale(18)}
                    color={textAlpha(theme, 0.55)}
                  />
                </Pressable>
              )}
            </View>
          </View>

          {showUpdateRow ? (
            <>
              <Separator />
              <View style={styles.row}>
                <View style={styles.texts}>
                  <Text style={styles.title}>
                    {t(
                      'settings:mushafSettings.recitation.updateAvailableTitle',
                      {
                        version: availableUpdate.targetVersion,
                      },
                    )}
                  </Text>
                  {updateNote ? (
                    <Text style={styles.subtitle} numberOfLines={2}>
                      {updateNote}
                    </Text>
                  ) : null}
                  {updateStatus === 'error' ? (
                    <Text style={local.errorText}>
                      {t('settings:mushafSettings.recitation.updateFailed')}
                    </Text>
                  ) : (
                    <Text style={local.trailingText}>
                      {t('settings:mushafSettings.recitation.updateSize', {
                        size: formatNumber(availableUpdate.downloadMb),
                      })}
                    </Text>
                  )}
                </View>
                <Pressable
                  onPress={() => void applyUpdate()}
                  disabled={isUpdating || busyTaking}
                  style={({pressed}) => [
                    local.updateButton,
                    pressed && local.updateButtonPressed,
                    (isUpdating || busyTaking) && local.updateButtonDisabled,
                  ]}
                  accessibilityRole="button"
                  testID="mushaf-options-recitation-update-now">
                  <Text style={local.updateButtonText}>
                    {updateStatus === 'error'
                      ? t('settings:mushafSettings.recitation.retryUpdate')
                      : t('settings:mushafSettings.recitation.updateNow')}
                  </Text>
                </Pressable>
              </View>
            </>
          ) : null}

          <Separator />
          <View style={styles.row}>
            <View style={styles.texts}>
              <Text style={styles.title}>
                {t('settings:mushafSettings.recitation.historyLabel')}
              </Text>
              <Text style={styles.subtitle}>
                {t('settings:mushafSettings.recitation.historyHelper')}
              </Text>
            </View>
            <Pressable
              onPress={confirmClearHistory}
              hitSlop={8}
              accessibilityRole="button"
              testID="mushaf-options-recitation-clear-history">
              <Text style={local.trailingText}>{t('common:actions.clear')}</Text>
            </Pressable>
          </View>
        </View>
      </Collapsible>
    </View>
  );
}

function createStyles(theme: Theme) {
  const small = theme.typography.smallSize;
  return StyleSheet.create({
    body: {
      paddingBottom: moderateScale(4),
    },
    badgeTitleRow: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(6),
    },
    badge: {
      paddingHorizontal: moderateScale(6),
      paddingVertical: moderateScale(1.5),
      borderRadius: moderateScale(5),
      backgroundColor: textAlpha(theme, 0.08),
    },
    badgeText: {
      fontSize: Math.max(10, small - 1),
      fontFamily: 'Manrope-SemiBold',
      color: textAlpha(theme, 0.72),
    },
    modelState: {
      flexDirection: 'row',
      alignItems: 'center',
      gap: moderateScale(8),
      maxWidth: '48%',
    },
    trailingText: {
      fontSize: small,
      fontFamily: 'Manrope-Medium',
      color: textAlpha(theme, 0.6),
    },
    errorText: {
      fontSize: small,
      fontFamily: 'Manrope-Regular',
      color: '#D93829',
    },
    updateButton: {
      backgroundColor: theme.colors.text,
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(7),
      borderRadius: moderateScale(10),
    },
    updateButtonPressed: {
      opacity: 0.8,
    },
    updateButtonDisabled: {
      opacity: 0.45,
    },
    updateButtonText: {
      fontSize: small,
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.background,
    },
    noteInset: {
      paddingHorizontal: ROW_INSET,
    },
  });
}
