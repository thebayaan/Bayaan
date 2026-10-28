// @ai Qariah — the reader's loading state says what happens on a long wait
// (planning/lite-mode-design.md, section 7c).
import React from 'react';
import {act, render, screen} from '@testing-library/react-native';
import {QariahMushafLoading} from '../QariahMushafLoading';

describe('QariahMushafLoading', () => {
  beforeEach(() => jest.useFakeTimers());
  afterEach(() => jest.useRealTimers());

  it('shows a spinner, then a line after 1.5 s, then a second line after 5 s', () => {
    render(<QariahMushafLoading color="#000" />);
    expect(screen.queryByTestId('mushaf-loading-title')).toBeNull();
    act(() => jest.advanceTimersByTime(1500));
    expect(screen.getByTestId('mushaf-loading-title')).toBeTruthy();
    expect(screen.queryByTestId('mushaf-loading-slow')).toBeNull();
    act(() => jest.advanceTimersByTime(3500));
    expect(screen.getByTestId('mushaf-loading-slow')).toBeTruthy();
  });
});
