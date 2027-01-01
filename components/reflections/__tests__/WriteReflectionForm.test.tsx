// @ai-generated
/**
 * Writing a reflection: it posts the verse and says it awaits review. A
 * reflection is sent once per press, with one Idempotency-Key per text; one
 * whose outcome is unknown locks, so a retry cannot post twice, and editing
 * it asks first. While the session is still being restored, the form waits.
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
import {showToast} from '@/utils/toastUtils';
import {qfReflectCreated} from '@/services/analytics/qf/qfReflectEvents';
import {useReflectionDraftsStore} from '@/store/reflectionDraftsStore';
import {forgetHeldIdempotencyKeys} from '../idempotencyKeys';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {
  discardReflectionDraft,
  forgetPostedReflection,
} from '../useReflectionDraft';
import {WriteReflectionForm} from '../WriteReflectionForm';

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
  act(() => useReflectionDraftsStore.setState({drafts: {}}));
});

describe('WriteReflectionForm', () => {
  it('posts the verse and says QuranReflect reviews it first', async () => {
    interactions.createReflection.mockResolvedValue({id: '555'});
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
    expect(interactions.createReflection).toHaveBeenCalledWith(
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
    expect(interactions.createReflection).not.toHaveBeenCalled();
  });

  it('shows the sign-in card when posting needs the new scopes', async () => {
    interactions.createReflection.mockRejectedValue(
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
    interactions.createReflection.mockImplementation(
      () => new Promise(resolve => (release = resolve)),
    );
    const tree = await writeReady();
    await act(async () => {
      pressText(tree, 'Post');
      pressText(tree, 'Post');
    });
    await act(async () => release({id: '555'}));
    expect(interactions.createReflection).toHaveBeenCalledTimes(1);
  });

  it('says a timed-out post may be posted, and posts it again with the same key', async () => {
    interactions.createReflection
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
    expect(interactions.createReflection.mock.calls).toEqual([
      ['2:255', 'Long enough text', 'key-1'],
      ['2:255', 'Long enough text', 'key-1'],
    ]);
    expect(qfReflectCreated).toHaveBeenCalledTimes(1);
  });

  it('says a resent post is still being checked, without a new key', async () => {
    interactions.createReflection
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
      interactions.createReflection.mock.calls.map(call => call[2]),
    ).toEqual(['key-1', 'key-1']);
  });

  // @ai-start
  it('after outcome_unknown offers only Edit anyway, which gives a new key', async () => {
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    interactions.createReflection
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
      interactions.createReflection.mock.calls.map(call => call[2]),
    ).toEqual(['key-1', 'key-2']);
  });
  // @ai-end

  // @ai-start
  it("clears the previous account's locked text for another account", async () => {
    interactions.createReflection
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
    interactions.createReflection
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
    interactions.createReflection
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
    interactions.createReflection
      .mockReset()
      .mockImplementationOnce(() => new Promise(() => undefined))
      .mockResolvedValue({id: '555'});
    const closed = await writeReady();
    await act(async () => {
      pressText(closed, 'Post');
    });
    act(() => closed.unmount());
    // Its draft opens as a text that may be posted already.
    const tree = await writeReady();
    await act(async () => {
      await pressText(tree, 'Send again');
    });
    expect(interactions.createReflection.mock.calls.map(c => c[2])).toEqual([
      'key-1',
      'key-1',
    ]);
  });

  it('keeps the key of a post whose answer is lost after the form closed', async () => {
    const answer = deferred<unknown>();
    interactions.createReflection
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
      await pressText(tree, 'Send again');
    });
    expect(interactions.createReflection).toHaveBeenLastCalledWith(
      '2:255',
      'Long enough text',
      'key-1',
    );
  });
  // @ai-end

  // @ai-start
  describe('the draft saved on the device', () => {
    const draft = (accountId = 'account-1') =>
      useReflectionDraftsStore.getState().drafts[accountId]?.['2:255'];

    async function openForm() {
      return render(
        <WriteReflectionForm
          verseKey="2:255"
          label="2:255"
          surface="reflection_community"
          onDone={jest.fn()}
        />,
      );
    }

    /** The app is killed: only what is saved on the device is left. */
    function killApp(tree: Awaited<ReturnType<typeof openForm>>) {
      act(() => tree.unmount());
      forgetHeldIdempotencyKeys();
    }

    it('is there again after the app was killed', async () => {
      killApp(await writeReady());
      const tree = await openForm();
      expect(textInput(tree).props.value).toBe('Long enough text');
      expect(textInput(tree).props.editable).toBe(true);
      expect(texts(tree)).toContain('Post');
    });

    it('goes once the reflection is posted', async () => {
      interactions.createReflection.mockResolvedValue({id: '555'});
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(texts(tree)).toContain('Done');
      expect(draft()).toBeUndefined();
    });

    it('goes when the post goes through after the form closed and another account signed in', async () => {
      const answer = deferred<unknown>();
      interactions.createReflection
        .mockReset()
        .mockImplementationOnce(() => answer.promise);
      const tree = await writeReady();
      await act(async () => {
        pressText(tree, 'Post');
      });
      act(() => tree.unmount());
      await act(async () => signIn('account-2'));
      await act(async () => answer.resolve({id: '555'}));
      expect(draft()).toBeUndefined();
    });

    it.each([
      ['went through', null],
      ['has no known outcome', new ReflectActionError('timeout')],
    ])(
      'is not changed by a keyboard that commits after Post, when the post %s',
      async (_, failure) => {
        const answer = deferred<unknown>();
        interactions.createReflection
          .mockReset()
          .mockImplementationOnce(() => answer.promise);
        const tree = await writeReady();
        await act(async () => {
          pressText(tree, 'Post');
        });
        await act(async () => {
          textInput(tree).props.onChangeText('Long enough texts');
        });
        await act(async () =>
          failure ? answer.reject(failure) : answer.resolve({id: '555'}),
        );
        if (failure) {
          expect(draft()).toMatchObject({
            text: 'Long enough text',
            sent: {key: 'key-1'},
          });
        } else {
          expect(draft()).toBeUndefined();
        }
      },
    );

    it('goes when the reader discards a text that may be posted after their session ended', async () => {
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('timeout'));
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(draft()?.sent).toBeDefined();
      await act(async () => setStatus('signed_out'));
      act(() => discardReflectionDraft('2:255'));
      expect(draft()).toBeUndefined();
    });

    it('goes when the reader discards it', async () => {
      const tree = await writeReady();
      act(() => discardReflectionDraft('2:255'));
      expect(textInput(tree).props.value).toBe('');
      expect(draft()).toBeUndefined();
    });

    it('is never shown to another account, and is there for its own again', async () => {
      const tree = await writeReady();
      await act(async () => signIn('account-2'));
      expect(textInput(tree).props.value).toBe('');
      await act(async () => {
        textInput(tree).props.onChangeText('From the second account');
      });
      await act(async () => signIn('account-1'));
      expect(textInput(tree).props.value).toBe('Long enough text');
      act(() => discardReflectionDraft('2:255'));
      expect(draft('account-2')?.text).toBe('From the second account');
      // Signed out, nobody sees either.
      await act(async () => setStatus('signed_out'));
      expect(
        tree.root.findAll(
          node => typeof node.props.onChangeText === 'function',
        ),
      ).toEqual([]);
    });

    it('opens as one that may be posted when the app was killed while sending', async () => {
      interactions.createReflection
        .mockReset()
        .mockImplementationOnce(() => new Promise(() => undefined))
        .mockResolvedValue({id: '555'});
      const killed = await writeReady();
      await act(async () => {
        pressText(killed, 'Post');
      });
      killApp(killed);
      const tree = await openForm();
      expect(textInput(tree).props.value).toBe('Long enough text');
      expect(textInput(tree).props.editable).toBe(false);
      expect(texts(tree)).toContain(
        "It may already be posted. Posting it again won't post it twice.",
      );
      await act(async () => {
        await pressText(tree, 'Send again');
      });
      expect(
        interactions.createReflection.mock.calls.map(call => call[2]),
      ).toEqual(['key-1', 'key-1']);
      expect(draft()).toBeUndefined();
    });

    it('keeps the key after Edit anyway, for the same text only', async () => {
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('timeout'))
        .mockRejectedValueOnce(new ReflectActionError('rejected', 400))
        .mockResolvedValue({id: '555'});
      const killed = await writeReady();
      await act(async () => {
        await pressText(killed, 'Post');
      });
      killApp(killed);
      const tree = await openForm();
      await act(async () => pressText(tree, 'Edit anyway'));
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      expect(textInput(tree).props.editable).toBe(true);
      await act(async () => {
        await pressText(tree, 'Post');
      });
      await act(async () => {
        textInput(tree).props.onChangeText('Another long text');
      });
      await act(async () => {
        await pressText(tree, 'Post');
      });
      const keys = interactions.createReflection.mock.calls.map(c => c[2]);
      expect(keys[1]).toBe(keys[0]);
      expect(keys[2]).not.toBe(keys[0]);
    });

    it('keeps the key after Edit anyway when the app is killed before it is sent again', async () => {
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('timeout'))
        .mockResolvedValue({id: '555'});
      const killed = await writeReady();
      await act(async () => {
        await pressText(killed, 'Post');
      });
      await act(async () => pressText(killed, 'Edit anyway'));
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      killApp(killed);
      const tree = await openForm();
      expect(textInput(tree).props.editable).toBe(true);
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(
        interactions.createReflection.mock.calls.map(call => call[2]),
      ).toEqual(['key-1', 'key-1']);
      expect(draft()).toBeUndefined();
    });

    it('gets a new key once the backend has forgotten the one from before Edit anyway', async () => {
      interactions.createReflection
        .mockReset()
        .mockRejectedValue(new ReflectActionError('timeout'));
      killApp(await writeReady());
      const {markSent, unlock} = useReflectionDraftsStore.getState();
      const long = Date.now() - 8 * 24 * 60 * 60 * 1000;
      markSent('account-1', '2:255', {key: 'key-old', at: long});
      unlock('account-1', '2:255', {text: 'Long enough text', final: false});
      const tree = await openForm();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      // It may be posted, and its key can no longer tell: asked first.
      expect(interactions.createReflection).not.toHaveBeenCalled();
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      await act(async () => pressText(tree, 'Edit anyway'));
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(interactions.createReflection.mock.calls[0][2]).toBe('key-1');
      // The new attempt can be sent again, also after a restart.
      killApp(tree);
      expect(texts(await openForm())).toContain('Send again');
    });

    describe('when a reflection with its text is deleted or rewritten in My reflections', () => {
      const posted = (id = '41234') => ({
        id,
        body: 'Long enough text',
        createdAt: '2026-12-01T00:00:00.000Z',
      });
      const lost = async () => {
        interactions.createReflection
          .mockReset()
          .mockRejectedValue(new ReflectActionError('timeout'));
        const tree = await writeReady();
        await act(async () => {
          await pressText(tree, 'Post');
        });
        killApp(tree);
      };

      it('asks when no answer named the reflection it became', async () => {
        await lost();
        forgetPostedReflection('2:255', posted());
        const shown = texts(await openForm());
        expect(shown).not.toContain('Send again');
        expect(shown).toContain('Edit anyway');
      });

      it('asks in a form that is still open too', async () => {
        interactions.createReflection
          .mockReset()
          .mockRejectedValue(new ReflectActionError('timeout'));
        const tree = await writeReady();
        await act(async () => {
          await pressText(tree, 'Post');
        });
        act(() => forgetPostedReflection('2:255', posted()));
        await act(async () => {
          await pressText(tree, 'Send again');
        });
        expect(interactions.createReflection).toHaveBeenCalledTimes(1);
        expect(texts(tree)).toContain('Edit anyway');
        expect(texts(tree)).not.toContain('Send again');
      });

      it('settles it for the account that deleted it, whoever is signed in by then', async () => {
        await lost();
        await act(async () => signIn('account-2'));
        forgetPostedReflection('2:255', posted(), 'account-1');
        expect(
          useReflectionDraftsStore.getState().drafts['account-1']['2:255'].sent,
        ).toMatchObject({key: 'key-1', final: true});
        expect(
          useReflectionDraftsStore.getState().drafts['account-2'],
        ).toBeUndefined();
      });

      it('asks after Edit anyway too', async () => {
        await lost();
        const {unlock} = useReflectionDraftsStore.getState();
        unlock('account-1', '2:255', {text: 'Long enough text', final: false});
        forgetPostedReflection('2:255', posted());
        const tree = await openForm();
        await act(async () => {
          await pressText(tree, 'Post');
        });
        expect(interactions.createReflection).toHaveBeenCalledTimes(1);
        expect(texts(tree)).toContain('Edit anyway');
        expect(texts(tree)).not.toContain('Send again');
      });

      it('still asks after a restart', async () => {
        await lost();
        const {unlock} = useReflectionDraftsStore.getState();
        unlock('account-1', '2:255', {text: 'Long enough text', final: false});
        forgetPostedReflection('2:255', posted());
        forgetHeldIdempotencyKeys();
        const tree = await openForm();
        await act(async () => {
          await pressText(tree, 'Post');
        });
        expect(interactions.createReflection).toHaveBeenCalledTimes(1);
        expect(texts(tree)).toContain('Edit anyway');
      });

      it.each([
        [
          'is a new one again when the answer named the removed one',
          '555',
          'key-2',
        ],
        ['keeps its key when the answer named another one', '41234', 'key-1'],
      ])('%s', async (_name, removed, key) => {
        const answer = deferred<unknown>();
        interactions.createReflection
          .mockReset()
          .mockImplementationOnce(() => answer.promise)
          .mockResolvedValue({id: '556'});
        const closed = await writeReady();
        await act(async () => {
          pressText(closed, 'Post');
        });
        act(() => closed.unmount());
        await act(async () => answer.resolve({id: '555'}));
        forgetPostedReflection('2:255', posted(removed));
        const tree = await writeReady();
        await act(async () => {
          await pressText(tree, 'Post');
        });
        expect(interactions.createReflection.mock.calls[1][2]).toBe(key);
      });
    });

    it('stays unknown for good when that became known while a second try was refused', async () => {
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('timeout'));
      const again = deferred<unknown>();
      interactions.createReflection.mockImplementationOnce(() => again.promise);
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      await act(async () => {
        pressText(tree, 'Send again');
      });
      const {markSent} = useReflectionDraftsStore.getState();
      act(() =>
        markSent('account-1', '2:255', {...draft()!.sent!, final: true}),
      );
      await act(async () =>
        again.reject(new ReflectActionError('rate_limited', 429)),
      );
      expect(draft()?.sent).toMatchObject({key: 'key-1', final: true});
    });

    it('counts the age of a key from the send after a refused one', async () => {
      const now = jest.spyOn(Date, 'now').mockReturnValue(1000);
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('rate_limited', 429))
        .mockRejectedValueOnce(new ReflectActionError('timeout'));
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      now.mockReturnValue(5000);
      await act(async () => {
        await pressText(tree, 'Post');
      });
      now.mockRestore();
      expect(draft()?.sent).toEqual({key: 'key-1', at: 5000});
    });

    it('stays marked when an earlier send is refused while a later one runs', async () => {
      const first = deferred<unknown>();
      const second = deferred<unknown>();
      interactions.createReflection
        .mockReset()
        .mockImplementationOnce(() => first.promise)
        .mockImplementationOnce(() => second.promise);
      const closed = await writeReady();
      await act(async () => {
        pressText(closed, 'Post');
      });
      act(() => closed.unmount());
      const tree = await openForm();
      await act(async () => {
        pressText(tree, 'Send again');
      });
      await act(async () =>
        first.reject(new ReflectActionError('rate_limited', 429)),
      );
      expect(draft()?.sent).toMatchObject({key: 'key-1'});
      await act(async () => second.reject(new ReflectActionError('timeout')));
      expect(draft()?.sent).toMatchObject({key: 'key-1'});
    });

    it('counts the age of a key from its first send, also when it is sent again', async () => {
      const DAY = 24 * 60 * 60 * 1000;
      const now = jest.spyOn(Date, 'now').mockReturnValue(100 * DAY);
      interactions.createReflection
        .mockReset()
        .mockRejectedValue(new ReflectActionError('timeout'));
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      now.mockReturnValue(105 * DAY);
      await act(async () => {
        await pressText(tree, 'Send again');
      });
      expect(draft()?.sent).toMatchObject({key: 'key-1', at: 100 * DAY});
      killApp(tree);
      now.mockReturnValue(107 * DAY);
      expect(texts(await openForm())).not.toContain('Send again');
      now.mockRestore();
    });

    it('stays, on the screen and on the device, when an hourly limit refuses it', async () => {
      const limit = new ReflectActionError('rate_limited', 429, 3_541_000);
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(limit)
        .mockResolvedValue({id: '555'});
      const refused = await writeReady();
      await act(async () => {
        await pressText(refused, 'Post');
      });
      expect(showReflectActionFailure).toHaveBeenLastCalledWith(
        limit,
        expect.any(String),
      );
      expect(textInput(refused).props.value).toBe('Long enough text');
      expect(textInput(refused).props.editable).toBe(true);
      // An hour later, in a new session.
      killApp(refused);
      const tree = await openForm();
      expect(textInput(tree).props.value).toBe('Long enough text');
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(texts(tree)).toContain('Done');
    });

    it('stays unlocked after a refusal, and locked after one of a second try', async () => {
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('rejected', 400))
        .mockRejectedValueOnce(new ReflectActionError('timeout'))
        .mockRejectedValueOnce(new ReflectActionError('rate_limited', 429));
      const tree = await writeReady();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(draft()?.sent).toBeUndefined();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      await act(async () => {
        await pressText(tree, 'Send again');
      });
      // The first try may still have gone through.
      expect(draft()?.sent?.key).toBe('key-1');
      expect(textInput(tree).props.editable).toBe(false);
    });

    it.each([
      ['the backend no longer knows the outcome', 0, true],
      ['its key is too old for the backend to know', 6.5, undefined],
    ])('offers no second send when %s', async (_name, daysAgo, final) => {
      useReflectionDraftsStore.setState({
        drafts: {
          'account-1': {
            '2:255': {
              text: 'Long enough text',
              updatedAt: 1,
              sent: {
                key: 'old-key',
                at: Date.now() - daysAgo * 24 * 60 * 60 * 1000,
                final,
              },
            },
          },
        },
      });
      const alert = jest
        .spyOn(Alert, 'alert')
        .mockImplementation(() => undefined);
      interactions.createReflection.mockReset().mockResolvedValue({id: '555'});
      const tree = await openForm();
      expect(texts(tree)).not.toContain('Send again');
      await act(async () => pressText(tree, 'Edit anyway'));
      await act(async () => {
        alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!
          .onPress!();
      });
      alert.mockRestore();
      await act(async () => {
        await pressText(tree, 'Post');
      });
      expect(interactions.createReflection).toHaveBeenCalledWith(
        '2:255',
        'Long enough text',
        'key-1',
      );
    });

    it('is remembered as unknown for good once the backend says so', async () => {
      interactions.createReflection
        .mockReset()
        .mockRejectedValueOnce(new ReflectActionError('outcome_unknown', 409));
      const killed = await writeReady();
      await act(async () => {
        await pressText(killed, 'Post');
      });
      killApp(killed);
      const tree = await openForm();
      expect(texts(tree)).not.toContain('Send again');
      expect(texts(tree)).toContain('Edit anyway');
    });
  });
  // @ai-end

  it('counts a post saved without an id as posted, with no event', async () => {
    interactions.createReflection.mockResolvedValue({id: null});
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
