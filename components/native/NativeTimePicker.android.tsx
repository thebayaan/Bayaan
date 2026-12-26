// @ai-generated
import React, {useState} from 'react';
import {Pressable, Text} from 'react-native';
import Color from 'color';
import {useTranslation} from 'react-i18next';
import {TimePickerDialog} from '@expo/ui/jetpack-compose';
import {
  dateForMinutes,
  minutesOfDate,
} from '@/services/notifications/reminderPlan';
import {
  formatReminderTime,
  uses24HourClock,
} from '@/services/notifications/reminderTime';
import {useNativeTheme} from './useNativeTheme';
import type {NativeTimePickerProps} from './types';

/** The time as a chip that opens Material 3's time picker dialog. */
export function NativeTimePicker({
  minutes,
  onChange,
  disabled,
  accessibilityLabel,
  style,
  testID,
}: NativeTimePickerProps) {
  const native = useNativeTheme();
  const {t} = useTranslation('common');
  const [open, setOpen] = useState(false);
  return (
    <>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={accessibilityLabel}
        disabled={disabled}
        onPress={() => setOpen(true)}
        testID={testID}
        style={[
          {
            paddingHorizontal: 12,
            paddingVertical: 6,
            borderRadius: 8,
            backgroundColor: Color(native.text).alpha(0.08).toString(),
            opacity: disabled ? 0.4 : 1,
          },
          style,
        ]}>
        <Text style={{color: native.text, fontFamily: 'Manrope-Medium'}}>
          {formatReminderTime(minutes)}
        </Text>
      </Pressable>
      {open && (
        <TimePickerDialog
          initialDate={dateForMinutes(minutes).toISOString()}
          is24Hour={uses24HourClock()}
          confirmButtonLabel={t('actions.ok')}
          dismissButtonLabel={t('actions.cancel')}
          color={native.tint}
          onDateSelected={date => {
            setOpen(false);
            onChange(minutesOfDate(date));
          }}
          onDismissRequest={() => setOpen(false)}
        />
      )}
    </>
  );
}
