// @ai-generated
import React, {useMemo} from 'react';
import {DatePicker, Host} from '@expo/ui/swift-ui';
import {
  accessibilityLabel as a11yLabel,
  disabled as disabledModifier,
  labelsHidden,
  tint,
} from '@expo/ui/swift-ui/modifiers';
import {
  dateForMinutes,
  minutesOfDate,
} from '@/services/notifications/reminderPlan';
import {useNativeTheme} from './useNativeTheme';
import type {NativeTimePickerProps} from './types';

/** SwiftUI's compact time picker: a pill that opens the wheel. */
export function NativeTimePicker({
  minutes,
  onChange,
  disabled,
  accessibilityLabel,
  style,
  testID,
}: NativeTimePickerProps) {
  const native = useNativeTheme();
  const selection = useMemo(() => dateForMinutes(minutes), [minutes]);
  const modifiers = [labelsHidden(), tint(native.tint)];
  if (disabled) modifiers.push(disabledModifier(true));
  if (accessibilityLabel) modifiers.push(a11yLabel(accessibilityLabel));
  return (
    <Host
      matchContents
      colorScheme={native.colorScheme}
      layoutDirection={native.layoutDirection}
      style={style}>
      <DatePicker
        selection={selection}
        displayedComponents={['hourAndMinute']}
        onDateChange={date => onChange(minutesOfDate(date))}
        modifiers={modifiers}
        testID={testID}
      />
    </Host>
  );
}
