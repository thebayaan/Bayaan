// @ai-generated
import React, {useMemo} from 'react';
import {Pressable, Text, View} from 'react-native';
import Color from 'color';
import {Feather} from '@expo/vector-icons';
import {useTranslation} from 'react-i18next';
import {NativeSwitch} from '@/components/native/NativeSwitch';
import {NativeTimePicker} from '@/components/native/NativeTimePicker';
import {useNotificationPermission} from '@/hooks/useNotificationPermission';
import {useTheme} from '@/hooks/useTheme';
import branding from '@/config/branding';
import {
  openNotificationSettings,
  requestNotificationPermission,
} from '@/services/notifications/notificationPermission';
import {
  reminderChannelName,
  syncReminders,
} from '@/services/notifications/reminderScheduler';
import {anyReminderEnabled, useRemindersStore} from '@/store/remindersStore';
import {ScaledSheet, moderateScale} from '@/utils/scale';
import type {Theme} from '@/utils/themeUtils';

interface ReminderRowProps {
  title: string;
  description: string;
  enabled: boolean;
  minutes: number;
  onToggle: (enabled: boolean) => void;
  onChangeTime: (minutes: number) => void;
  timeLabel: string;
  styles: ReturnType<typeof createStyles>;
  testID: string;
}

function ReminderRow({
  title,
  description,
  enabled,
  minutes,
  onToggle,
  onChangeTime,
  timeLabel,
  styles,
  testID,
}: ReminderRowProps) {
  return (
    <View style={styles.card}>
      <View style={styles.row}>
        <View style={styles.info}>
          <Text style={styles.title}>{title}</Text>
          <Text style={styles.description}>{description}</Text>
        </View>
        <NativeSwitch
          value={enabled}
          onValueChange={onToggle}
          accessibilityLabel={title}
          style={styles.switch}
          testID={`${testID}-switch`}
        />
      </View>
      {enabled && (
        <View style={[styles.row, styles.timeRow]}>
          <Text style={styles.timeLabel}>{timeLabel}</Text>
          <NativeTimePicker
            minutes={minutes}
            onChange={onChangeTime}
            accessibilityLabel={`${title}, ${timeLabel}`}
            testID={`${testID}-time`}
          />
        </View>
      )}
    </View>
  );
}

/**
 * The reminder choices, for Settings and the onboarding Reminders step.
 *
 * Turning a reminder on is the only thing that asks for the notification
 * permission. A refusal keeps the choice (it syncs, and another phone may
 * allow notifications) and shows how to turn them on in the phone's Settings.
 */
export function ReminderSettingsList() {
  const {theme} = useTheme();
  const {t} = useTranslation('settings');
  const styles = useMemo(() => createStyles(theme), [theme]);
  const reminders = useRemindersStore();
  const {permission, refresh} = useNotificationPermission();

  const askIfNeeded = async () => {
    try {
      await requestNotificationPermission(reminderChannelName());
    } catch (error) {
      console.warn('[Reminders] permission request failed', error);
    }
    await refresh();
    await syncReminders().catch(() => undefined);
  };

  const toggle = (set: (enabled: boolean) => void) => (enabled: boolean) => {
    set(enabled);
    if (enabled && permission !== 'granted') askIfNeeded();
  };

  const showPermissionNotice =
    anyReminderEnabled(reminders) &&
    permission !== null &&
    permission !== 'granted';

  return (
    <View>
      {showPermissionNotice && (
        <View
          style={[styles.card, styles.notice]}
          testID="reminders-permission">
          <Feather
            name="bell-off"
            size={moderateScale(18)}
            color={theme.colors.text}
            style={styles.noticeIcon}
          />
          <View style={styles.info}>
            <Text style={styles.title}>
              {t('reminders.permission.offTitle', {appName: branding.appName})}
            </Text>
            <Text style={styles.description}>
              {t('reminders.permission.offDescription')}
            </Text>
            <Pressable
              accessibilityRole="button"
              onPress={
                permission === 'blocked'
                  ? openNotificationSettings
                  : askIfNeeded
              }
              style={({pressed}) => [styles.button, pressed && styles.pressed]}>
              <Text style={styles.buttonText}>
                {permission === 'blocked'
                  ? t('reminders.permission.openSettings')
                  : t('reminders.permission.allow')}
              </Text>
            </Pressable>
          </View>
        </View>
      )}
      <ReminderRow
        title={t('reminders.daily.title')}
        description={t('reminders.daily.description')}
        enabled={reminders.dailyEnabled}
        minutes={reminders.dailyMinutes}
        onToggle={toggle(reminders.setDailyEnabled)}
        onChangeTime={reminders.setDailyMinutes}
        timeLabel={t('reminders.time')}
        styles={styles}
        testID="reminders-daily"
      />
      <ReminderRow
        title={t('reminders.kahf.title')}
        description={t('reminders.kahf.description')}
        enabled={reminders.kahfEnabled}
        minutes={reminders.kahfMinutes}
        onToggle={toggle(reminders.setKahfEnabled)}
        onChangeTime={reminders.setKahfMinutes}
        timeLabel={t('reminders.fridayTime')}
        styles={styles}
        testID="reminders-kahf"
      />
    </View>
  );
}

const createStyles = (theme: Theme) =>
  ScaledSheet.create({
    card: {
      backgroundColor: Color(theme.colors.text).alpha(0.04).toString(),
      borderRadius: moderateScale(14),
      borderWidth: 1,
      borderColor: Color(theme.colors.text).alpha(0.06).toString(),
      padding: moderateScale(14),
      marginBottom: moderateScale(8),
    },
    notice: {
      flexDirection: 'row',
      alignItems: 'flex-start',
    },
    noticeIcon: {
      marginTop: moderateScale(2),
      marginRight: moderateScale(12),
    },
    row: {
      flexDirection: 'row',
      justifyContent: 'space-between',
      alignItems: 'center',
    },
    timeRow: {
      marginTop: moderateScale(12),
      paddingTop: moderateScale(12),
      borderTopWidth: 1,
      borderTopColor: Color(theme.colors.text).alpha(0.06).toString(),
    },
    info: {
      flex: 1,
      marginRight: moderateScale(12),
    },
    title: {
      textAlign: 'left',
      fontSize: moderateScale(13.5),
      fontFamily: 'Manrope-Medium',
      color: Color(theme.colors.text).alpha(0.85).toString(),
      marginBottom: moderateScale(2),
    },
    description: {
      textAlign: 'left',
      fontSize: moderateScale(11.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textTertiary,
      lineHeight: moderateScale(17),
    },
    timeLabel: {
      textAlign: 'left',
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-Regular',
      color: theme.colors.textSecondary,
    },
    switch: {
      transform: [{scaleX: 0.8}, {scaleY: 0.8}],
    },
    button: {
      alignSelf: 'flex-start',
      marginTop: moderateScale(10),
      paddingHorizontal: moderateScale(12),
      paddingVertical: moderateScale(7),
      borderRadius: moderateScale(8),
      backgroundColor: Color(theme.colors.text).alpha(0.08).toString(),
    },
    pressed: {
      opacity: 0.6,
    },
    buttonText: {
      fontSize: moderateScale(12.5),
      fontFamily: 'Manrope-SemiBold',
      color: theme.colors.text,
    },
  });
