// @ai-generated
import React from 'react';
import {Text} from 'react-native';
import {useNativeTheme} from './useNativeTheme';
import type {NativeTimePickerProps} from './types';
import {formatReminderTime} from '@/services/notifications/reminderTime';

/** Web and test fallback: the time as text. */
export function NativeTimePicker({
  minutes,
  accessibilityLabel,
  testID,
}: NativeTimePickerProps) {
  const native = useNativeTheme();
  return (
    <Text
      accessibilityLabel={accessibilityLabel}
      style={{color: native.text}}
      testID={testID}>
      {formatReminderTime(minutes)}
    </Text>
  );
}
