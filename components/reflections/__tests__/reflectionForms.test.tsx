// @ai-generated
/**
 * The reflection views that talk to QuranReflect: comments hide authors
 * blocked on this device (never the reader's own) and show the Quran ID
 * sign-in card when the session lacks the scopes; the report form needs a
 * note for "Something else"; writing posts the verse and says it awaits
 * review. Every write is sent once per press, with one Idempotency-Key per
 * text; a text whose outcome is unknown locks, so a retry cannot post twice,
 * and editing it asks first. While the session is still being restored,
 * the views wait. An edit of the reader's own comment or reflection never
 * locks: after a failure the text stays and Save works again.
 */
import React from 'react';
import {Alert, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockInteractions = {
  listComments: jest.fn(),
  addComment: jest.fn(),
  deleteComment: jest.fn(),
  updateComment: jest.fn(),
  createReflection: jest.fn(),
  updateReflection: jest.fn(),
  reportReflection: jest.fn(),
  reportComment: jest.fn(),
};
let mockKeys = 0;

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/reflections/reflectionInteractions', () => {
  const actual = jest.requireActual(
    '@/services/reflections/reflectionInteractions',
  );
  // A getter: this factory runs before the test's own constants exist.
  return Object.defineProperty(
    {...actual, newIdempotencyKey: () => `key-${++mockKeys}`},
    'reflectionInteractions',
    {get: () => mockInteractions},
  );
});
jest.mock('@/services/reflections/reflectSignIn', () => ({
  showReflectActionFailure: jest.fn(),
  signInWithQuranId: jest.fn(async () => false),
}));
jest.mock('../ReflectionSignInCard', () => {
  const {Text: MockText} = require('react-native');
  return {
    ReflectionSignInCard: ({
      reason,
      messages,
    }: {
      reason: string;
      messages: Record<string, string>;
    }) => <MockText testID={`sign-in-${reason}`}>{messages[reason]}</MockText>,
  };
});
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectCommentCreated: jest.fn(),
  qfReflectCreated: jest.fn(),
  qfReflectUpdated: jest.fn(),
}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#111111',
        textSecondary: '#555555',
        textTertiary: '#777777',
        background: '#ffffff',
      },
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));

import {
  ReflectActionError,
  writeMayHaveLanded,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {showToast} from '@/utils/toastUtils';
import {
  qfReflectCommentCreated,
  qfReflectCreated,
  qfReflectUpdated,
} from '@/services/analytics/qf/qfReflectEvents';
import {
  SheetBackContext,
  useSheetBackStack,
} from '@/components/sheets/sheetBack';
import {ReflectionComments} from '../ReflectionComments';
import {forgetHeldIdempotencyKeys} from '../useIdempotencyKey';
import {ReflectionReportForm, reportIsComplete} from '../ReflectionReportForm';
import {EditReflectionForm} from '../EditReflectionForm';
import {WriteReflectionForm} from '../WriteReflectionForm';

function signIn(accountId: string) {
  useBayaanAuthStore.setState({
    status: 'authenticated',
    profile: {accountId} as never,
  });
}

function setStatus(status: 'signed_out' | 'initializing') {
  useBayaanAuthStore.setState({status, profile: null});
}

/** A promise the test settles itself. */
function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return {promise, resolve, reject};
}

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

function texts(tree: TestRenderer.ReactTestRenderer): string[] {
  return tree.root
    .findAll(node => node.type === Text)
    .map(node => [node.props.children].flat().join(''));
}

const mounted: TestRenderer.ReactTestRenderer[] = [];

async function render(element: Parameters<typeof TestRenderer.create>[0]) {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(element);
  });
  mounted.push(tree);
  return tree;
}

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

/** The form's text box. */
function textInput(tree: TestRenderer.ReactTestRenderer) {
  return tree.root.findAll(
    node => typeof node.props.onChangeText === 'function',
  )[0];
}

function pressText(tree: TestRenderer.ReactTestRenderer, label: string) {
  const text = tree.root.find(
    node => node.type === Text && node.props.children === label,
  );
  let node: TestRenderer.ReactTestInstance | null = text;
  while (node && typeof node.props.onPress !== 'function') node = node.parent;
  if (!node) throw new Error(`nothing to press for ${label}`);
  return node.props.onPress();
}

beforeEach(() => {
  jest.clearAllMocks();
  act(() => signIn('account-1'));
  mockKeys = 0;
  forgetHeldIdempotencyKeys();
  act(() => useReflectionBlocksStore.setState({blocked: []}));
});

// @ai-start
describe('writeMayHaveLanded', () => {
  it('counts every answer that may hide a saved write, a 409 included', () => {
    for (const code of [
      'timeout',
      'network',
      'in_progress',
      'outcome_unknown',
    ] as const) {
      expect(writeMayHaveLanded(new ReflectActionError(code, 409))).toBe(true);
    }
    expect(writeMayHaveLanded(new ReflectActionError('unavailable', 503))).toBe(
      true,
    );
    expect(writeMayHaveLanded(new ReflectActionError('unavailable', 401))).toBe(
      false,
    );
    expect(writeMayHaveLanded(new ReflectActionError('rejected', 400))).toBe(
      false,
    );
  });
});
// @ai-end

describe('ReflectionComments', () => {
  it('hides blocked authors but never the reader own comments', async () => {
    act(() =>
      useReflectionBlocksStore.setState({
        blocked: [{handle: 'blocked', name: 'blocked', blockedAt: 1}],
      }),
    );
    mockInteractions.listComments.mockResolvedValue({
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
    mockInteractions.listComments.mockRejectedValue(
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
    expect(mockInteractions.listComments).not.toHaveBeenCalled();
  });

  it('adds a sent comment to the top of the list', async () => {
    mockInteractions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 1,
    });
    mockInteractions.addComment.mockResolvedValue(comment('9', 'me', true));
    const tree = await render(<ReflectionComments postId="10023" />);
    await act(async () => {
      textInput(tree).props.onChangeText('Salam');
    });
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(mockInteractions.addComment).toHaveBeenCalledWith(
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
    mockInteractions.listComments.mockResolvedValue({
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
    mockInteractions.addComment.mockImplementation(
      () => new Promise(resolve => (release = resolve)),
    );
    const tree = await commentsReady();
    await act(async () => {
      pressText(tree, 'Send');
      pressText(tree, 'Send');
    });
    await act(async () => release(comment('9', 'me', true)));
    expect(mockInteractions.addComment).toHaveBeenCalledTimes(1);
  });

  it('locks the text and its key after a timeout, so sending again cannot post twice', async () => {
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls).toEqual([
      ['10023', 'Salam', 'key-1'],
      ['10023', 'Salam', 'key-1'],
    ]);
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
  });

  it('locks the text after the backend failed upstream, as after a timeout', async () => {
    mockInteractions.addComment.mockRejectedValueOnce(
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
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls.map(call => call[2])).toEqual(
      ['key-1', 'key-1'],
    );
  });

  it('sends the same unconfirmed text with its key after the view was left', async () => {
    mockInteractions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const first = await commentsReady();
    await act(async () => {
      await pressText(first, 'Send');
    });
    act(() => mounted.splice(mounted.indexOf(first), 1)[0].unmount());
    const again = await commentsReady();
    await act(async () => {
      await pressText(again, 'Send');
    });
    expect(mockInteractions.addComment.mock.calls.map(call => call[2])).toEqual(
      ['key-1', 'key-1'],
    );
  });

  it('clears the draft when a reload shows the comment was posted', async () => {
    mockInteractions.addComment.mockRejectedValueOnce(
      new ReflectActionError('timeout'),
    );
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    mockInteractions.listComments.mockResolvedValue({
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
      mockInteractions.addComment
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
      mockInteractions.listComments.mockImplementationOnce(
        () => reloaded.promise,
      );
      await act(async () => {
        pressText(tree, 'Reload comments');
      });
      await act(async () => {
        pressText(tree, 'Send again');
      });
      expect(mockInteractions.addComment).toHaveBeenCalledTimes(1);
      // Not listed: it can be sent again.
      await act(async () => reloaded.resolve(listed(comment('1', 'friend'))));
      mockInteractions.addComment.mockResolvedValueOnce(posted);
      await act(async () => {
        await pressText(tree, 'Send again');
      });
      expect(mockInteractions.addComment).toHaveBeenCalledTimes(2);
    });

    it.each(['fails', 'succeeds'])(
      'leaves the box alone when a send %s after a reload found the comment',
      async result => {
        const tree = await lockedText();
        const again = deferred<unknown>();
        mockInteractions.addComment.mockImplementationOnce(() => again.promise);
        await act(async () => {
          pressText(tree, 'Send again');
        });
        // The session is renewed meanwhile, which loads the comments anew.
        mockInteractions.listComments.mockResolvedValue(listed(posted));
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
      mockInteractions.listComments.mockImplementationOnce(() => more.promise);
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
      mockInteractions.listComments.mockImplementationOnce(() => more.promise);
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
    mockInteractions.addComment.mockRejectedValueOnce(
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
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls[1]).toEqual([
      '10023',
      'Salam alaikum',
      'key-2',
    ]);
  });

  it('never gives the same unconfirmed text a second key', async () => {
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls.map(call => call[2])).toEqual(
      ['key-1', 'key-1'],
    );
  });

  // @ai-start
  it('after outcome_unknown offers only reload and Edit anyway; editing gets a new key', async () => {
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls.map(call => call[2])).toEqual(
      ['key-1', 'key-1', 'key-2'],
    );
  });

  it('keeps the load error and loads again when a comment is sent from it', async () => {
    mockInteractions.listComments.mockRejectedValueOnce(
      new ReflectActionError('unavailable', 503),
    );
    mockInteractions.addComment.mockResolvedValue(comment('9', 'me', true));
    const tree = await render(<ReflectionComments postId="10023" />);
    expect(texts(tree)).toContain('Try again');
    mockInteractions.listComments.mockResolvedValueOnce({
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
    expect(mockInteractions.listComments).toHaveBeenCalledTimes(2);
    const shown = texts(tree);
    expect(shown).toContain('Comment by me');
    expect(shown).toContain('Comment by friend');
  });

  it("forgets the previous account's comments and unconfirmed text for another account", async () => {
    mockInteractions.listComments.mockResolvedValue({
      comments: [],
      page: 1,
      pages: 1,
      total: 0,
    });
    mockInteractions.addComment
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
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.listComments.mockResolvedValue({
      comments: [comment('9', 'me', true), comment('1', 'friend')],
      page: 1,
      pages: 1,
      total: 2,
    });
    mockInteractions.deleteComment.mockRejectedValue(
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
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.listComments.mockResolvedValue({
      comments: [comment('9', 'me', true)],
      page: 1,
      pages: 1,
      total: 1,
    });
    // Deleted, but the connection dropped before the answer.
    mockInteractions.deleteComment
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
    expect(mockInteractions.deleteComment).toHaveBeenCalledTimes(2);
    expect(texts(tree)).not.toContain('Comment by me');
    expect(showReflectActionFailure).not.toHaveBeenCalled();
  });

  describe('when another account signs in while a request runs', () => {
    /** Account 1 pressed Send, its session ended, and account 2 signed in. */
    async function sentThenSwitched() {
      const answer = deferred<unknown>();
      mockInteractions.addComment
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
      expect(mockInteractions.addComment).toHaveBeenLastCalledWith(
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
      expect(mockInteractions.addComment).toHaveBeenLastCalledWith(
        '10023',
        'Salam',
        'key-1',
      );
    });

    it('keeps the answer when the same account signs in again', async () => {
      const answer = deferred<unknown>();
      mockInteractions.addComment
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
      mockInteractions.listComments.mockImplementationOnce(() => more.promise);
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
      const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
      mockInteractions.listComments.mockResolvedValue({
        comments: [comment('9', 'me', true)],
        page: 1,
        pages: 1,
        total: 1,
      });
      const answer = deferred<void>();
      mockInteractions.deleteComment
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
      expect(mockInteractions.deleteComment).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).not.toHaveBeenCalled();
    });

    it('keeps the key of a comment whose answer is lost after the view closed', async () => {
      const answer = deferred<unknown>();
      mockInteractions.addComment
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
      expect(mockInteractions.addComment).toHaveBeenLastCalledWith(
        '10023',
        'Salam',
        'key-1',
      );
    });
  });

  it('sends the same text with the same key while its first send still runs', async () => {
    const first = deferred<unknown>();
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls.map(c => c[2])).toEqual([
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
    mockInteractions.listComments.mockResolvedValue(listing(older));
    mockInteractions.addComment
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
    mockInteractions.listComments.mockResolvedValue(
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
    mockInteractions.addComment
      .mockReset()
      .mockImplementationOnce(() => first.promise)
      .mockResolvedValue(comment('20', 'me', true));
    mockInteractions.deleteComment.mockReset().mockResolvedValue(undefined);
    const closed = await commentsReady();
    await act(async () => {
      pressText(closed, 'Send');
    });
    act(() => closed.unmount());
    await act(async () => first.resolve(salam));
    mockInteractions.listComments.mockResolvedValue({
      comments: [salam],
      page: 1,
      pages: 1,
      total: 1,
    });
    const tree = await render(<ReflectionComments postId="10023" />);
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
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
    expect(mockInteractions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-2',
    ]);
  });

  it('gives a text posted again on purpose a new key, although its first send fails late', async () => {
    const first = deferred<unknown>();
    mockInteractions.addComment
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
    expect(mockInteractions.addComment.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-1',
      'key-2',
    ]);
  });

  describe('when the answer to a delete is lost', () => {
    async function deleteOwnComment() {
      const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
      mockInteractions.listComments.mockResolvedValue({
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
    }

    it('does not delete again, or ask to sign in, once the reader signed out', async () => {
      const answer = deferred<void>();
      mockInteractions.deleteComment
        .mockReset()
        .mockImplementationOnce(() => answer.promise);
      await deleteOwnComment();
      await act(async () => setStatus('signed_out'));
      const lost = new ReflectActionError('timeout');
      await act(async () => answer.reject(lost));
      expect(mockInteractions.deleteComment).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).toHaveBeenCalledTimes(1);
      expect(showReflectActionFailure).toHaveBeenCalledWith(
        lost,
        expect.any(String),
      );
    });

    it('shows the first error when the second try only asks to sign in', async () => {
      const lost = new ReflectActionError('timeout');
      mockInteractions.deleteComment
        .mockReset()
        .mockRejectedValueOnce(lost)
        .mockRejectedValueOnce(new ReflectActionError('signed_out', 401));
      await deleteOwnComment();
      expect(mockInteractions.deleteComment).toHaveBeenCalledTimes(2);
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
    mockInteractions.listComments.mockImplementation(
      () => new Promise(resolve => (loaded = resolve)),
    );
    mockInteractions.addComment.mockResolvedValue(comment('9', 'me', true));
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
    mockInteractions.listComments.mockResolvedValue({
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
    mockInteractions.listComments.mockResolvedValue({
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
    mockInteractions.listComments.mockResolvedValue({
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
    expect(mockInteractions.listComments).not.toHaveBeenCalled();
  });

  it("reports someone else's comment from its menu, then shows the list again", async () => {
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.listComments.mockResolvedValue({
      comments: [comment('1', 'friend'), comment('2', 'me', true)],
      page: 1,
      pages: 1,
      total: 2,
    });
    mockInteractions.reportComment.mockResolvedValue(undefined);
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
    expect(mockInteractions.reportComment).toHaveBeenCalledWith(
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
    mockInteractions.listComments.mockResolvedValue({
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

describe("editing one's own comment", () => {
  const plain = {...comment('9', 'me', true), formatted: false};

  function listed(...comments: ReturnType<typeof comment>[]) {
    mockInteractions.listComments.mockResolvedValue({
      comments,
      page: 1,
      pages: 1,
      total: comments.length,
    });
  }

  function editButtons(tree: TestRenderer.ReactTestRenderer) {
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

  async function type(tree: TestRenderer.ReactTestRenderer, text: string) {
    await act(async () => textInput(tree).props.onChangeText(text));
  }

  /** Presses Save without waiting for the answer. */
  async function save(tree: TestRenderer.ReactTestRenderer) {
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
    mockInteractions.updateComment.mockImplementation(async () => {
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
    mockInteractions.updateComment.mockResolvedValue({
      ...plain,
      body: 'Edited comment',
    });
    const tree = await openEdit();
    expect(textInput(tree).props.value).toBe('Comment by me');
    // Unchanged, or empty: nothing to save.
    await save(tree);
    await type(tree, '   ');
    await save(tree);
    expect(mockInteractions.updateComment).not.toHaveBeenCalled();

    await type(tree, ' Edited comment ');
    await save(tree);
    expect(mockInteractions.updateComment).toHaveBeenCalledWith(
      '9',
      'Edited comment',
    );
    const shown = texts(tree);
    expect(shown).not.toContain('Comment by me');
    expect(shown.indexOf('Edited comment')).toBeLessThan(
      shown.indexOf('Comment by friend'),
    );
    expect(mockInteractions.listComments).toHaveBeenCalledTimes(1);
  });

  it('reloads the comments when the saved one could not be read', async () => {
    listed(plain);
    mockInteractions.updateComment.mockResolvedValue(null);
    const tree = await openEdit();
    await type(tree, 'Edited comment');
    listed({...plain, body: 'Edited comment'});
    await save(tree);
    expect(mockInteractions.listComments).toHaveBeenCalledTimes(2);
    expect(texts(tree)).toContain('Edited comment');
  });

  it('keeps the text after a lost answer, and saves again on a second press', async () => {
    listed(plain);
    mockInteractions.updateComment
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
    expect(mockInteractions.updateComment).toHaveBeenCalledTimes(2);
    expect(texts(tree)).toContain('Edited comment');
  });

  it('says why QuranReflect refused, and keeps the text', async () => {
    listed(plain);
    const refused = new ReflectActionError('forbidden', 403);
    mockInteractions.updateComment.mockRejectedValue(refused);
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
    mockInteractions.updateComment.mockReturnValue(answer.promise);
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
    mockInteractions.reportReflection.mockResolvedValue(undefined);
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
    expect(mockInteractions.reportReflection).toHaveBeenCalledWith(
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
    mockInteractions.reportComment.mockResolvedValue(undefined);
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
    expect(mockInteractions.reportComment).toHaveBeenCalledWith(
      'c9',
      'inappropriate',
      '',
    );
    expect(mockInteractions.reportReflection).not.toHaveBeenCalled();
    expect(onDone).toHaveBeenCalled();
  });

  it('sends a fast double tap once', async () => {
    let release!: () => void;
    mockInteractions.reportReflection.mockImplementation(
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
    expect(mockInteractions.reportReflection).toHaveBeenCalledTimes(1);
  });

  // @ai-start
  it('starts empty for another account, without closing on the old answer', async () => {
    const answer = deferred<void>();
    mockInteractions.reportReflection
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
    mockInteractions.reportReflection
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

describe('WriteReflectionForm', () => {
  it('posts the verse and says QuranReflect reviews it first', async () => {
    mockInteractions.createReflection.mockResolvedValue({id: '555'});
    const tree = await render(
      <WriteReflectionForm
        verseKey="2:255"
        label="2:255"
        surface="reflection_community"
        onDone={jest.fn()}
      />,
    );
    await act(async () => {
      textInput(tree).props.onChangeText('  A test reflection  ');
    });
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(mockInteractions.createReflection).toHaveBeenCalledWith(
      '2:255',
      'A test reflection',
      'key-1',
    );
    expect(texts(tree).join(' ')).toMatch(/review/i);
    expect(qfReflectCreated).toHaveBeenCalledWith(
      '555',
      '2:255',
      'A test reflection',
      'reflection_community',
    );
  });

  it('does not post fewer than 6 characters', async () => {
    const tree = await render(
      <WriteReflectionForm
        verseKey="2:255"
        label="2:255"
        surface="reflection_community"
        onDone={jest.fn()}
      />,
    );
    await act(async () => {
      textInput(tree).props.onChangeText('short');
    });
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(mockInteractions.createReflection).not.toHaveBeenCalled();
  });

  it('shows the sign-in card when posting needs the new scopes', async () => {
    mockInteractions.createReflection.mockRejectedValue(
      new ReflectActionError('scope_required', 403),
    );
    const tree = await render(
      <WriteReflectionForm
        verseKey="2:255"
        label="2:255"
        surface="reflection_community"
        onDone={jest.fn()}
      />,
    );
    await act(async () => {
      textInput(tree).props.onChangeText('Long enough text');
    });
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(
      tree.root.findByProps({testID: 'sign-in-scope_required'}),
    ).toBeTruthy();
    expect(qfReflectCreated).not.toHaveBeenCalled();
  });

  async function writeReady() {
    const tree = await render(
      <WriteReflectionForm
        verseKey="2:255"
        label="2:255"
        surface="reflection_community"
        onDone={jest.fn()}
      />,
    );
    await act(async () => {
      textInput(tree).props.onChangeText('Long enough text');
    });
    return tree;
  }

  it('posts a fast double tap once', async () => {
    let release!: (value: unknown) => void;
    mockInteractions.createReflection.mockImplementation(
      () => new Promise(resolve => (release = resolve)),
    );
    const tree = await writeReady();
    await act(async () => {
      pressText(tree, 'Post');
      pressText(tree, 'Post');
    });
    await act(async () => release({id: '555'}));
    expect(mockInteractions.createReflection).toHaveBeenCalledTimes(1);
  });

  it('says a timed-out post may be posted, and posts it again with the same key', async () => {
    mockInteractions.createReflection
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce({id: '555'});
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    const maybe =
      "It may already be posted. Posting it again won't post it twice.";
    expect(texts(tree)).toContain(maybe);
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your reflection was posted",
      maybe,
      'error',
    );
    expect(textInput(tree).props.value).toBe('Long enough text');
    // Locked: an edit would get a new key and could post it twice.
    expect(textInput(tree).props.editable).toBe(false);
    expect(texts(tree)).toContain('Edit anyway');
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(mockInteractions.createReflection.mock.calls).toEqual([
      ['2:255', 'Long enough text', 'key-1'],
      ['2:255', 'Long enough text', 'key-1'],
    ]);
    expect(qfReflectCreated).toHaveBeenCalledTimes(1);
  });

  it('says a resent post is still being checked, without a new key', async () => {
    mockInteractions.createReflection
      .mockRejectedValueOnce(new ReflectActionError('unavailable', 503))
      .mockRejectedValueOnce(new ReflectActionError('in_progress', 409));
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(textInput(tree).props.editable).toBe(false);
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(showToast).toHaveBeenLastCalledWith(
      'Still checking',
      "We're still checking whether your reflection was posted. Try again in a few minutes.",
      'none',
    );
    expect(
      mockInteractions.createReflection.mock.calls.map(call => call[2]),
    ).toEqual(['key-1', 'key-1']);
  });

  // @ai-start
  it('after outcome_unknown offers only Edit anyway, which gives a new key', async () => {
    const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => {});
    mockInteractions.createReflection
      .mockRejectedValueOnce(new ReflectActionError('outcome_unknown', 409))
      .mockResolvedValueOnce({id: '77'});
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    const unknown =
      'This reflection may already be posted. Check on QuranReflect before you write it again.';
    expect(showToast).toHaveBeenLastCalledWith(
      "Couldn't confirm your reflection was posted",
      unknown,
      'error',
    );
    expect(textInput(tree).props.editable).toBe(false);
    expect(texts(tree)).toContain(unknown);
    expect(texts(tree)).not.toContain('Send again');
    await act(async () => {
      await pressText(tree, 'Edit anyway');
    });
    await act(async () => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(
      mockInteractions.createReflection.mock.calls.map(call => call[2]),
    ).toEqual(['key-1', 'key-2']);
  });
  // @ai-end

  // @ai-start
  it("clears the previous account's locked text for another account", async () => {
    mockInteractions.createReflection
      .mockReset()
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockRejectedValueOnce(new ReflectActionError('signed_out', 401));
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(textInput(tree).props.editable).toBe(false);
    await act(async () => setStatus('signed_out'));
    await act(async () => signIn('account-2'));
    expect(texts(tree)).not.toContain('Send again');
    expect(textInput(tree).props.value).toBe('');
    expect(textInput(tree).props.editable).toBe(true);
  });

  it('keeps the locked text when the same account signs in again', async () => {
    mockInteractions.createReflection
      .mockReset()
      .mockRejectedValueOnce(new ReflectActionError('timeout'));
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    await act(async () => setStatus('signed_out'));
    await act(async () => signIn('account-1'));
    expect(texts(tree)).toContain('Send again');
    expect(textInput(tree).props.value).toBe('Long enough text');
  });

  it('drops the answer to a post the previous account sent', async () => {
    const answer = deferred<unknown>();
    mockInteractions.createReflection
      .mockReset()
      .mockImplementationOnce(() => answer.promise);
    const tree = await writeReady();
    await act(async () => {
      pressText(tree, 'Post');
    });
    await act(async () => signIn('account-2'));
    await act(async () => answer.resolve({id: '555'}));
    // The empty form, not "Thank you", and no event for the new account.
    expect(textInput(tree).props.value).toBe('');
    expect(qfReflectCreated).not.toHaveBeenCalled();
  });

  it('posts the same text with the same key while its first send still runs', async () => {
    mockInteractions.createReflection
      .mockReset()
      .mockImplementationOnce(() => new Promise(() => {}))
      .mockResolvedValue({id: '555'});
    const closed = await writeReady();
    await act(async () => {
      pressText(closed, 'Post');
    });
    act(() => closed.unmount());
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(mockInteractions.createReflection.mock.calls.map(c => c[2])).toEqual(
      ['key-1', 'key-1'],
    );
  });

  it('keeps the key of a post whose answer is lost after the form closed', async () => {
    const answer = deferred<unknown>();
    mockInteractions.createReflection
      .mockReset()
      .mockImplementationOnce(() => answer.promise)
      .mockResolvedValue({id: '555'});
    const closed = await writeReady();
    await act(async () => {
      pressText(closed, 'Post');
    });
    act(() => closed.unmount());
    await act(async () => signIn('account-2'));
    await act(async () => answer.reject(new ReflectActionError('timeout')));
    await act(async () => signIn('account-1'));
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(mockInteractions.createReflection).toHaveBeenLastCalledWith(
      '2:255',
      'Long enough text',
      'key-1',
    );
  });
  // @ai-end

  it('counts a post saved without an id as posted, with no event', async () => {
    mockInteractions.createReflection.mockResolvedValue({id: null});
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(texts(tree).join(' ')).toMatch(/review/i);
    expect(qfReflectCreated).not.toHaveBeenCalled();
  });

  it('waits while the session is still being restored', async () => {
    setStatus('initializing');
    const tree = await render(
      <WriteReflectionForm
        verseKey="2:255"
        label="2:255"
        surface="reflection_community"
        onDone={jest.fn()}
      />,
    );
    expect(tree.root.findAllByProps({testID: 'sign-in-signed_out'})).toEqual(
      [],
    );
    expect(
      tree.root.findAll(node => typeof node.props.onChangeText === 'function'),
    ).toEqual([]);
  });
});

describe('EditReflectionForm', () => {
  const reflection: MyReflection = {
    id: '41234',
    body: 'What I wrote before',
    ranges: [{surah: 2, from: 255, to: 255}],
    visibility: 'public',
    status: 'published',
    language: 'en',
    likesCount: 2,
    commentsCount: 0,
    createdAt: '2026-12-01T00:00:00.000Z',
    updatedAt: '2026-12-01T00:00:00.000Z',
  };
  const saved: MyReflection = {
    ...reflection,
    body: 'What I write now',
    status: 'under_review',
  };

  async function renderEdit() {
    const onSaved = jest.fn();
    const onDone = jest.fn();
    const onDirtyChange = jest.fn();
    const tree = await render(
      <EditReflectionForm
        reflection={reflection}
        surface="reflections_mine"
        onSaved={onSaved}
        onDone={onDone}
        onDirtyChange={onDirtyChange}
      />,
    );
    const type = (text: string) =>
      act(async () => textInput(tree).props.onChangeText(text));
    /** Presses Save without waiting for the answer. */
    const save = () =>
      act(async () => {
        pressText(tree, 'Save');
      });
    return {tree, onSaved, onDone, onDirtyChange, type, save};
  }

  it('starts from the reflection and says before Save that it is reviewed again', async () => {
    const {tree, onDirtyChange} = await renderEdit();
    expect(textInput(tree).props.value).toBe('What I wrote before');
    expect(texts(tree)).toEqual(
      expect.arrayContaining([
        'Edit your reflection',
        "Once you save, QuranReflect reviews your reflection again. Until then, it isn't shown in community reflections.",
        'Save',
      ]),
    );
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
  });

  it('saves only a changed text of at least 6 characters', async () => {
    const {onDirtyChange, type, save} = await renderEdit();
    await save();
    await type(' What I wrote before ');
    await save();
    expect(onDirtyChange).toHaveBeenLastCalledWith(false);
    await type('Short');
    await save();
    expect(onDirtyChange).toHaveBeenLastCalledWith(true);
    expect(mockInteractions.updateReflection).not.toHaveBeenCalled();
  });

  it('hands over the saved reflection, sends the event and closes', async () => {
    mockInteractions.updateReflection.mockResolvedValue(saved);
    const {onSaved, onDone, type, save} = await renderEdit();
    await type(' What I write now ');
    await save();
    expect(mockInteractions.updateReflection).toHaveBeenCalledWith(
      '41234',
      'What I write now',
    );
    expect(onSaved).toHaveBeenCalledWith(saved);
    expect(qfReflectUpdated).toHaveBeenCalledWith(saved, 'reflections_mine');
    expect(onDone).toHaveBeenCalledTimes(1);
    expect(mockInteractions.createReflection).not.toHaveBeenCalled();
  });

  it('counts a save that could not be read back as saved', async () => {
    mockInteractions.updateReflection.mockResolvedValue(null);
    const {onSaved, onDone, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    expect(onSaved).toHaveBeenCalledWith(null);
    expect(qfReflectUpdated).toHaveBeenCalledWith(
      reflection,
      'reflections_mine',
    );
    expect(onDone).toHaveBeenCalledTimes(1);
  });

  it('never locks: after a lost answer the text stays and Save works again', async () => {
    mockInteractions.updateReflection
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(saved);
    const {tree, onDone, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your changes were saved",
      "They may already be saved. It's safe to save them again.",
      'error',
    );
    expect(textInput(tree).props.value).toBe('What I write now');
    expect(textInput(tree).props.editable).toBe(true);
    expect(texts(tree)).not.toContain('Send again');
    expect(onDone).not.toHaveBeenCalled();
    await save();
    expect(onDone).toHaveBeenCalledTimes(1);
  });

  it('keeps the text and says why when QuranReflect refuses', async () => {
    const gone = new ReflectActionError('not_found', 404);
    mockInteractions.updateReflection.mockRejectedValue(gone);
    const {tree, onSaved, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    expect(showReflectActionFailure).toHaveBeenCalledWith(
      gone,
      "Couldn't save your changes",
    );
    expect(textInput(tree).props.value).toBe('What I write now');
    expect(onSaved).not.toHaveBeenCalled();
  });

  it('hands over a save that lands after it was left, without closing what is open now', async () => {
    const answer = deferred<MyReflection>();
    mockInteractions.updateReflection.mockReturnValue(answer.promise);
    const {tree, onSaved, onDone, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    act(() => tree.unmount());
    await act(async () => answer.resolve(saved));
    expect(onSaved).toHaveBeenCalledWith(saved);
    expect(onDone).not.toHaveBeenCalled();
  });

  it('shows no error for a save that failed after it was left', async () => {
    const answer = deferred<MyReflection>();
    mockInteractions.updateReflection.mockReturnValue(answer.promise);
    const {tree, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    act(() => tree.unmount());
    await act(async () => answer.reject(new ReflectActionError('timeout')));
    expect(showToast).not.toHaveBeenCalled();
  });

  it('closes for another account and drops the answer to its save', async () => {
    const answer = deferred<MyReflection>();
    mockInteractions.updateReflection.mockReturnValue(answer.promise);
    const {onSaved, onDone, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    await act(async () => signIn('account-2'));
    expect(onDone).toHaveBeenCalledTimes(1);
    await act(async () => answer.resolve(saved));
    expect(onSaved).not.toHaveBeenCalled();
    expect(qfReflectUpdated).not.toHaveBeenCalled();
    expect(onDone).toHaveBeenCalledTimes(1);
  });
});
