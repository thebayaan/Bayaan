// @ai-generated
/**
 * The reflection views that talk to QuranReflect: comments hide authors
 * blocked on this device (never the reader's own) and show the Quran ID
 * sign-in card when the session lacks the scopes; the report form needs a
 * note for "Something else"; writing posts the verse and says it awaits
 * review.
 */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockInteractions = {
  listComments: jest.fn(),
  addComment: jest.fn(),
  deleteComment: jest.fn(),
  createReflection: jest.fn(),
  reportReflection: jest.fn(),
};
let mockStatus = 'authenticated';

jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/reflections/reflectionInteractions', () => {
  const actual = jest.requireActual(
    '@/services/reflections/reflectionInteractions',
  );
  // A getter: this factory runs before the test's own constants exist.
  return Object.defineProperty({...actual}, 'reflectionInteractions', {
    get: () => mockInteractions,
  });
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
    author: {id: `id-${handle}`, name: handle, handle, verified: false},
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
    expect(mockInteractions.addComment).toHaveBeenCalledWith('10023', 'Salam');
    expect(qfReflectCommentCreated).toHaveBeenCalledWith('9', '10023');
    const shown = texts(tree);
    expect(shown.indexOf('Comment by me')).toBeLessThan(
      shown.indexOf('Comment by friend'),
    );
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
});
