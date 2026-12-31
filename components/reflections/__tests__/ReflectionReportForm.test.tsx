// @ai-generated
/**
 * The report form: it needs a note for "Something else", sends once per
 * press, and never closes what opened after it.
 */
import React from 'react';
import {act} from 'react-test-renderer';
import * as mockForms from '@/test-utils/reflectionForms';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/reflections/reflectionInteractions', () =>
  mockForms.interactionsModule(),
);
jest.mock('@/services/reflections/reflectSignIn', () => mockForms.signInModule);
jest.mock('../ReflectionSignInCard', () => mockForms.signInCardModule);
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock(
  '@/services/analytics/qf/qfReflectEvents',
  () => mockForms.eventsModule,
);
jest.mock('@/hooks/useTheme', () => mockForms.themeModule);
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import {showToast} from '@/utils/toastUtils';
import {forgetHeldIdempotencyKeys} from '../idempotencyKeys';
import {ReflectionReportForm, reportIsComplete} from '../ReflectionReportForm';

const {
  deferred,
  interactions,
  pressText,
  render,
  resetKeys,
  setStatus,
  signIn,
  textInput,
  texts,
  unmountAll,
} = mockForms;

afterEach(unmountAll);

beforeEach(() => {
  jest.clearAllMocks();
  act(() => signIn('account-1'));
  resetKeys();
  forgetHeldIdempotencyKeys();
});

describe('ReflectionReportForm', () => {
  it('needs a reason, and a note of 6+ characters for something else', () => {
    expect(reportIsComplete(null, '')).toBe(false);
    expect(reportIsComplete('offensive', '')).toBe(true);
    expect(reportIsComplete('other', '')).toBe(false);
    expect(reportIsComplete('other', ' spam ')).toBe(false);
    expect(reportIsComplete('other', 'spam link')).toBe(true);
    expect(reportIsComplete('inappropriate', 'abc')).toBe(false);
  });

  it('sends the chosen reason and closes', async () => {
    interactions.reportReflection.mockResolvedValue(undefined);
    const onDone = jest.fn();
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={onDone} />,
    );
    await act(async () => {
      await pressText(tree, 'Offensive language');
    });
    await act(async () => {
      await pressText(tree, 'Send report');
    });
    expect(interactions.reportReflection).toHaveBeenCalledWith(
      '10023',
      'offensive',
      '',
    );
    expect(showToast).toHaveBeenCalled();
    expect(onDone).toHaveBeenCalled();
  });

  it('says why Send is off while a note is too short', async () => {
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={jest.fn()} />,
    );
    await act(async () => {
      await pressText(tree, 'Offensive language');
    });
    const hint = 'Write at least 6 characters, or clear the note';
    expect(texts(tree)).not.toContain(hint);
    await act(async () => {
      textInput(tree).props.onChangeText('abc');
    });
    expect(texts(tree)).toContain(hint);
    await act(async () => {
      textInput(tree).props.onChangeText('abcdef');
    });
    expect(texts(tree)).not.toContain(hint);
  });

  it('reports a comment instead when given one, and can be cancelled', async () => {
    interactions.reportComment.mockResolvedValue(undefined);
    const onDone = jest.fn();
    const onCancel = jest.fn();
    const tree = await render(
      <ReflectionReportForm
        postId="10023"
        commentId="c9"
        onDone={onDone}
        onCancel={onCancel}
      />,
    );
    expect(texts(tree)).toContain('Report this comment');
    await act(async () => {
      await pressText(tree, 'Cancel');
    });
    expect(onCancel).toHaveBeenCalled();
    await act(async () => {
      await pressText(tree, 'Inappropriate content');
    });
    await act(async () => {
      await pressText(tree, 'Send report');
    });
    expect(interactions.reportComment).toHaveBeenCalledWith(
      'c9',
      'inappropriate',
      '',
    );
    expect(interactions.reportReflection).not.toHaveBeenCalled();
    expect(onDone).toHaveBeenCalled();
  });

  it('sends a fast double tap once', async () => {
    let release!: () => void;
    interactions.reportReflection.mockImplementation(
      () => new Promise<void>(resolve => (release = resolve)),
    );
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={jest.fn()} />,
    );
    await act(async () => {
      await pressText(tree, 'Offensive language');
    });
    await act(async () => {
      pressText(tree, 'Send report');
      pressText(tree, 'Send report');
    });
    await act(async () => release());
    expect(interactions.reportReflection).toHaveBeenCalledTimes(1);
  });

  // @ai-start
  it('starts empty for another account, without closing on the old answer', async () => {
    const answer = deferred<void>();
    interactions.reportReflection
      .mockReset()
      .mockImplementationOnce(() => answer.promise);
    const onDone = jest.fn();
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={onDone} />,
    );
    await act(async () => {
      await pressText(tree, 'Something else');
    });
    await act(async () => {
      textInput(tree).props.onChangeText('Not about this verse');
    });
    await act(async () => {
      pressText(tree, 'Send report');
    });
    await act(async () => signIn('account-2'));
    await act(async () => answer.resolve());
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
    expect(onDone).not.toHaveBeenCalled();
    expect(showToast).not.toHaveBeenCalled();
  });

  it('does not close what opened after it, when its answer comes late', async () => {
    const answer = deferred<void>();
    interactions.reportReflection
      .mockReset()
      .mockImplementationOnce(() => answer.promise);
    const onDone = jest.fn();
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={onDone} />,
    );
    await act(async () => {
      await pressText(tree, 'Offensive language');
    });
    await act(async () => {
      pressText(tree, 'Send report');
    });
    act(() => tree.unmount());
    await act(async () => answer.resolve());
    expect(onDone).not.toHaveBeenCalled();
    expect(showToast).toHaveBeenCalledTimes(1);
  });

  it('keeps a note typed while signed out for the account that signs in to send it', async () => {
    act(() => setStatus('signed_out'));
    const tree = await render(
      <ReflectionReportForm postId="10023" onDone={jest.fn()} />,
    );
    await act(async () => {
      await pressText(tree, 'Something else');
    });
    await act(async () => {
      textInput(tree).props.onChangeText('Not about this verse');
    });
    await act(async () => signIn('account-2'));
    expect(textInput(tree).props.value).toBe('Not about this verse');
    // From then on it is that account's, even untouched: the next account
    // does not get it.
    await act(async () => setStatus('signed_out'));
    await act(async () => signIn('account-1'));
    expect(textInput(tree).props.value).toBe('');
  });
  // @ai-end
});
