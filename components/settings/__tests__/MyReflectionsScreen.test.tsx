// @ai-generated
/**
 * Settings → My reflections: the reader's own reflections with their review
 * status, loaded page by page; each can be edited (in the reflection sheet)
 * and deleted. The screen lives in app/, so its test lives here.
 */
import React from 'react';
import {Alert, AppState, Text} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

const mockInteractions = {
  getMyReflections: jest.fn(),
  deleteReflection: jest.fn(),
};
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
}));
jest.mock('@/services/analytics/qf/qfReflectEvents', () => ({
  qfReflectEditClicked: jest.fn(),
}));
jest.mock('@/components/reflections/useReflectionDraft', () => ({
  forgetPostedReflection: jest.fn(),
}));
jest.mock('@/components/reflections/ReflectionSignInCard', () => {
  const {Text: MockText} = jest.requireActual('react-native');
  return {
    ReflectionSignInCard: ({
      reason,
      messages,
    }: {
      reason: string;
      messages: Record<string, string>;
    }) => <MockText>{messages[reason]}</MockText>,
  };
});
jest.mock('@shopify/flash-list', () => {
  const ReactActual = jest.requireActual('react');
  return {
    FlashList: (props: {
      data: {id: string}[];
      renderItem: (info: {item: unknown}) => React.ReactNode;
      ListEmptyComponent: React.ReactNode;
      ListFooterComponent: React.ReactNode;
    }) =>
      ReactActual.createElement(
        ReactActual.Fragment,
        null,
        props.data.length === 0 ? props.ListEmptyComponent : null,
        props.data.map(item =>
          ReactActual.createElement(
            ReactActual.Fragment,
            {key: item.id},
            props.renderItem({item}),
          ),
        ),
        props.ListFooterComponent,
      ),
  };
});
jest.mock('react-native-actions-sheet', () => ({
  SheetManager: {show: jest.fn()},
}));
jest.mock('@/hooks/useBottomInset', () => ({useBottomInset: () => 0}));
jest.mock('@/hooks/useTheme', () => ({
  useTheme: () => ({
    theme: {
      colors: {
        text: '#111111',
        textSecondary: '#555555',
        background: '#ffffff',
      },
    },
  }),
}));
jest.mock('@expo/vector-icons', () => ({Feather: () => null}));
jest.mock('@/components/Icons', () => ({HeartIcon: () => null}));

import {FlashList} from '@shopify/flash-list';
import {SheetManager} from 'react-native-actions-sheet';
import {forgetPostedReflection} from '@/components/reflections/useReflectionDraft';
import MyReflectionsScreen from '@/app/(tabs)/(d.settings)/my-reflections';
import {qfReflectEditClicked} from '@/services/analytics/qf/qfReflectEvents';
import {
  ReflectActionError,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';

function reflection(
  id: string,
  overrides: Partial<MyReflection> = {},
): MyReflection {
  return {
    id,
    body: `Reflection ${id}`,
    ranges: [{surah: 2, from: 255, to: 255}],
    visibility: 'public',
    status: 'published',
    language: 'en',
    likesCount: 1204,
    commentsCount: 3,
    createdAt: '2026-12-01T12:00:00.000Z',
    updatedAt: '2026-12-01T12:00:00.000Z',
    ...overrides,
  };
}

const page = (reflections: MyReflection[], pages = 1) => ({
  reflections,
  pages,
});

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>(res => {
    resolve = res;
  });
  return {promise, resolve};
}

function signIn(accountId: string) {
  useBayaanAuthStore.setState({
    status: 'authenticated',
    profile: {accountId} as never,
  });
}

const mounted: TestRenderer.ReactTestRenderer[] = [];

async function render() {
  let tree!: TestRenderer.ReactTestRenderer;
  await act(async () => {
    tree = TestRenderer.create(<MyReflectionsScreen />);
  });
  mounted.push(tree);
  const texts = () =>
    tree.root
      .findAll(node => node.type === Text)
      .map(node => [node.props.children].flat().join(''));
  return {
    texts,
    /** The bodies listed, in order. */
    bodies: () => texts().filter(text => text.startsWith('Reflection ')),
    /** Presses the nth button with this text. */
    press: (label: string, index = 0) =>
      act(async () => {
        let node: TestRenderer.ReactTestInstance | null = tree.root.findAll(
          item => item.type === Text && item.props.children === label,
        )[index];
        while (node && typeof node.props.onPress !== 'function') {
          node = node.parent;
        }
        if (!node) throw new Error(`nothing to press for ${label}`);
        node.props.onPress();
      }),
    list: () => tree.root.findByType(FlashList).props,
    pull: () =>
      act(async () => {
        tree.root.findByType(FlashList).props.onRefresh?.();
      }),
  };
}

/** What the page handed the edit sheet the last time it opened. */
function editPayload() {
  const calls = jest.mocked(SheetManager.show).mock.calls;
  return (calls[calls.length - 1][1] as {payload: unknown}).payload as {
    mode: string;
    reflection: MyReflection;
    onSaved: (saved: MyReflection | null) => void;
  };
}

let alert: jest.SpyInstance;
/** Presses the destructive button of the last alert. */
const confirm = () => act(async () => alert.mock.calls.at(-1)[2][1].onPress());

beforeEach(() => {
  jest.clearAllMocks();
  mockInteractions.getMyReflections.mockReset();
  mockInteractions.deleteReflection.mockReset();
  alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
  act(() => signIn('account-1'));
});

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
  alert.mockRestore();
});

describe('My reflections', () => {
  it('shows each reflection with its verses, status, date and counts', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(
      page([
        reflection('1', {
          status: 'under_review',
          ranges: [
            {surah: 2, from: 255, to: 257},
            {surah: 112, from: 1, to: 1},
          ],
        }),
        reflection('2', {visibility: 'members', ranges: []}),
        reflection('3', {status: 'hidden'}),
      ]),
    );
    const {texts} = await render();
    const shown = texts();
    expect(shown.slice(0, shown.indexOf('Reflection 1') + 3)).toEqual([
      'Al-Baqarah 2:255-257',
      'Al-Ikhlas 112:1',
      'Under review',
      'Dec 1, 2026',
      'Reflection 1',
      '1,204',
      '3',
    ]);
    expect(shown).toEqual(
      expect.arrayContaining(['Published', 'Group members only', 'Hidden']),
    );
    expect(shown.filter(text => text === 'Group members only')).toHaveLength(1);
  });

  it('says so when there are none', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(page([], 0));
    const {texts} = await render();
    expect(texts()).toEqual(["You haven't written any reflections yet."]);
  });

  it('shows an error with Try again', async () => {
    mockInteractions.getMyReflections.mockRejectedValueOnce(
      new ReflectActionError('unavailable', 404),
    );
    const {texts, bodies, press} = await render();
    expect(texts()).toContain("Couldn't load your reflections.");
    mockInteractions.getMyReflections.mockResolvedValue(
      page([reflection('1')]),
    );
    await press('Try again');
    expect(bodies()).toEqual(['Reflection 1']);
  });

  it('asks a signed-out reader, and one without the QuranReflect permission, to sign in', async () => {
    mockInteractions.getMyReflections.mockRejectedValue(
      new ReflectActionError('scope_required', 403),
    );
    const {texts} = await render();
    expect(texts()).toEqual(['Sign in again to see your reflections.']);
    await act(async () =>
      useBayaanAuthStore.setState({status: 'signed_out', profile: null}),
    );
    expect(texts()).toEqual(['Sign in with Quran ID to see your reflections.']);
    expect(mockInteractions.getMyReflections).toHaveBeenCalledTimes(1);
  });

  it('waits while the session is still being restored', async () => {
    act(() =>
      useBayaanAuthStore.setState({status: 'initializing', profile: null}),
    );
    const {texts} = await render();
    expect(texts()).toEqual([]);
    expect(mockInteractions.getMyReflections).not.toHaveBeenCalled();
  });

  it('loads page after page, listing each reflection once', async () => {
    mockInteractions.getMyReflections
      .mockResolvedValueOnce(page([reflection('1'), reflection('2')], 3))
      // A page may hold none; one written since moves an old one here.
      .mockResolvedValueOnce(page([], 3))
      .mockResolvedValueOnce(page([reflection('2'), reflection('3')], 3));
    const {texts, bodies, press} = await render();
    await press('Show more');
    await press('Show more');
    expect(
      mockInteractions.getMyReflections.mock.calls.map(call => call[0]),
    ).toEqual([1, 2, 3]);
    expect(bodies()).toEqual(['Reflection 1', 'Reflection 2', 'Reflection 3']);
    expect(texts()).not.toContain('Show more');
  });

  it('offers the next page, not "none yet", when the first one holds none', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(page([], 2));
    const {texts} = await render();
    expect(texts()).toEqual(['Show more']);
  });

  it('refreshes on a pull, and keeps the list when that fails', async () => {
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1')]),
    );
    const {bodies, list, pull} = await render();
    const answer = deferred<ReturnType<typeof page>>();
    mockInteractions.getMyReflections.mockReturnValueOnce(answer.promise);
    await pull();
    expect(list().refreshing).toBe(true);
    expect(bodies()).toEqual(['Reflection 1']);
    await act(async () =>
      answer.resolve(page([reflection('2'), reflection('1')])),
    );
    expect(list().refreshing).toBe(false);
    expect(bodies()).toEqual(['Reflection 2', 'Reflection 1']);

    const offline = new ReflectActionError('network');
    mockInteractions.getMyReflections.mockRejectedValueOnce(offline);
    await pull();
    expect(bodies()).toEqual(['Reflection 2', 'Reflection 1']);
    expect(showReflectActionFailure).toHaveBeenCalledWith(
      offline,
      "Couldn't load your reflections.",
    );
  });

  it('offers no Edit where saving plain text would lose something, and Delete always', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(
      page([
        reflection('1', {editable: false}),
        reflection('2', {editable: true}),
        // A backend that does not say.
        reflection('3'),
      ]),
    );
    const {texts} = await render();
    const actions = texts().filter(text => ['Edit', 'Delete'].includes(text));
    expect(actions).toEqual(['Delete', 'Edit', 'Delete', 'Edit', 'Delete']);
  });

  it('opens the edit form and shows the saved text and status in place', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(
      page([reflection('1'), reflection('2')]),
    );
    const {texts, bodies, press} = await render();
    await press('Edit', 1);
    expect(qfReflectEditClicked).toHaveBeenCalledWith('2', 'reflections_mine');
    const {mode, reflection: edited, onSaved} = editPayload();
    expect([mode, edited.id]).toEqual(['edit', '2']);
    await act(async () =>
      onSaved(
        reflection('2', {body: 'Reflection 2, edited', status: 'under_review'}),
      ),
    );
    expect(bodies()).toEqual(['Reflection 1', 'Reflection 2, edited']);
    expect(texts()).toContain('Under review');
    expect(mockInteractions.getMyReflections).toHaveBeenCalledTimes(1);
  });

  it('loads the list again when the saved reflection could not be read', async () => {
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1')]),
    );
    const {bodies, press} = await render();
    await press('Edit');
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1', {body: 'Reflection 1, edited'})]),
    );
    await act(async () => editPayload().onSaved(null));
    expect(bodies()).toEqual(['Reflection 1, edited']);
  });

  it('drops a refresh on its way when an edit is saved: it may show the old text', async () => {
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1')]),
    );
    const {bodies, press, list, pull} = await render();
    await press('Edit');
    const answer = deferred<ReturnType<typeof page>>();
    mockInteractions.getMyReflections.mockReturnValueOnce(answer.promise);
    await pull();
    await act(async () =>
      editPayload().onSaved(reflection('1', {body: 'Reflection 1, edited'})),
    );
    expect(list().refreshing).toBe(false);
    await act(async () => answer.resolve(page([reflection('1')])));
    expect(bodies()).toEqual(['Reflection 1, edited']);
  });

  it('deletes after asking, then asks again for the page the rest moved up to', async () => {
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1'), reflection('2')], 2),
    );
    mockInteractions.deleteReflection.mockResolvedValue(undefined);
    const {bodies, press} = await render();
    await press('Delete');
    expect(alert.mock.calls[0].slice(0, 2)).toEqual([
      'Delete this reflection?',
      'It will be deleted from QuranReflect.',
    ]);
    expect(mockInteractions.deleteReflection).not.toHaveBeenCalled();
    await confirm();
    expect(mockInteractions.deleteReflection).toHaveBeenCalledWith('1');
    expect(bodies()).toEqual(['Reflection 2']);

    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('2'), reflection('3')], 1),
    );
    await press('Show more');
    expect(mockInteractions.getMyReflections).toHaveBeenLastCalledWith(1);
    expect(bodies()).toEqual(['Reflection 2', 'Reflection 3']);
  });

  it('skips none after deleting more than a page of them', async () => {
    const all = Array.from({length: 35}, (_, index) => reflection(`${index}`));
    const server = [...all];
    mockInteractions.getMyReflections.mockImplementation(async asked =>
      page(
        server.slice((asked - 1) * 10, asked * 10),
        Math.ceil(server.length / 10),
      ),
    );
    mockInteractions.deleteReflection.mockImplementation(async id => {
      server.splice(
        server.findIndex(item => item.id === id),
        1,
      );
    });
    const {texts, bodies, press} = await render();
    await press('Show more');
    for (let deleted = 0; deleted < 11; deleted += 1) {
      await press('Delete');
      await confirm();
    }
    while (texts().includes('Show more')) await press('Show more');
    expect(bodies()).toEqual(server.map(item => item.body));
    expect(server).toHaveLength(24);
  });

  it('lets the text of a deleted or rewritten reflection be posted anew', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(
      page([reflection('1')]),
    );
    mockInteractions.deleteReflection.mockResolvedValue(undefined);
    const {press} = await render();
    await press('Edit');
    await act(async () =>
      editPayload().onSaved(reflection('1', {body: 'Reflection new'})),
    );
    expect(forgetPostedReflection).toHaveBeenLastCalledWith(
      '2:255',
      expect.objectContaining({id: '1', body: 'Reflection 1'}),
      undefined,
    );
    await press('Delete');
    await confirm();
    expect(forgetPostedReflection).toHaveBeenLastCalledWith(
      '2:255',
      expect.objectContaining({id: '1', body: 'Reflection new'}),
      // Who deleted it.
      'account-1',
    );
  });

  describe('when the reader comes back', () => {
    const addEventListener = AppState.addEventListener as jest.Mock;
    const appState = AppState as unknown as {currentState: string};
    async function comeBack() {
      for (const next of ['background', 'active']) {
        await act(async () => {
          appState.currentState = next;
          addEventListener.mock.calls
            .filter(([type]) => type === 'change')
            .forEach(([, listener]) => listener(next));
        });
      }
    }

    it('shows what changed elsewhere, and keeps the pages already loaded', async () => {
      const first = Array.from({length: 20}, (_, index) =>
        reflection(`${index + 1}`),
      );
      mockInteractions.getMyReflections
        .mockResolvedValueOnce(page(first, 2))
        .mockResolvedValueOnce(page([reflection('21')], 2));
      const {bodies, list, press} = await render();
      expect(mockInteractions.getMyReflections).toHaveBeenCalledTimes(1);
      await press('Show more');
      const edited = [
        reflection('1', {body: 'Reflection edited elsewhere'}),
        ...first.slice(1),
      ];
      mockInteractions.getMyReflections.mockResolvedValueOnce(page(edited, 2));
      await comeBack();
      expect(list().refreshing).toBe(false);
      expect(bodies()).toHaveLength(21);
      expect(bodies()[0]).toBe('Reflection edited elsewhere');

      // One written elsewhere starts the list over from it.
      mockInteractions.getMyReflections.mockResolvedValueOnce(
        page([reflection('22'), ...edited.slice(0, 19)], 2),
      );
      await comeBack();
      expect(bodies()).toHaveLength(20);
      expect(bodies()[0]).toBe('Reflection 22');
    });

    it('keeps the list, without a message, when that fails, and an edit saved meanwhile', async () => {
      mockInteractions.getMyReflections.mockResolvedValueOnce(
        page([reflection('1')]),
      );
      const {bodies, press} = await render();
      mockInteractions.getMyReflections.mockRejectedValueOnce(
        new ReflectActionError('network'),
      );
      await comeBack();
      expect(bodies()).toEqual(['Reflection 1']);
      expect(showReflectActionFailure).not.toHaveBeenCalled();

      const old = deferred<ReturnType<typeof page>>();
      mockInteractions.getMyReflections.mockReturnValueOnce(old.promise);
      await press('Edit');
      await comeBack();
      await act(async () =>
        editPayload().onSaved(reflection('1', {body: 'Reflection new'})),
      );
      await act(async () => old.resolve(page([reflection('1')])));
      expect(bodies()).toEqual(['Reflection new']);
    });

    it('goes on to the next page when a refresh already left out a deleted one', async () => {
      mockInteractions.getMyReflections.mockResolvedValueOnce(
        page([reflection('1'), reflection('2')], 2),
      );
      const gone = deferred<void>();
      mockInteractions.deleteReflection.mockReturnValueOnce(gone.promise);
      const {bodies, press} = await render();
      await press('Delete');
      await confirm();
      mockInteractions.getMyReflections.mockResolvedValueOnce(
        page([reflection('2'), reflection('3')], 2),
      );
      await comeBack();
      await act(async () => gone.resolve());
      expect(bodies()).toEqual(['Reflection 2', 'Reflection 3']);
      mockInteractions.getMyReflections.mockResolvedValueOnce(
        page([reflection('4')], 2),
      );
      await press('Show more');
      expect(mockInteractions.getMyReflections).toHaveBeenLastCalledWith(2);
    });

    it('tries again after an error', async () => {
      mockInteractions.getMyReflections
        .mockRejectedValueOnce(new ReflectActionError('network'))
        .mockResolvedValueOnce(page([reflection('1')]));
      const {bodies} = await render();
      await comeBack();
      expect(bodies()).toEqual(['Reflection 1']);
    });
  });

  it('keeps a reflection QuranReflect did not delete, and says so', async () => {
    mockInteractions.getMyReflections.mockResolvedValue(
      page([reflection('1')]),
    );
    const refused = new ReflectActionError('forbidden', 403);
    mockInteractions.deleteReflection.mockRejectedValue(refused);
    const {bodies, press} = await render();
    await press('Delete');
    await confirm();
    expect(bodies()).toEqual(['Reflection 1']);
    expect(showReflectActionFailure).toHaveBeenCalledWith(
      refused,
      "Couldn't delete the reflection",
    );
  });

  it('starts over for another account and drops answers for the previous one', async () => {
    mockInteractions.getMyReflections.mockResolvedValueOnce(
      page([reflection('1')], 2),
    );
    const {bodies, press} = await render();
    const late = deferred<ReturnType<typeof page>>();
    mockInteractions.getMyReflections
      .mockReturnValueOnce(late.promise)
      .mockResolvedValueOnce(page([reflection('7')]));
    await press('Show more');
    await act(async () => signIn('account-2'));
    expect(bodies()).toEqual(['Reflection 7']);
    await act(async () => late.resolve(page([reflection('2')], 2)));
    expect(bodies()).toEqual(['Reflection 7']);
  });
});
