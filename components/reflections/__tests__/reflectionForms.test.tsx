// @ai-generated
/**
 * The reflection views that talk to QuranReflect: comments hide authors
 * blocked on this device (never the reader's own) and show the Quran ID
 * sign-in card when the session lacks the scopes; the report form needs a
 * note for "Something else"; writing posts the verse and says it awaits
 * review. Every write is sent once per press, with one Idempotency-Key per
 * text, so a retry after a timeout cannot post twice; while the session is
 * still being restored, the views wait.
 */
import React from 'react';
import {Alert, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockInteractions = {
  listComments: jest.fn(),
  addComment: jest.fn(),
  deleteComment: jest.fn(),
  createReflection: jest.fn(),
  reportReflection: jest.fn(),
  reportComment: jest.fn(),
};
let mockStatus = 'authenticated';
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
jest.mock('@/store/bayaanAuthStore', () => ({
  useBayaanAuthStore: (select: (state: {status: string}) => unknown) =>
    select({status: mockStatus}),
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

import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {useReflectionBlocksStore} from '@/store/reflectionBlocksStore';
import {showToast} from '@/utils/toastUtils';
import {
  qfReflectCommentCreated,
  qfReflectCreated,
} from '@/services/analytics/qf/qfReflectEvents';
import {ReflectionComments} from '../ReflectionComments';
import {ReflectionReportForm, reportIsComplete} from '../ReflectionReportForm';
import {WriteReflectionForm} from '../WriteReflectionForm';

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
  mockStatus = 'authenticated';
  mockKeys = 0;
  act(() => useReflectionBlocksStore.setState({blocked: []}));
});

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
    mockStatus = 'signedOut';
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

  it('keeps the draft and its key after a timeout, so sending again cannot post twice', async () => {
    mockInteractions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(showToast).toHaveBeenCalledWith(
      "Couldn't confirm your comment was posted",
      "It may already be posted. Sending it again won't post it twice.",
      'error',
    );
    expect(textInput(tree).props.value).toBe('Salam');
    await act(async () => {
      await pressText(tree, 'Send');
    });
    expect(mockInteractions.addComment.mock.calls).toEqual([
      ['10023', 'Salam', 'key-1'],
      ['10023', 'Salam', 'key-1'],
    ]);
    expect(textInput(tree).props.value).toBe('');
  });

  it('gives a changed text a new key', async () => {
    mockInteractions.addComment
      .mockRejectedValueOnce(new ReflectActionError('timeout'))
      .mockResolvedValueOnce(comment('9', 'me', true));
    const tree = await commentsReady();
    await act(async () => {
      await pressText(tree, 'Send');
    });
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
    mockStatus = 'initializing';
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
    await act(async () => {
      await pressText(tree, 'Post');
    });
    expect(mockInteractions.createReflection.mock.calls).toEqual([
      ['2:255', 'Long enough text', 'key-1'],
      ['2:255', 'Long enough text', 'key-1'],
    ]);
    expect(qfReflectCreated).toHaveBeenCalledTimes(1);
  });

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
    mockStatus = 'initializing';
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
