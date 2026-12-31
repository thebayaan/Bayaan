// @ai-generated
/**
 * The one write machine behind every reflection form: what each answer does
 * to it, whose answer counts, and which Idempotency-Key a text goes with.
 */
import React from 'react';
import {Alert} from 'react-native';
import TestRenderer, {act} from 'react-test-renderer';

let mockKeys = 0;
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);
jest.mock('@/services/reflections/reflectionInteractions', () => ({
  ...jest.requireActual('@/services/reflections/reflectionInteractions'),
  newIdempotencyKey: () => `key-${++mockKeys}`,
}));
jest.mock('@/utils/toastUtils', () => ({showToast: jest.fn()}));

import {ReflectActionError} from '@/services/reflections/reflectionInteractions';
import {useBayaanAuthStore} from '@/store/bayaanAuthStore';
import {showToast} from '@/utils/toastUtils';
import {forgetHeldIdempotencyKeys} from '../idempotencyKeys';
import {
  IDLE_WRITE,
  useGuardedWrite,
  writeReducer,
  type GuardedWrite,
  type WriteEvent,
} from '../useGuardedWrite';

const messages = {
  title: 'Not confirmed',
  maybeSent: 'Maybe sent',
  stillChecking: 'Checking',
  outcomeUnknown: 'Unknown',
};
const timeout = () => new ReflectActionError('timeout');
const unknownForGood = () => new ReflectActionError('outcome_unknown', 409);
const refused = () => new ReflectActionError('rejected', 400);

/** Sends the test answers itself, oldest first. */
const answers: Array<{
  text: string;
  key: string;
  resolve: (value: string) => void;
  reject: (error: unknown) => void;
}> = [];
const at = (day: number) => new Date(Date.UTC(2026, 11, day)).toISOString();
/** The posts listed when a text is sent. */
let listed: {id: string; createdAt: string}[] | null = null;
const older = {id: 'older', createdAt: at(1)};
const newer = {id: 'newer', createdAt: at(20)};
const onSent = jest.fn();
const onFailed = jest.fn();
const mounted: TestRenderer.ReactTestRenderer[] = [];

/** `scope`: null for a write that is harmless to repeat. */
function open(scope: string | null = 'comment:1') {
  const result: {current?: GuardedWrite} = {};
  const Form = () => {
    const options = {
      send: (text: string, key: string) =>
        new Promise<string>((resolve, reject) => {
          answers.push({text, key, resolve, reject});
        }),
      onSent,
      onFailed,
    };
    const posts = {
      listed: () => listed,
      postedId: (id: string) => id,
    };
    result.current = useGuardedWrite<string>(
      scope === null ? options : {...options, ...posts, scope, messages},
    );
    return null;
  };
  let tree!: TestRenderer.ReactTestRenderer;
  act(() => {
    tree = TestRenderer.create(<Form />);
  });
  mounted.push(tree);
  return {
    get write() {
      return result.current!;
    },
    send: (text: string) =>
      act(async () => {
        result.current!.send(text).catch(() => undefined);
      }),
    close: () => act(() => tree.unmount()),
  };
}

const settle = (index: number, outcome: string | Error) =>
  act(async () => {
    if (typeof outcome === 'string') answers[index].resolve(outcome);
    else answers[index].reject(outcome);
  });

function signIn(accountId: string) {
  act(() =>
    useBayaanAuthStore.setState({
      status: 'authenticated',
      profile: {accountId} as never,
    }),
  );
}

/** Opens "Edit anyway"; the result presses its Edit button. */
function askToEdit(write: GuardedWrite): () => Promise<void> {
  const alert = jest.spyOn(Alert, 'alert').mockImplementation(() => undefined);
  act(() => write.editAnyway());
  const buttons = alert.mock.calls[0]?.[2] ?? [];
  alert.mockRestore();
  return () =>
    act(async () =>
      buttons.find(button => button.style === 'destructive')?.onPress?.(),
    );
}

beforeEach(() => {
  jest.clearAllMocks();
  mockKeys = 0;
  answers.length = 0;
  listed = null;
  signIn('account-1');
  forgetHeldIdempotencyKeys();
});

afterEach(() => {
  act(() => mounted.splice(0).forEach(tree => tree.unmount()));
});

describe('writeReducer', () => {
  const after = (...events: WriteEvent[]) =>
    events.reduce(writeReducer, IDLE_WRITE);
  const unknown = {type: 'unknown', text: 'Salam', final: false} as const;

  it('goes from sending to sent, failed or unconfirmed', () => {
    expect(after({type: 'send', again: null}).phase).toBe('sending');
    expect(after({type: 'send', again: null}, {type: 'sent'}).phase).toBe(
      'sent',
    );
    expect(after({type: 'send', again: null}, {type: 'refused'}).phase).toBe(
      'failed',
    );
    expect(after({type: 'send', again: null}, unknown)).toEqual({
      phase: 'unconfirmed',
      unconfirmed: {text: 'Salam', final: false},
    });
  });

  it('holds an unconfirmed text while it is sent again, and when that is refused', () => {
    const resending = after({type: 'send', again: null}, unknown, {
      type: 'send',
      again: {text: 'Salam', final: false},
    });
    expect(resending).toEqual({
      phase: 'sending',
      unconfirmed: {text: 'Salam', final: false},
    });
    expect(writeReducer(resending, {type: 'refused'}).phase).toBe(
      'unconfirmed',
    );
    expect(writeReducer(resending, {type: 'sent'}).unconfirmed).toBeNull();
  });
});

describe('useGuardedWrite', () => {
  it('sends once however fast it is pressed', async () => {
    const form = open();
    await act(async () => {
      form.write.send('Salam').catch(() => undefined);
      form.write.send('Salam').catch(() => undefined);
    });
    expect(answers).toHaveLength(1);
    expect(form.write.sending).toBe(true);
    await settle(0, 'posted');
    expect(form.write.phase).toBe('sent');
    expect(onSent).toHaveBeenCalledWith('posted', {text: 'Salam', open: true});
  });

  it('gives a text a new key once it went through, and keeps it otherwise', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, refused());
    expect(form.write.phase).toBe('failed');
    expect(onFailed).toHaveBeenCalledTimes(1);
    await form.send('Salam');
    await settle(1, 'posted');
    await form.send('Salam');
    expect(answers.map(answer => answer.key)).toEqual([
      'key-1',
      'key-1',
      'key-2',
    ]);
  });

  it('holds a text whose outcome is unknown, and says why', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: false});
    expect(showToast).toHaveBeenLastCalledWith(
      'Not confirmed',
      'Maybe sent',
      'error',
    );
    await form.send('Salam');
    await settle(1, new ReflectActionError('in_progress', 409));
    expect(showToast).toHaveBeenLastCalledWith(
      'Still checking',
      'Checking',
      'none',
    );
    // Refused now, but the first attempt may still have gone through.
    await form.send('Salam');
    await settle(2, refused());
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: false});
    expect(onFailed).toHaveBeenCalledTimes(1);
    expect(new Set(answers.map(answer => answer.key))).toEqual(
      new Set(['key-1']),
    );
  });

  it('does not send again once the outcome can no longer be told', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, unknownForGood());
    expect(showToast).toHaveBeenLastCalledWith(
      'Not confirmed',
      'Unknown',
      'error',
    );
    await form.send('Salam');
    expect(answers).toHaveLength(1);
    await askToEdit(form.write)();
    expect(form.write.unconfirmed).toBeNull();
    await form.send('Salam');
    expect(answers[1].key).toBe('key-2');
  });

  it('keeps the key of an unconfirmed text the reader edits and changes back', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    await askToEdit(form.write)();
    await form.send('Salam');
    expect(answers[1].key).toBe('key-1');
  });

  it('unlocks nothing when the text was sent again while Edit anyway asked', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    const edit = askToEdit(form.write);
    await form.send('Salam');
    await edit();
    expect(form.write.phase).toBe('sending');
    await settle(1, timeout());
    expect(form.write.phase).toBe('unconfirmed');
  });

  it.each([
    ['fails', timeout()],
    ['succeeds', 'posted'],
  ])(
    'leaves the form alone when a send %s after a reload found the text',
    async (_name, outcome) => {
      const form = open();
      await form.send('Salam');
      await settle(0, timeout());
      await form.send('Salam');
      act(() => form.write.confirmPosted());
      expect(form.write.phase).toBe('idle');
      // The next text is on its way when the answer comes.
      await form.send('Another');
      jest.mocked(showToast).mockClear();
      await settle(1, outcome);
      expect(form.write.phase).toBe('sending');
      expect(showToast).not.toHaveBeenCalled();
      expect(onFailed).not.toHaveBeenCalled();
      expect(onSent.mock.calls).toEqual(
        outcome === 'posted' ? [['posted', {text: 'Salam', open: false}]] : [],
      );
      expect(answers[2].key).toBe('key-2');
    },
  );

  it('starts over for another account and drops the answer meant for the last', async () => {
    const form = open();
    await form.send('Salam');
    signIn('account-2');
    expect(form.write.phase).toBe('idle');
    await form.send('Mine');
    await settle(0, 'posted');
    expect(onSent).not.toHaveBeenCalled();
    expect(form.write.phase).toBe('sending');
    // Back again, the first account's text still has its key.
    signIn('account-1');
    await form.send('Salam');
    expect(answers.map(answer => answer.key)).toEqual([
      'key-1',
      'key-2',
      'key-1',
    ]);
  });

  it('keeps an unconfirmed text while the same account signs in again', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    act(() =>
      useBayaanAuthStore.setState({status: 'signed_out', profile: null}),
    );
    signIn('account-1');
    expect(form.write.unconfirmed?.text).toBe('Salam');
  });

  it('answers a closed form as closed, and keeps the key it never saw settled', async () => {
    const closed = open();
    await closed.send('Salam');
    closed.close();
    await settle(0, 'posted');
    expect(onSent).toHaveBeenCalledWith('posted', {text: 'Salam', open: false});
    const again = open();
    await again.send('Salam');
    expect(answers[1].key).toBe('key-1');
  });

  it('locks nothing without a scope: sending twice is harmless', async () => {
    const form = open(null);
    await form.send('A note');
    await settle(0, timeout());
    expect(form.write.phase).toBe('failed');
    expect(onFailed).toHaveBeenCalledWith(expect.any(ReflectActionError), {
      open: true,
    });
    expect(showToast).not.toHaveBeenCalled();
    expect(answers[0].key).toBe('');
    await form.send('A note');
    form.close();
    await settle(1, timeout());
    expect(onFailed).toHaveBeenLastCalledWith(expect.any(ReflectActionError), {
      open: false,
    });
  });
});

describe('a key the backend has forgotten', () => {
  const DAY = 24 * 60 * 60 * 1000;
  let now: jest.SpyInstance;
  beforeEach(() => {
    now = jest.spyOn(Date, 'now').mockReturnValue(100 * DAY);
  });
  afterEach(() => now.mockRestore());

  it('is not sent again: the form left open says the outcome is unknown', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    now.mockReturnValue(106.5 * DAY);
    await form.send('Salam');
    expect(answers).toHaveLength(1);
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
    expect(showToast).toHaveBeenLastCalledWith(
      messages.title,
      messages.outcomeUnknown,
      'error',
    );
  });

  it('is replaced when the reader writes the text again', async () => {
    const closed = open();
    await closed.send('Salam');
    await settle(0, refused());
    now.mockReturnValue(106.5 * DAY);
    await open().send('Salam');
    expect(answers[1].key).not.toBe(answers[0].key);
  });
});

describe('forgetPosted', () => {
  it('lets the text of a removed post be posted anew', async () => {
    const closed = open();
    await closed.send('Salam');
    closed.close();
    await settle(0, 'newer');
    const form = open();
    act(() => form.write.forgetPosted('Salam', newer));
    await form.send('Salam');
    expect(answers[1].key).not.toBe(answers[0].key);
  });

  it('keeps the key of the text being sent, or whose outcome is unknown', async () => {
    listed = [older];
    const form = open();
    await form.send('Salam');
    act(() => form.write.forgetPosted('Salam', older));
    await settle(0, timeout());
    act(() => form.write.forgetPosted('Salam', older));
    await form.send('Salam');
    expect(answers[1].key).toBe(answers[0].key);
  });

  it('offers no second send when the removed post may be the unconfirmed one', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    act(() => form.write.forgetPosted('Salam', newer));
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
    await form.send('Salam');
    expect(answers).toHaveLength(1);
  });

  it('knows it too when the post is removed while the text is still being sent', async () => {
    const form = open();
    await form.send('Salam');
    act(() => form.write.forgetPosted('Salam', newer));
    await settle(0, timeout());
    expect(answers).toHaveLength(1);
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
  });

  it('asks before the text is written again in another form', async () => {
    const closed = open();
    await closed.send('Salam');
    await settle(0, timeout());
    act(() => closed.write.forgetPosted('Salam', newer));
    closed.close();
    const form = open();
    await form.send('Salam');
    expect(answers).toHaveLength(1);
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
    const alert = jest
      .spyOn(Alert, 'alert')
      .mockImplementation(() => undefined);
    act(() => form.write.editAnyway());
    act(() => {
      alert.mock.calls[0][2]!.find(b => b.style === 'destructive')!.onPress!();
    });
    alert.mockRestore();
    await form.send('Salam');
    expect(answers[1].key).not.toBe(answers[0].key);
  });

  it('takes a post older than any listed one for another, also when it was not listed', async () => {
    listed = [{id: 'top', createdAt: at(10)}];
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    act(() => form.write.forgetPosted('Salam', older));
    await form.send('Salam');
    expect(answers[1].key).toBe(answers[0].key);
  });

  it('remembers in a reopened form what was listed at the first send', async () => {
    listed = [older];
    const closed = open();
    await closed.send('Salam');
    await settle(0, timeout());
    closed.close();
    listed = [newer, older];
    const form = open();
    await form.send('Salam');
    await settle(1, timeout());
    act(() => form.write.forgetPosted('Salam', newer));
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
  });

  it('keeps the key of a send of a closed form when an older post is removed', async () => {
    listed = [older];
    const closed = open();
    await closed.send('Salam');
    closed.close();
    const form = open();
    act(() => form.write.forgetPosted('Salam', older));
    await form.send('Salam');
    expect(answers[1].key).toBe(answers[0].key);
  });

  it('does not report a post removed while it was sent again', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, timeout());
    await form.send('Salam');
    act(() => form.write.forgetPosted('Salam', newer));
    await settle(1, 'newer');
    expect(onSent).not.toHaveBeenCalled();
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
  });

  it('reports the one sent when another was removed meanwhile', async () => {
    const form = open();
    await form.send('Salam');
    act(() => form.write.forgetPosted('Salam', newer));
    await settle(0, 'sent');
    expect(onSent).toHaveBeenCalledWith('sent', {text: 'Salam', open: true});
  });

  it('lists anew for a text that was only refused before', async () => {
    const form = open();
    await form.send('Salam');
    await settle(0, refused());
    listed = [older];
    await form.send('Salam');
    await settle(1, timeout());
    act(() => form.write.forgetPosted('Salam', older));
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: false});
  });

  it('keeps the key when an earlier send is refused after a later one was lost', async () => {
    const closed = open();
    await closed.send('Salam');
    closed.close();
    listed = [older];
    const form = open();
    await form.send('Salam');
    await settle(1, timeout());
    await settle(0, refused());
    act(() => form.write.forgetPosted('Salam', newer));
    expect(form.write.unconfirmed).toEqual({text: 'Salam', final: true});
    await form.send('Salam');
    expect(answers).toHaveLength(2);
  });

  it('stays locked when refused while another send of the text was lost', async () => {
    const first = open();
    await first.send('Salam');
    const second = open();
    await second.send('Salam');
    await settle(1, timeout());
    await settle(0, refused());
    expect(first.write.unconfirmed).toEqual({text: 'Salam', final: false});
  });

  it('asks no more once an answer named another post than the removed one', async () => {
    const closed = open();
    await closed.send('Salam');
    act(() => closed.write.forgetPosted('Salam', older));
    closed.close();
    await settle(0, 'newer');
    const form = open();
    await form.send('Salam');
    expect(answers[1].key).toBe(answers[0].key);
  });

  it('settles the text of the account that removed the post', async () => {
    const closed = open();
    await closed.send('Salam');
    closed.close();
    await settle(0, 'newer');
    const form = open();
    await act(async () => signIn('account-2'));
    act(() => form.write.forgetPosted('Salam', newer, 'account-1'));
    await act(async () => signIn('account-1'));
    await form.send('Salam');
    expect(answers[1].key).not.toBe(answers[0].key);
  });
});
