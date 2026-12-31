// @ai-generated
/**
 * Editing one of the reader's own reflections: it says it is reviewed again,
 * saves only a changed text, and never locks: after a failure the text stays
 * and Save works again.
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

import {
  ReflectActionError,
  type MyReflection,
} from '@/services/reflections/reflectionInteractions';
import {showReflectActionFailure} from '@/services/reflections/reflectSignIn';
import {qfReflectUpdated} from '@/services/analytics/qf/qfReflectEvents';
import {showToast} from '@/utils/toastUtils';
import {EditReflectionForm} from '../EditReflectionForm';

const {
  deferred,
  interactions,
  pressText,
  render,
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
    expect(interactions.updateReflection).not.toHaveBeenCalled();
  });

  it('hands over the saved reflection, sends the event and closes', async () => {
    interactions.updateReflection.mockResolvedValue(saved);
    const {onSaved, onDone, type, save} = await renderEdit();
    await type(' What I write now ');
    await save();
    expect(interactions.updateReflection).toHaveBeenCalledWith(
      '41234',
      'What I write now',
    );
    expect(onSaved).toHaveBeenCalledWith(saved);
    expect(qfReflectUpdated).toHaveBeenCalledWith(saved, 'reflections_mine');
    expect(onDone).toHaveBeenCalledTimes(1);
    expect(interactions.createReflection).not.toHaveBeenCalled();
  });

  it('counts a save that could not be read back as saved', async () => {
    interactions.updateReflection.mockResolvedValue(null);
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
    interactions.updateReflection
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

  it.each([
    ['QuranReflect refuses', new ReflectActionError('not_found', 404)],
    [
      'it was one edit too many this hour',
      new ReflectActionError('rate_limited', 429, 1_800_000),
    ],
  ])('keeps the text and says why when %s', async (_name, gone) => {
    interactions.updateReflection.mockRejectedValue(gone);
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
    interactions.updateReflection.mockReturnValue(answer.promise);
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
    interactions.updateReflection.mockReturnValue(answer.promise);
    const {tree, type, save} = await renderEdit();
    await type('What I write now');
    await save();
    act(() => tree.unmount());
    await act(async () => answer.reject(new ReflectActionError('timeout')));
    expect(showToast).not.toHaveBeenCalled();
  });

  it('closes for another account and drops the answer to its save', async () => {
    const answer = deferred<MyReflection>();
    interactions.updateReflection.mockReturnValue(answer.promise);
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
