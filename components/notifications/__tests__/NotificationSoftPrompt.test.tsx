// @ai-generated
// Qariah (Sprint 48, S48.6, Task 16): the iOS notification card shows the
// text and passes each answer.
import React from 'react';
import {Modal, Platform} from 'react-native';
import {fireEvent, render} from '@testing-library/react-native';

jest.mock('@sentry/react-native', () => ({
  captureMessage: jest.fn(),
  captureException: jest.fn(),
  addBreadcrumb: jest.fn(),
}));
const mockAnswer = jest.fn(async (_answer: string) => null);
const mockStart = jest.fn();
const mockConfirm = jest.fn();
jest.mock('@/services/notifications/softPrompt', () => {
  const {create} = jest.requireActual('zustand');
  return {
    useSoftPromptStore: create(() => ({visible: true})),
    answerSoftPrompt: (answer: string) => mockAnswer(answer),
    startSoftPrompt: () => mockStart(),
    confirmSoftPromptShown: () => mockConfirm(),
  };
});

import {NotificationSoftPrompt} from '../NotificationSoftPrompt';

const originalOS = Platform.OS;
function setOS(os: typeof Platform.OS): void {
  Object.defineProperty(Platform, 'OS', {value: os, configurable: true});
}

afterEach(() => {
  setOS(originalOS);
  jest.clearAllMocks();
});

describe('NotificationSoftPrompt', () => {
  it('on iOS: shows the text, "Allow" and "Not now", and passes the answer', () => {
    setOS('ios');
    const screen = render(<NotificationSoftPrompt />);
    expect(mockStart).toHaveBeenCalledTimes(1);
    expect(
      screen.getByText(
        'Get a notice when a reciter you follow adds a recitation',
      ),
    ).toBeTruthy();
    fireEvent.press(screen.getByTestId('notification-soft-prompt-allow'));
    expect(mockAnswer).toHaveBeenCalledWith('allow');
    fireEvent.press(screen.getByTestId('notification-soft-prompt-not-now'));
    expect(mockAnswer).toHaveBeenCalledWith('not_now');
    expect(screen.getByText('Allow')).toBeTruthy();
    expect(screen.getByText('Not now')).toBeTruthy();
  });

  it("the Modal's onShow confirms the card (the prompted event goes out there)", () => {
    setOS('ios');
    const screen = render(<NotificationSoftPrompt />);
    const modal = screen.UNSAFE_getByType(Modal);
    modal.props.onShow();
    expect(mockConfirm).toHaveBeenCalledTimes(1);
  });

  it('on Android: renders nothing', () => {
    setOS('android');
    const screen = render(<NotificationSoftPrompt />);
    expect(screen.queryByTestId('notification-soft-prompt-allow')).toBeNull();
  });
});
