// @ai-generated
/**
 * The reminder choices ask for the notification permission only when a
 * reminder is turned on, and show how to allow notifications when the phone
 * refuses them.
 */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

let mockPermission: 'granted' | 'undetermined' | 'blocked' = 'undetermined';
const mockRequest = jest.fn(async () => {
  mockPermission = 'blocked';
  return mockPermission;
});
const mockOpenSettings = jest.fn(async () => undefined);

jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      isDarkMode: false,
      colors: {
        text: '#111111',
        textSecondary: '#666666',
        textTertiary: '#777777',
        background: '#ffffff',
        error: '#ff0000',
      },
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/native/NativeSwitch', () => ({
  NativeSwitch: function NativeSwitch() {
    return null;
  },
}));
jest.mock('@/components/native/NativeTimePicker', () => ({
  NativeTimePicker: () => null,
}));
jest.mock('@/services/notifications/notificationPermission', () => ({
  getNotificationPermission: async () => mockPermission,
  requestNotificationPermission: () => mockRequest(),
  openNotificationSettings: () => mockOpenSettings(),
}));
jest.mock('@/services/notifications/reminderScheduler', () => ({
  reminderChannelName: () => 'Reading reminders',
  syncReminders: async () => undefined,
}));

import {ReminderSettingsList} from '../ReminderSettingsList';
import {REMINDER_DEFAULTS, useRemindersStore} from '@/store/remindersStore';

async function render() {
  let renderer!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    renderer = TestRenderer.create(<ReminderSettingsList />);
  });
  return renderer;
}

function switchFor(renderer: TestRenderer.ReactTestRenderer, testID: string) {
  return renderer.root.find(
    node =>
      typeof node.type === 'function' &&
      node.type.name === 'NativeSwitch' &&
      node.props.testID === testID,
  );
}

function texts(renderer: TestRenderer.ReactTestRenderer): string[] {
  return renderer.root
    .findAll(node => node.type === Text)
    .map(node => {
      const children = node.props.children;
      return Array.isArray(children) ? children.join('') : String(children);
    });
}

describe('ReminderSettingsList', () => {
  beforeEach(() => {
    mockPermission = 'undetermined';
    mockRequest.mockClear();
    mockOpenSettings.mockClear();
    useRemindersStore.setState({...REMINDER_DEFAULTS});
  });

  it('asks nothing until a reminder is turned on', async () => {
    const renderer = await render();
    expect(mockRequest).not.toHaveBeenCalled();
    expect(
      renderer.root.findAll(
        node => node.props.testID === 'reminders-permission',
      ),
    ).toHaveLength(0);

    await act(async () => {
      switchFor(renderer, 'reminders-daily-switch').props.onValueChange(true);
    });
    expect(mockRequest).toHaveBeenCalledTimes(1);
    expect(useRemindersStore.getState().dailyEnabled).toBe(true);
  });

  it('keeps the choice after a refusal and points to the phone settings', async () => {
    const renderer = await render();
    await act(async () => {
      switchFor(renderer, 'reminders-kahf-switch').props.onValueChange(true);
    });
    expect(useRemindersStore.getState().kahfEnabled).toBe(true);
    const notice = renderer.root.find(
      node => node.props.testID === 'reminders-permission',
    );
    expect(notice).toBeTruthy();
    expect(texts(renderer)).toContain('Open Settings');
    await act(async () => {
      notice
        .find(node => node.props.accessibilityRole === 'button')
        .props.onPress();
    });
    expect(mockOpenSettings).toHaveBeenCalledTimes(1);
  });

  it("doesn't ask again when notifications are already allowed", async () => {
    mockPermission = 'granted';
    const renderer = await render();
    await act(async () => {
      switchFor(renderer, 'reminders-daily-switch').props.onValueChange(true);
    });
    expect(mockRequest).not.toHaveBeenCalled();
    expect(texts(renderer)).not.toContain('Open Settings');
  });
});
