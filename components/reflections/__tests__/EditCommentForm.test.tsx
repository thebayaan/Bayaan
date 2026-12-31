// @ai-generated
/**
 * Editing the reader's own comment, from the comments it is listed in: only
 * one QuranReflect holds as plain text. An edit never locks: after a failure
 * the text stays and Save works again.
 */
import React from 'react';
import {Alert} from 'react-native';
import {act, type ReactTestRenderer} from 'react-test-renderer';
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

import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {showToast} from '@/utils/toastUtils';
import {ReflectionComments} from '../ReflectionComments';

const {
  comment,
  deferred,
  interactions,
  pressText,
  render,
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
});

describe("editing one's own comment", () => {
  const plain = {...comment('9', 'me', true), formatted: false};

  function listed(...comments: ReturnType<typeof comment>[]) {
    interactions.listComments.mockResolvedValue({
      comments,
      page: 1,
      pages: 1,
      total: comments.length,
    });
  }

  function editButtons(tree: ReactTestRenderer) {
    return tree.root.findAll(
      node =>
        node.props.accessibilityLabel === 'Edit' &&
        typeof node.props.onPress === 'function',
      {deep: false},
    );
  }

  async function openEdit(onDirtyChange?: (dirty: boolean) => void) {
    const tree = await render(
      <ReflectionComments postId="10023" onDirtyChange={onDirtyChange} />,
    );
    await act(async () => editButtons(tree)[0].props.onPress());
    return tree;
  }

  async function type(tree: ReactTestRenderer, text: string) {
    await act(async () => textInput(tree).props.onChangeText(text));
  }

  /** Presses Save without waiting for the answer. */
  async function save(tree: ReactTestRenderer) {
    await act(async () => {
      pressText(tree, 'Save');
    });
  }

  it('is offered only for an own comment known to be plain text', async () => {
    listed(
      {...comment('1', 'friend'), formatted: false} as never,
      {...comment('2', 'me', true), formatted: true} as never,
      // A backend without edits does not say.
      comment('3', 'me', true),
    );
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(editButtons(tree)).toHaveLength(0);
    listed(plain);
    const editable = await render(<ReflectionComments postId="10023" />);
    expect(editButtons(editable)).toHaveLength(1);
  });

  it('keeps the edited text while the reader signs in again', async () => {
    listed(plain);
    interactions.updateComment.mockImplementation(async () => {
      // What the service does with a session the backend no longer knows.
      setStatus('signed_out');
      throw new ReflectActionError('signed_out', 401);
    });
    const tree = await openEdit();
    await type(tree, 'A long rewrite');
    await save(tree);
    expect(
      tree.root.findAll(node => node.props.onChangeText !== undefined),
    ).toHaveLength(0);
    await act(async () => signIn('account-1'));
    expect(textInput(tree).props.value).toBe('A long rewrite');
    // Another account does not get it.
    await act(async () => signIn('account-2'));
    await act(async () => editButtons(tree)[0].props.onPress());
    expect(textInput(tree).props.value).toBe('Comment by me');
  });

  it('closes an edit without changes when the reader signs out', async () => {
    listed(plain);
    const tree = await openEdit();
    await act(async () => setStatus('signed_out'));
    await act(async () => signIn('account-1'));
    expect(editButtons(tree)).toHaveLength(1);
    expect(texts(tree)).toContain('Comment by me');
  });

  it('starts from the comment as it is, saves the new text and shows it in place', async () => {
    listed(plain, comment('1', 'friend'));
    interactions.updateComment.mockResolvedValue({
      ...plain,
      body: 'Edited comment',
    });
    const tree = await openEdit();
    expect(textInput(tree).props.value).toBe('Comment by me');
    // Unchanged, or empty: nothing to save.
    await save(tree);
    await type(tree, '   ');
    await save(tree);
    expect(interactions.updateComment).not.toHaveBeenCalled();

    await type(tree, ' Edited comment ');
    await save(tree);
    expect(interactions.updateComment).toHaveBeenCalledWith(
      '9',
      'Edited comment',
    );
    const shown = texts(tree);
    expect(shown).not.toContain('Comment by me');
    expect(shown.indexOf('Edited comment')).toBeLessThan(
      shown.indexOf('Comment by friend'),
    );
    expect(interactions.listComments).toHaveBeenCalledTimes(1);
  });

  it('reloads the comments when the saved one could not be read', async () => {
    listed(plain);
    interactions.updateComment.mockResolvedValue(null);
    const tree = await openEdit();
    await type(tree, 'Edited comment');
    listed({...plain, body: 'Edited comment'});
    await save(tree);
    expect(interactions.listComments).toHaveBeenCalledTimes(2);
    expect(texts(tree)).toContain('Edited comment');
  });

  it('keeps the text after a lost answer, and saves again on a second press', async () => {
    listed(plain);
    interactions.updateComment
      .mockRejectedValueOnce(new ReflectActionError('unavailable', 503))
      .mockResolvedValueOnce({...plain, body: 'Edited comment'});
    const tree = await openEdit();
    await type(tree, 'Edited comment');
    await save(tree);
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your changes were saved",
      "They may already be saved. It's safe to save them again.",
      'error',
    );
    expect(textInput(tree).props.value).toBe('Edited comment');
    expect(textInput(tree).props.editable).toBe(true);
    await save(tree);
    expect(interactions.updateComment).toHaveBeenCalledTimes(2);
    expect(texts(tree)).toContain('Edited comment');
  });

  it.each([
    ['QuranReflect refused', new ReflectActionError('forbidden', 403)],
    [
      'it was one edit too many this hour',
      new ReflectActionError('rate_limited', 429, 1_800_000),
    ],
  ])('says why when %s, and keeps the text', async (_name, refused) => {
    listed(plain);
    interactions.updateComment.mockRejectedValue(refused);
    const tree = await openEdit();
    await type(tree, 'Edited comment');
    await save(tree);
    expect(showReflectActionFailure).toHaveBeenCalledWith(
      refused,
      "Couldn't save your changes",
    );
    expect(textInput(tree).props.value).toBe('Edited comment');
  });

  it('asks before Cancel throws changes away', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    const onDirtyChange = jest.fn();
    listed(plain);
    const tree = await openEdit(onDirtyChange);
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
    await type(tree, 'Edited comment');
    expect(onDirtyChange).toHaveBeenLastCalledWith(true);
    await act(async () => pressText(tree, 'Cancel'));
    expect(alert.mock.calls[0][0]).toBe('Discard your draft?');
    expect(textInput(tree).props.value).toBe('Edited comment');
    await act(async () => alert.mock.calls[0][2]?.[1].onPress?.());
    expect(texts(tree)).toContain('Comment by me');
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
    alert.mockRestore();
  });

  it('closes for another account and drops the answer to its save', async () => {
    listed(plain);
    const answer = deferred<unknown>();
    interactions.updateComment.mockReturnValue(answer.promise);
    const tree = await openEdit();
    await type(tree, 'Edited comment');
    await save(tree);
    listed(comment('9', 'me'));
    await act(async () => signIn('account-2'));
    expect(texts(tree)).toContain('Comment by me');
    await act(async () => answer.resolve({...plain, body: 'Edited comment'}));
    expect(texts(tree)).not.toContain('Edited comment');
  });
});
