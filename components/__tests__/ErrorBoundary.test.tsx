// @ai #455
// A render throw below the root boundary used to reach the user as a blank
// screen and reach Sentry as nothing at all. These tests pin the two halves of
// the fix: the boundary REPORTS, and the user can get out of it.

import React from 'react';
import {Text} from 'react-native';
import {render, fireEvent} from '@testing-library/react-native';
import ErrorBoundary from '../ErrorBoundary';

const mockCaptureException: jest.Mock = jest.fn(() => 'abcdef1234567890');
const mockFlush: jest.Mock = jest.fn(() => Promise.resolve(true));

jest.mock('@sentry/react-native', () => ({
  captureException: (...args: unknown[]) => mockCaptureException(...args),
  flush: () => mockFlush(),
}));

// eslint wants a body; a named no-op reads better than an inline empty one.
const noop = () => undefined;

function Boom({throws}: {throws: boolean}) {
  if (throws) throw new Error('kaboom');
  return <Text>recovered</Text>;
}

describe('ErrorBoundary', () => {
  let consoleError: jest.SpyInstance;

  beforeEach(() => {
    mockCaptureException.mockClear();
    mockFlush.mockClear();
    // React logs the caught error itself; the boundary logs it too.
    consoleError = jest.spyOn(console, 'error').mockImplementation(noop);
  });

  afterEach(() => consoleError.mockRestore());

  it('reports the error to Sentry with a message fingerprint', () => {
    render(
      <ErrorBoundary>
        <Boom throws />
      </ErrorBoundary>,
    );

    expect(mockCaptureException).toHaveBeenCalledTimes(1);
    const [error, options] = mockCaptureException.mock.calls[0] as [
      Error,
      {
        tags: Record<string, string>;
        fingerprint: string[];
        contexts: {react: {componentStack?: string}};
      },
    ];
    expect(error.message).toBe('kaboom');
    expect(options.tags.scope).toBe('error-boundary');
    expect(options.fingerprint).toEqual(['error-boundary', 'kaboom']);
    // Only that a stack came through: jest's component stack is a babel code
    // frame with ANSI colour codes, so a substring match on a name is brittle.
    expect(typeof options.contexts.react.componentStack).toBe('string');
    expect(options.contexts.react.componentStack?.length).toBeGreaterThan(0);
  });

  it('flushes, so a force quit cannot lose the report', () => {
    render(
      <ErrorBoundary>
        <Boom throws />
      </ErrorBoundary>,
    );

    expect(mockFlush).toHaveBeenCalledTimes(1);
  });

  it('shows the Sentry event reference so a tester can quote it', () => {
    const {getByText} = render(
      <ErrorBoundary>
        <Boom throws />
      </ErrorBoundary>,
    );

    getByText('Reference abcdef12');
  });

  it('renders a retry the user can press, and recovers when the child stops throwing', () => {
    const {getByTestId, getByText, rerender} = render(
      <ErrorBoundary>
        <Boom throws />
      </ErrorBoundary>,
    );

    getByText('Something went wrong');

    rerender(
      <ErrorBoundary>
        <Boom throws={false} />
      </ErrorBoundary>,
    );
    fireEvent.press(getByTestId('app-error-boundary-retry'));

    getByText('recovered');
  });

  it('stops offering a retry after two attempts', () => {
    const {queryByTestId, getByTestId, getByText} = render(
      <ErrorBoundary>
        <Boom throws />
      </ErrorBoundary>,
    );

    fireEvent.press(getByTestId('app-error-boundary-retry'));
    fireEvent.press(getByTestId('app-error-boundary-retry'));

    expect(queryByTestId('app-error-boundary-retry')).toBeNull();
    getByText(/close the app fully/);
  });

  it('renders its children when nothing throws', () => {
    const {getByText} = render(
      <ErrorBoundary>
        <Boom throws={false} />
      </ErrorBoundary>,
    );

    getByText('recovered');
    expect(mockCaptureException).not.toHaveBeenCalled();
  });
});
