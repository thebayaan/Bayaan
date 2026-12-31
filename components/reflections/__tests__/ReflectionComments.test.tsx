// @ai-generated
/**
 * A reflection's comments: they hide authors blocked on this device (never
 * the reader's own) and show the Quran ID sign-in card when the session
 * lacks the scopes. A comment is sent once per press, with one
 * Idempotency-Key per text; one whose outcome is unknown locks, so a retry
 * cannot post twice, and editing it asks first. While the session is still
 * being restored, they wait.
 */
import React from 'react';
import {Alert} from 'react-native';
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

import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {showToast} from '@/utils/toastUtils';
import {qfReflectCommentCreated} from '@/services/analytics/qf/qfReflectEvents';
import {
  SheetBackContext,
  useSheetBackStack,
} from '@/components/sheets/sheetBack';
import {ReflectionComments} from '../ReflectionComments';
import {forgetHeldIdempotencyKeys} from '../idempotencyKeys';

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

function comment(id: string, handle: string, isOwn = false) {
  return {
    id,
    postId: '10023',
    body: `Comment by ${handle}`,
    createdAt: '2026-12-01T00:00:00.000Z',
    likesCount: 0,
    isOwn,
    author: {key: `key-${handle}`, name: handle, handle, verified: false},
  };
}

afterEach(unmountAll);

beforeEach(() => {
  jest.clearAllMocks();
  act(() => signIn('account-1'));
  resetKeys();
  forgetHeldIdempotencyKeys();
  act(() => useReflectionBlocksStore.setState({blocked: []}));
});

describe('ReflectionComments', () => {
  it('hides blocked authors but never the reader own comments', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'blocked', name: 'blocked', blockedAt: 1}],
      }),
    );
    interactions.listComments.mockResolvedValue({
      comments: [
        comment('1', 'friend'),
        comment('2', 'blocked'),
        comment('3', 'blocked', true),
      ],
      page: 1,
      pages: 1,
      total: 3,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    const shown = texts(tree);
    expect(shown).toContain('Comment by friend');
    expect(shown.filter(text => text === 'Comment by blocked')).toHaveLength(1);
  });

  it('shows the sign-in card when the session lacks the scopes', async () => {
    interactions.listComments.mockRejectedValue(
      new ReflectActionError('scope_required', 403),
    );
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(
      tree.root.findByProps({testID: 'sign-in-scope_required'}),
    ).toBeTruthy();
  });

  it('asks a signed-out reader to sign in without calling the backend', async () => {
    setStatus('signed_out');
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(tree.root.findByProps({testID: 'sign-in-signed_out'})).toBeTruthy();
    expect(interactions.listComments).not.toHaveBeenCalled();
  });

  it('adds a sent comment to the top of the list', async () => {
    interactions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 1,
    });
    interactions.addComment.mockResolvedValue(comment('9', 'me', true));
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment).toHaveBeenCalledWith(
      '10023',
      'Salam',
      'key-1',
    );
    expect(qfReflectCommentCreated).toHaveBeenCalledWith('9', '10023');
    const shown = texts(tree);
    expect(shown.indexOf('Comment by me')).toBeLessThan(
      shown.indexOf('Comment by friend'),
    );
  });

  async function commentsReady(pages = 1) {
    interactions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend')],
      page: 1,
      pages,
      total: 1,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    return tree;
  }

  it('sends a fast double tap once', async () => {
    let release!: (value: unknown) => void;
    interactions.addComment.mockImplementation(
      () => new Promise(resolve => (release = resolve)),
    );
    const tree = await commentsReady();
    await act(async () => {
      pressText(tree, 'Send');
      pressText(tree, 'Send');
    });
    await act(async () => release(comment('9', 'me', true)));
    expect(interactions.addComment).toHaveBeenCalledTimes(1);
  });

  it('locks the text and its key after a timeout, so sending again cannot post twice', async () => {
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    const maybe =
      "It may already be posted. Sending it again won't post it twice.";
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your comment was posted",
      maybe,
      'error',
    );
    expect(texts(tree)).toContain(maybe);
    expect(textInput(tree).props.value).toBe('Salam');
    expect(textInput(tree).props.editable).toBe(false);
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(interactions.addComment.mock.calls).toEqual([
      ['10023', 'Salam', 'key-1'],
      ['10023', 'Salam', 'key-1'],
    ]);
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
  });

  it('locks the text after the backend failed upstream, as after a timeout', async () => {
    interactions.addComment.mockRejectedValueOnce(
      new ReflectActionError('unavailable', 503),
    );
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(textInput(tree).props.editable).toBe(false);
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your comment was posted",
      "It may already be posted. Sending it again won't post it twice.",
      'error',
    );
  });

  it('says a resend is still being checked, and keeps the text locked', async () => {
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockRejectedValueOnce(new ReflectActionError('in_progress', 409));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(showToast).toHaveBeenLastCalledWith(
      'Still checking',
      "We're still checking whether your comment was posted. Reload the comments to see it, or try again in a few minutes.",
      'none',
    );
    expect(textInput(tree).props.editable).toBe(false);
    expect(interactions.addComment.mock.calls.map(call => call[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  it('sends the same unconfirmed text with its key after the view was left', async () => {
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const first = await commentsReady();
    await act(async () => {
      await pressText(first, 'Send');
    });
    act(() => first.unmount());
    const again = await commentsReady();
    await act(async () => {
      await pressText(again, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(call => call[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  it('loads the comments anew when an earlier try had posted the text', async () => {
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce({id: '9'});
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    interactions.listComments.mockResolvedValue({
      comments: [{...comment('9', 'me', true), body: 'Salam'}],
      page: 1,
      pages: 1,
      total: 1,
    });
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(textInput(tree).props.value).toBe('');
    expect(texts(tree)).toContain('Salam');
  });

  describe('a reload that lists an own comment with the text sent', () => {
    const own = (id: string, day: number) => ({
      ...comment(id, 'me', true),
      body: 'Salam',
      createdAt: new Date(Date.UTC(2026, 11, day)).toISOString(),
    });
    const lists = (...comments: unknown[]) =>
      interactions.listComments.mockResolvedValue({
        comments,
        page: 1,
        pages: 1,
        total: comments.length,
      });
    const press = (tree: Parameters<typeof pressText>[0], label: string) =>
      act(async () => {
        await pressText(tree, label);
      });

    it('keeps the text when that one is older than any listed before', async () => {
      interactions.addComment.mockRejectedValue(
        new ReflectActionError('timeout'),
      );
      const tree = await commentsReady();
      await press(tree, 'Send');
      // It was on a later page before.
      lists(own('9', -5));
      await press(tree, 'Reload comments');
      expect(textInput(tree).props.value).toBe('Salam');
      expect(texts(tree)).toContain('Send again');
    });

    it("does not judge it by the previous account's list", async () => {
      interactions.addComment.mockRejectedValue(
        new ReflectActionError('timeout'),
      );
      const tree = await commentsReady();
      await press(tree, 'Send');
      lists(own('9', 5));
      await act(async () => signIn('account-2'));
      await act(async () => {
        textInput(tree).props.onChangeText('Salam');
      });
      await press(tree, 'Send');
      await press(tree, 'Reload comments');
      expect(textInput(tree).props.value).toBe('Salam');
      expect(texts(tree)).toContain('Send again');
      expect(interactions.addComment.mock.calls.map(c => c[2])).toEqual([
        'key-1',
        'key-2',
      ]);
    });
  });

  it('clears the draft when a reload shows the comment was posted', async () => {
    interactions.addComment.mockRejectedValueOnce(
      new ReflectActionError('timeout'),
    );
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    interactions.listComments.mockResolvedValue({
      comments: [{...comment('9', 'me', true), body: 'Salam'}],
      page: 1,
      pages: 1,
      total: 1,
    });
    await act(async () => {
      await pressText(tree, 'Reload comments');
    });
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
  });

  // @ai-start
  describe('when a reload and another request overlap', () => {
    const listed = (...comments: unknown[]) => ({
      comments,
      page: 1,
      pages: 2,
      total: comments.length,
    });
    const posted = {...comment('9', 'me', true), body: 'Salam'};

    /** A send timed out: the text is locked, two pages of comments. */
    async function lockedText() {
      interactions.addComment
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('timeout'));
      const tree = await commentsReady(2);
      await act(async () => {
        await pressText(tree, 'Send');
      });
      return tree;
    }

    it('does not send again while the comments reload', async () => {
      const tree = await lockedText();
      const reloaded = deferred<unknown>();
      interactions.listComments.mockImplementationOnce(() => reloaded.promise);
      await act(async () => {
        pressText(tree, 'Reload comments');
      });
      await act(async () => {
        pressText(tree, 'Send again');
      });
      expect(interactions.addComment).toHaveBeenCalledTimes(1);
      // Not listed: it can be sent again.
      await act(async () => reloaded.resolve(listed(comment('1', 'friend'))));
      interactions.addComment.mockResolvedValueOnce(posted);
      await act(async () => {
        await pressText(tree, 'Send again');
      });
      expect(interactions.addComment).toHaveBeenCalledTimes(2);
    });

    it.each(['fails', 'succeeds'])(
      'leaves the box alone when a send %s after a reload found the comment',
      async result => {
        const tree = await lockedText();
        const again = deferred<unknown>();
        interactions.addComment.mockImplementationOnce(() => again.promise);
        await act(async () => {
          pressText(tree, 'Send again');
        });
        // The session is renewed meanwhile, which loads the comments anew.
        interactions.listComments.mockResolvedValue(listed(posted));
        await act(async () => setStatus('signed_out'));
        await act(async () => signIn('account-1'));
        expect(textInput(tree).props.value).toBe('');
        await act(async () => {
          textInput(tree).props.onChangeText('Another');
        });
        jest.mocked(showToast).mockClear();
        await act(async () => {
          if (result === 'fails') {
            again.reject(new ReflectActionError('timeout'));
          } else again.resolve(posted);
        });
        expect(textInput(tree).props.value).toBe('Another');
        expect(textInput(tree).props.editable).toBe(true);
        expect(showToast).not.toHaveBeenCalled();
        expect(texts(tree).filter(text => text === 'Salam')).toHaveLength(1);
      },
    );

    it('merges no older page into the comments a reload lists', async () => {
      const tree = await lockedText();
      const more = deferred<unknown>();
      interactions.listComments.mockImplementationOnce(() => more.promise);
      await act(async () => {
        pressText(tree, 'Show more comments');
      });
      await act(async () => {
        pressText(tree, 'Reload comments');
      });
      await act(async () =>
        more.resolve({...listed(comment('5', 'stale')), page: 2}),
      );
      expect(texts(tree)).toContain('Comment by friend');
      expect(texts(tree)).not.toContain('Comment by stale');
      expect(texts(tree)).toContain('Show more comments');
    });

    it('says nothing when a page fails after the view closed', async () => {
      const tree = await commentsReady(2);
      const more = deferred<unknown>();
      interactions.listComments.mockImplementationOnce(() => more.promise);
      await act(async () => {
        pressText(tree, 'Show more comments');
      });
      act(() => tree.unmount());
      await act(async () => more.reject(new ReflectActionError('timeout')));
      expect(showReflectActionFailure).not.toHaveBeenCalled();
    });
  });
  // @ai-end

  it('keeps the text editable after a refusal', async () => {
    interactions.addComment.mockRejectedValueOnce(
      new ReflectActionError('rejected', 400),
    );
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(textInput(tree).props.editable).toBe(true);
    expect(texts(tree)).not.toContain('Edit anyway');
  });

  it('asks before an unconfirmed text is edited; only a changed text gets a new key', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      await pressText(tree, 'Edit anyway');
    });
    expect(textInput(tree).props.editable).toBe(false);
    const buttons = alert.mock.calls[0][2]!;
    await act(async () => {
      buttons.find(button => button.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    expect(textInput(tree).props.editable).toBe(true);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam alaikum');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment.mock.calls[1]).toEqual([
      '10023',
      'Salam alaikum',
      'key-2',
    ]);
  });

  it('never gives the same unconfirmed text a second key', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      await pressText(tree, 'Edit anyway');
    });
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    // Edited, then back to the same text.
    await act(async () => {
      textInput(tree).props.onChangeText('Salam alaikum');
    });
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(call => call[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  // @ai-start
  it('after outcome_unknown offers only reload and Edit anyway; editing gets a new key', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockRejectedValueOnce(new ReflectActionError('outcome_unknown', 409))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    const unknown =
      'This comment may already be posted. Reload the comments to check before you write it again.';
    expect(showToast).toHaveBeenLastCalledWith(
      "Couldn't confirm your comment was posted",
      unknown,
      'error',
    );
    // Locked, with no resend: the same key can never tell more.
    expect(textInput(tree).props.editable).toBe(false);
    expect(texts(tree)).toContain(unknown);
    expect(texts(tree)).not.toContain('Send again');
    expect(texts(tree)).toContain('Reload comments');
    await act(async () => {
      await pressText(tree, 'Edit anyway');
    });
    expect(alert.mock.calls[0][1]).toBe(
      'If your first try was posted, sending this text again will post it a second time.',
    );
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    expect(textInput(tree).props.editable).toBe(true);
    // The same text now goes with a new key: the reader chose to.
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(call => call[2])).toEqual([
      'key-1',
      'key-1',
      'key-2',
    ]);
  });

  it('keeps the load error and loads again when a comment is sent from it', async () => {
    interactions.listComments.mockRejectedValueOnce(
      new ReflectActionError('unavailable', 503),
    );
    interactions.addComment.mockResolvedValue(comment('9', 'me', true));
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(texts(tree)).toContain('Try again');
    interactions.listComments.mockResolvedValueOnce({
      comments: [comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 1,
    });
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.listComments).toHaveBeenCalledTimes(2);
    const shown = texts(tree);
    expect(shown).toContain('Comment by me');
    expect(shown).toContain('Comment by friend');
  });

  it("forgets the previous account's comments and unconfirmed text for another account", async () => {
    interactions.listComments.mockResolvedValue({
      comments: [],
      page: 1,
      pages: 1,
      total: 0,
    });
    interactions.addComment
      .mockResolvedValueOnce(comment('9', 'me', true))
      .mockRejectedValueOnce(new ReflectActionError('timeout'));
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      textInput(tree).props.onChangeText('Second');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(textInput(tree).props.editable).toBe(false);
    await act(async () => signIn('account-2'));
    expect(texts(tree)).not.toContain('Comment by me');
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
  });

  it('removes a comment already deleted elsewhere', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.listComments.mockResolvedValue({
      comments: [comment('9', 'me', true), comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 2,
    });
    interactions.deleteComment.mockRejectedValue(
      new ReflectActionError('not_found', 404),
    );
    const tree = await render(<ReflectionComments postId="10023" />);
    const trash = tree.root.find(
      node =>
        typeof node.props.onPress === 'function' &&
        node.props.accessibilityLabel === 'Delete',
    );
    await act(async () => trash.props.onPress());
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    expect(texts(tree)).not.toContain('Comment by me');
    expect(texts(tree)).toContain('Comment by friend');
    expect(showReflectActionFailure).not.toHaveBeenCalled();
  });

  it('deletes again when the answer to a delete was lost', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.listComments.mockResolvedValue({
      comments: [comment('9', 'me', true)],
      page: 1,
      pages: 1,
      total: 1,
    });
    // Deleted, but the connection dropped before the answer.
    interactions.deleteComment
      .mockReset()
      .mockRejectedValueOnce(new ReflectActionError('network'))
      .mockRejectedValueOnce(new ReflectActionError('not_found', 404));
    const tree = await render(<ReflectionComments postId="10023" />);
    const trash = tree.root.find(
      node =>
        typeof node.props.onPress === 'function' &&
        node.props.accessibilityLabel === 'Delete',
    );
    await act(async () => trash.props.onPress());
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    expect(interactions.deleteComment).toHaveBeenCalledTimes(2);
    expect(texts(tree)).not.toContain('Comment by me');
    expect(showReflectActionFailure).not.toHaveBeenCalled();
  });

  describe('when another account signs in while a request runs', () => {
    /** Account 1 pressed Send, its session ended, and account 2 signed in. */
    async function sentThenSwitched() {
      const answer = deferred<unknown>();
      interactions.addComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise)
        .mockResolvedValue(comment('20', 'other', true));
      const tree = await commentsReady();
      await act(async () => {
        pressText(tree, 'Send');
      });
      await act(async () => setStatus('signed_out'));
      await act(async () => signIn('account-2'));
      return {tree, answer};
    }

    it("starts empty and leaves out the previous account's comment", async () => {
      const {tree, answer} = await sentThenSwitched();
      expect(textInput(tree).props.value).toBe('');
      expect(textInput(tree).props.editable).toBe(true);
      await act(async () => answer.resolve(comment('9', 'me', true)));
      expect(texts(tree)).toContain('Comment by friend');
      expect(texts(tree)).not.toContain('Comment by me');
      expect(qfReflectCommentCreated).not.toHaveBeenCalled();
    });

    it("does not lock the new account's box with the previous one's text", async () => {
      const {tree, answer} = await sentThenSwitched();
      await act(async () => {
        textInput(tree).props.onChangeText('Mine');
      });
      await act(async () => answer.reject(new ReflectActionError('timeout')));
      expect(textInput(tree).props.value).toBe('Mine');
      expect(textInput(tree).props.editable).toBe(true);
      expect(showToast).not.toHaveBeenCalled();
      await act(async () => {
        await pressText(tree, 'Send');
      });
      expect(interactions.addComment).toHaveBeenLastCalledWith(
        '10023',
        'Mine',
        'key-2',
      );
      // Back as the first account: its text, whose outcome it never
      // learned, still has its key.
      await act(async () => signIn('account-1'));
      await act(async () => {
        textInput(tree).props.onChangeText('Salam');
      });
      await act(async () => {
        await pressText(tree, 'Send');
      });
      expect(interactions.addComment).toHaveBeenLastCalledWith(
        '10023',
        'Salam',
        'key-1',
      );
    });

    it('keeps the answer when the same account signs in again', async () => {
      const answer = deferred<unknown>();
      interactions.addComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise);
      const tree = await commentsReady();
      await act(async () => {
        pressText(tree, 'Send');
      });
      await act(async () => setStatus('signed_out'));
      await act(async () => signIn('account-1'));
      await act(async () => answer.reject(new ReflectActionError('timeout')));
      expect(textInput(tree).props.value).toBe('Salam');
      expect(textInput(tree).props.editable).toBe(false);
    });

    it("merges no page loaded for the previous account into the new one's list", async () => {
      const tree = await commentsReady(2);
      const more = deferred<unknown>();
      interactions.listComments.mockImplementationOnce(() => more.promise);
      await act(async () => {
        pressText(tree, 'Show more comments');
      });
      await act(async () => signIn('account-2'));
      await act(async () =>
        more.resolve({
          comments: [comment('5', 'me', true)],
          page: 2,
          pages: 2,
          total: 2,
        }),
      );
      expect(texts(tree)).toContain('Comment by friend');
      expect(texts(tree)).not.toContain('Comment by me');
      // The new account can load its own second page.
      expect(texts(tree)).toContain('Show more comments');
    });

    it('shows no error for a delete the previous account asked for', async () => {
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      interactions.listComments.mockResolvedValue({
        comments: [comment('9', 'me', true)],
        page: 1,
        pages: 1,
        total: 1,
      });
      const answer = deferred<void>();
      interactions.deleteComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise);
      const tree = await render(<ReflectionComments postId="10023" />);
      const trash = tree.root.find(
        node =>
          typeof node.props.onPress === 'function' &&
          node.props.accessibilityLabel === 'Delete',
      );
      await act(async () => trash.props.onPress());
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      await act(async () => signIn('account-2'));
      await act(async () => answer.reject(new ReflectActionError('timeout')));
      // Not sent again as the new account, and nothing is shown to it.
      expect(interactions.deleteComment).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).not.toHaveBeenCalled();
    });

    it('keeps the key of a comment whose answer is lost after the view closed', async () => {
      const answer = deferred<unknown>();
      interactions.addComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise)
        .mockResolvedValue(comment('20', 'me', true));
      const closed = await commentsReady();
      await act(async () => {
        pressText(closed, 'Send');
      });
      act(() => closed.unmount());
      await act(async () => signIn('account-2'));
      await act(async () => answer.reject(new ReflectActionError('timeout')));
      await act(async () => signIn('account-1'));
      const tree = await commentsReady();
      await act(async () => {
        await pressText(tree, 'Send');
      });
      expect(interactions.addComment).toHaveBeenLastCalledWith(
        '10023',
        'Salam',
        'key-1',
      );
    });
  });

  it('sends the same text with the same key while its first send still runs', async () => {
    const first = deferred<unknown>();
    interactions.addComment
      .mockReset()
      .mockImplementationOnce(() => first.promise)
      .mockRejectedValueOnce(new ReflectActionError('in_progress', 409))
      .mockResolvedValue(comment('9', 'me', true));
    const closed = await commentsReady();
    await act(async () => {
      pressText(closed, 'Send');
    });
    act(() => closed.unmount());
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    // The first send went through unseen: the next one still replays it.
    await act(async () => first.resolve(comment('9', 'me', true)));
    act(() => tree.unmount());
    const again = await commentsReady();
    await act(async () => {
      await pressText(again, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-1',
      'key-1',
    ]);
  });

  it('does not take an older comment with the same text for the one sent', async () => {
    const older = {...comment('4', 'me', true), body: 'Salam'};
    const listing = (...comments: unknown[]) => ({
      comments,
      page: 1,
      pages: 1,
      total: comments.length,
    });
    interactions.listComments.mockResolvedValue(listing(older));
    interactions.addComment
      .mockReset()
      .mockRejectedValue(new ReflectActionError('timeout'));
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    await act(async () => {
      pressText(tree, 'Reload comments');
    });
    expect(textInput(tree).props.editable).toBe(false);
    expect(textInput(tree).props.value).toBe('Salam');
    // The one sent is there now.
    interactions.listComments.mockResolvedValue(
      listing({...older, id: '5'}, older),
    );
    await act(async () => {
      pressText(tree, 'Reload comments');
    });
    expect(textInput(tree).props.editable).toBe(true);
    expect(textInput(tree).props.value).toBe('');
  });

  it('posts a text anew once the reader deleted its comment', async () => {
    const first = deferred<unknown>();
    const salam = {...comment('9', 'me', true), body: 'Salam'};
    interactions.addComment
      .mockReset()
      .mockImplementationOnce(() => first.promise)
      .mockResolvedValue(comment('20', 'me', true));
    interactions.deleteComment.mockReset().mockResolvedValue(undefined);
    const closed = await commentsReady();
    await act(async () => {
      pressText(closed, 'Send');
    });
    act(() => closed.unmount());
    await act(async () => first.resolve(salam));
    interactions.listComments.mockResolvedValue({
      comments: [salam],
      page: 1,
      pages: 1,
      total: 1,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    const trash = tree.root.find(
      node =>
        typeof node.props.onPress === 'function' &&
        node.props.accessibilityLabel === 'Delete',
    );
    await act(async () => trash.props.onPress());
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-2',
    ]);
  });

  it('keeps the key of an unconfirmed comment when an older one with its text is deleted', async () => {
    const older = {...comment('9', 'me', true), body: 'Salam'};
    interactions.addComment
      .mockReset()
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValue(comment('20', 'me', true));
    interactions.deleteComment.mockReset().mockResolvedValue(undefined);
    interactions.listComments.mockResolvedValue({
      comments: [older],
      page: 1,
      pages: 1,
      total: 1,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    const trash = tree.root.find(
      node =>
        typeof node.props.onPress === 'function' &&
        node.props.accessibilityLabel === 'Delete',
    );
    await act(async () => trash.props.onPress());
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    expect(interactions.deleteComment).toHaveBeenCalledWith('9');
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(interactions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  it('gives a text posted again on purpose a new key, although its first send fails late', async () => {
    const first = deferred<unknown>();
    interactions.addComment
      .mockReset()
      .mockImplementationOnce(() => first.promise)
      .mockResolvedValue(comment('20', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      pressText(tree, 'Send');
    });
    await act(async () => signIn('account-2'));
    await act(async () => signIn('account-1'));
    async function sendSalam() {
      await act(async () => {
        textInput(tree).props.onChangeText('Salam');
      });
      await act(async () => {
        await pressText(tree, 'Send');
      });
    }
    await sendSalam();
    await act(async () => first.reject(new ReflectActionError('timeout')));
    await sendSalam();
    expect(interactions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-1',
      'key-2',
    ]);
  });

  it('keeps the comment typed when a limit refuses it, and sends it later with the same key', async () => {
    const limit = new ReflectActionError('rate_limited', 429, 3_541_000);
    interactions.addComment
      .mockReset()
      .mockRejectedValueOnce(limit)
      .mockResolvedValue(comment('1', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(showReflectActionFailure).toHaveBeenLastCalledWith(
      limit,
      expect.any(String),
    );
    expect(textInput(tree).props.value).toBe('Salam');
    expect(textInput(tree).props.editable).toBe(true);
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(interactions.addComment.mock.calls.map(call => call[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  describe('when a delete fails', () => {
    async function deleteOwnComment() {
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      interactions.listComments.mockResolvedValue({
        comments: [comment('9', 'me', true)],
        page: 1,
        pages: 1,
        total: 1,
      });
      const tree = await render(<ReflectionComments postId="10023" />);
      const trash = tree.root.find(
        node =>
          typeof node.props.onPress === 'function' &&
          node.props.accessibilityLabel === 'Delete',
      );
      await act(async () => trash.props.onPress());
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      return tree;
    }

    it.each([
      ["it is someone else's", 'forbidden', 403],
      ['the backend could not read it', 'unavailable', 502],
    ] as const)(
      'keeps the comment and says so when %s',
      async (_, code, status) => {
        const refused = new ReflectActionError(code, status);
        interactions.deleteComment.mockReset().mockRejectedValue(refused);
        const tree = await deleteOwnComment();
        expect(showReflectActionFailure).toHaveBeenCalledTimes(1);
        expect(showReflectActionFailure).toHaveBeenCalledWith(
          refused,
          "Couldn't delete the comment",
        );
        expect(texts(tree)).toContain(comment('9', 'me', true).body);
      },
    );

    it('does not delete again, or ask to sign in, once the reader signed out', async () => {
      const answer = deferred<void>();
      interactions.deleteComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise);
      await deleteOwnComment();
      await act(async () => setStatus('signed_out'));
      const lost = new ReflectActionError('timeout');
      await act(async () => answer.reject(lost));
      expect(interactions.deleteComment).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).toHaveBeenCalledWith(
        lost,
        expect.any(String),
      );
    });

    it('shows the first error when the second try only asks to sign in', async () => {
      const lost = new ReflectActionError('timeout');
      interactions.deleteComment
        .mockReset()
        .mockRejectedValueOnce(lost)
        .mockRejectedValueOnce(new ReflectActionError('signed_out', 401));
      await deleteOwnComment();
      expect(interactions.deleteComment).toHaveBeenCalledTimes(2);
      expect(showReflectActionFailure).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).toHaveBeenCalledWith(
        lost,
        expect.any(String),
      );
    });
  });
  // @ai-end

  it('keeps a comment sent while the first page was loading', async () => {
    let loaded!: (value: unknown) => void;
    interactions.listComments.mockImplementation(
      () => new Promise(resolve => (loaded = resolve)),
    );
    interactions.addComment.mockResolvedValue(comment('9', 'me', true));
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    // The page was read before the comment was saved.
    await act(async () =>
      loaded({comments: [comment('1', 'friend')], page: 1, pages: 1, total: 1}),
    );
    const shown = texts(tree);
    expect(shown).toContain('Comment by me');
    expect(shown).toContain('Comment by friend');
  });

  it('says whether it holds a draft', async () => {
    const onDirtyChange = jest.fn();
    interactions.listComments.mockResolvedValue({
      comments: [],
      page: 1,
      pages: 0,
      total: 0,
    });
    const tree = await render(
      <ReflectionComments postId="10023" onDirtyChange={onDirtyChange} />,
    );
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    expect(onDirtyChange).toHaveBeenLastCalledWith(true);
  });

  it('offers the next page when blocked authors fill the loaded one', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'blocked', name: 'blocked', blockedAt: 1}],
      }),
    );
    interactions.listComments.mockResolvedValue({
      comments: [comment('2', 'blocked')],
      page: 1,
      pages: 2,
      total: 21,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    const shown = texts(tree);
    expect(shown).toContain('Show more comments');
    expect(shown).not.toContain('No comments yet');
  });

  it('shows no page to load for a post without comments (pages 0)', async () => {
    interactions.listComments.mockResolvedValue({
      comments: [],
      page: 1,
      pages: 0,
      total: 0,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    const shown = texts(tree);
    expect(shown).toContain('No comments yet');
    expect(shown).not.toContain('Show more comments');
  });

  it('waits while the session is still being restored', async () => {
    setStatus('initializing');
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(tree.root.findAllByProps({testID: 'sign-in-signed_out'})).toEqual(
      [],
    );
    expect(interactions.listComments).not.toHaveBeenCalled();
  });

  it("reports someone else's comment from its menu, then shows the list again", async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend'), comment('2', 'me', true)],
      page: 1,
      pages: 1,
      total: 2,
    });
    interactions.reportComment.mockResolvedValue(undefined);
    const tree = await render(<ReflectionComments postId="10023" />);
    // The reader's own comment offers delete, never report.
    expect(
      tree.root.findAll(
        node =>
          node.props.accessibilityLabel === 'Comment actions' &&
          typeof node.props.onPress === 'function',
      ),
    ).toHaveLength(1);
    const menu = tree.root.find(
      node =>
        node.props.accessibilityLabel === 'Comment actions' &&
        typeof node.props.onPress === 'function',
    );
    act(() => menu.props.onPress());
    const buttons = alert.mock.calls[0]?.[2] ?? [];
    expect(buttons.map(button => button.text)).toEqual([
      'Report',
      'Block friend',
      'Cancel',
    ]);
    await act(async () => buttons[0]?.onPress?.());
    expect(texts(tree)).toContain('Report this comment');
    expect(texts(tree)).not.toContain('Comment by friend');
    await act(async () => {
      await pressText(tree, 'Offensive language');
    });
    await act(async () => {
      await pressText(tree, 'Send report');
    });
    expect(interactions.reportComment).toHaveBeenCalledWith(
      '1',
      'offensive',
      '',
    );
    expect(texts(tree)).toContain('Comment by friend');
    alert.mockRestore();
  });

  // @ai-start
  it('drops a report being written when the reader signs out', async () => {
    let back!: ReturnType<typeof useSheetBackStack>;
    const Sheet = ({children}: {children: React.ReactNode}) => {
      back = useSheetBackStack();
      return (
        <SheetBackContext.Provider value={back}>
          {children}
        </SheetBackContext.Provider>
      );
    };
    const onDirtyChange = jest.fn();
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 1,
    });
    const tree = await render(
      <Sheet>
        <ReflectionComments postId="10023" onDirtyChange={onDirtyChange} />
      </Sheet>,
    );
    const menu = tree.root.find(
      node =>
        node.props.accessibilityLabel === 'Comment actions' &&
        typeof node.props.onPress === 'function',
    );
    act(() => menu.props.onPress());
    await act(async () => alert.mock.calls[0]?.[2]?.[0]?.onPress?.());
    await act(async () => {
      textInput(tree).props.onChangeText('A note about it');
    });
    expect(onDirtyChange).toHaveBeenLastCalledWith(true);
    alert.mockClear();
    await act(async () => setStatus('signed_out'));
    // The sign-in card is all there is: back closes the sheet, unasked.
    expect(tree.root.findByProps({testID: 'sign-in-signed_out'})).toBeTruthy();
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
    expect(back.handle()).toBe(false);
    expect(alert).not.toHaveBeenCalled();
    await act(async () => signIn('account-1'));
    expect(texts(tree)).toContain('Comment by friend');
    expect(texts(tree)).not.toContain('Report this comment');
    alert.mockRestore();
  });
  // @ai-end
});
