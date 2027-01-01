// @ai-generated
/**
 * What the tests of the QuranReflect forms (comments, writing, edits, reports)
 * share: their mocked edges, and how a test signs in, types and presses.
 *
 * Wire the mocks from a test file with a `mock`-prefixed import, before the
 * modules that use them:
 *
 *   import * as mockForms from '@/test-utils/reflectionForms';
 *   jest.mock('@/services/reflections/reflectSignIn', () => mockForms.signInModule);
 */
import React from 'react';
import {Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

export const interactions = {
  listComments: jest.fn(),
  addComment: jest.fn(),
  deleteComment: jest.fn(),
  updateComment: jest.fn(),
  createReflection: jest.fn(),
  updateReflection: jest.fn(),
  reportReflection: jest.fn(),
  reportComment: jest.fn(),
};

let keys = 0;
/** Counts Idempotency-Keys from `key-1` again. */
export function resetKeys() {
  keys = 0;
}

/** The real module, with the calls above and keys a test can name. */
export function interactionsModule() {
  return {
    ...jest.requireActual('@/services/reflections/reflectionInteractions'),
    newIdempotencyKey: () => `key-${++keys}`,
    reflectionInteractions: interactions,
  };
}

export const signInModule = {
  showReflectActionFailure: jest.fn(),
  signInWithQuranId: jest.fn(async () => false),
};

export const signInCardModule = {
  ReflectionSignInCard: ({
    reason,
    messages,
  }: {
    reason: string;
    messages: Record<string, string>;
  }) => <Text testID={`sign-in-${reason}`}>{messages[reason]}</Text>,
};

export const eventsModule = {
  qfReflectCommentCreated: jest.fn(),
  qfReflectCreated: jest.fn(),
  qfReflectUpdated: jest.fn(),
};

export const themeModule = {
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
};

export function signIn(accountId: string) {
  useBayaanAuthStore.setState({
    status: 'authenticated',
    profile: {accountId} as never,
  });
}

export function setStatus(status: 'signed_out' | 'initializing') {
  useBayaanAuthStore.setState({status, profile: null});
}

/** A comment on the reflection `10023`. */
export function comment(id: string, handle: string, isOwn = false) {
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

/** A promise the test settles itself. */
export function deferred<T>() {
  let resolve!: (value: T) => void;
  let reject!: (error: unknown) => void;
  const promise = new Promise<T>((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return {promise, resolve, reject};
}

export function texts(tree: TestRenderer.ReactTestRenderer): string[] {
  return tree.root
    .findAll(node => node.type === Text)
    .map(node => [node.props.children].flat().join(''));
}

const mounted: TestRenderer.ReactTestRenderer[] = [];

export async function render(
  element: Parameters<typeof TestRenderer.create>[0],
) {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(element);
  });
  mounted.push(tree);
  return tree;
}

/** For `afterEach`: closes what the test left open. */
export function unmountAll() {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
}

/** The form's text box. */
export function textInput(tree: TestRenderer.ReactTestRenderer) {
  return tree.root.findAll(
    node => typeof node.props.onChangeText === 'function',
  )[0];
}

export function pressText(tree: TestRenderer.ReactTestRenderer, label: string) {
  const text = tree.root.find(
    node => node.type === Text && node.props.children === label,
  );
  let node: TestRenderer.ReactTestInstance | null = text;
  while (node && typeof node.props.onPress !== 'function') node = node.parent;
  if (!node) throw new Error(`nothing to press for ${label}`);
  return node.props.onPress();
}
