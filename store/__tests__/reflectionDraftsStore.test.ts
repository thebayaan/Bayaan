// @ai-generated
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

import AsyncStorage from '@react-native-async-storage/async-storage';
import {
  MAX_DRAFTS_PER_ACCOUNT,
  useReflectionDraftsStore,
} from '../reflectionDraftsStore';

const KEY = 'reflection-drafts-store';
const store = () => useReflectionDraftsStore.getState();
const saved = async () =>
  JSON.parse((await AsyncStorage.getItem(KEY)) ?? '{}').state?.drafts;

beforeEach(async () => {
  await useReflectionDraftsStore.persist.rehydrate();
  useReflectionDraftsStore.setState({drafts: {}});
});

describe('reflectionDraftsStore', () => {
  it('saves a draft on the device as it is typed, by account and verse', async () => {
    store().write('account-1', '2:255', 'Throne');
    store().write('account-1', '1:1', 'Opening');
    store().write('account-2', '2:255', 'Mine');
    expect(await saved()).toMatchObject({
      'account-1': {'2:255': {text: 'Throne'}, '1:1': {text: 'Opening'}},
      'account-2': {'2:255': {text: 'Mine'}},
    });
  });

  it('leaves nothing behind once a draft is removed or emptied', async () => {
    store().write('account-1', '2:255', 'Throne');
    store().write('account-1', '1:1', 'Opening');
    store().remove('account-1', '2:255');
    store().write('account-1', '1:1', '');
    expect(await saved()).toEqual({});
  });

  it('is on its way until it is known not to be, and not typed over', () => {
    store().write('account-1', '2:255', 'Throne');
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    expect(store().drafts['account-1']['2:255'].sent).toEqual({
      key: 'key-1',
      at: 5,
    });
    store().markSent('account-1', '2:255', null);
    expect(store().drafts['account-1']['2:255']).not.toHaveProperty('sent');
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    store().write('account-1', '2:255', 'Throne verse');
    store().write('account-1', '2:255', '');
    expect(store().drafts['account-1']['2:255']).toMatchObject({
      text: 'Throne',
      sent: {key: 'key-1', at: 5},
    });
  });

  it('remembers the key of a text edited after it was sent, unless its outcome is lost for good', () => {
    const sent = {text: 'Throne', final: false};
    store().write('account-1', '2:255', 'Throne');
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    store().unlock('account-1', '2:255', sent);
    store().write('account-1', '2:255', 'Throne verse');
    const edited = store().drafts['account-1']['2:255'];
    expect(edited).toMatchObject({
      text: 'Throne verse',
      earlier: {text: 'Throne', key: 'key-1', at: 5},
    });
    expect(edited).not.toHaveProperty('sent');
    store().markSent('account-1', '2:255', {key: 'key-2', at: 6, final: true});
    store().unlock('account-1', '2:255', {...sent, final: true});
    expect(store().drafts['account-1']['2:255']).not.toHaveProperty('earlier');
  });

  it('makes the text of a reflection deleted since a new one again', () => {
    const draft = () => store().drafts['account-1']['2:255'];
    store().write('account-1', '2:255', 'Throne');
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    store().forgetPosted('account-1', '2:255', 'Another one');
    expect(draft().sent?.key).toBe('key-1');
    store().forgetPosted('account-1', '2:255', 'Throne');
    expect(draft()).not.toHaveProperty('sent');
    expect(draft().text).toBe('Throne');

    store().markSent('account-1', '2:255', {key: 'key-2', at: 5});
    store().unlock('account-1', '2:255', {text: 'Throne', final: false});
    store().write('account-1', '2:255', 'Throne verse');
    store().forgetPosted('account-1', '2:255', 'Throne');
    expect(draft()).not.toHaveProperty('earlier');
    store().forgetPosted('account-1', '1:1', 'Throne');
    expect(store().drafts['account-1']).not.toHaveProperty('1:1');
  });

  it('never brings a removed draft back', () => {
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    expect(store().drafts).toEqual({});
  });

  it('drops the oldest drafts of an account past the limit', () => {
    const now = jest.spyOn(Date, 'now');
    for (let ayah = 0; ayah <= MAX_DRAFTS_PER_ACCOUNT; ayah += 1) {
      now.mockReturnValue(1000 + ayah);
      store().write('account-1', `2:${ayah}`, `Draft ${ayah}`);
    }
    now.mockRestore();
    const verses = Object.keys(store().drafts['account-1']);
    expect(verses).toHaveLength(MAX_DRAFTS_PER_ACCOUNT);
    expect(verses).not.toContain('2:0');
  });

  it('keeps what was typed before the saved drafts could be read', async () => {
    useReflectionDraftsStore.setState({
      drafts: {'account-1': {'2:255': {text: 'Typed', updatedAt: 9}}},
    });
    // What an earlier session saved, read only now.
    await AsyncStorage.setItem(
      KEY,
      JSON.stringify({
        version: 1,
        state: {
          drafts: {
            'account-1': {
              '2:255': {text: 'Old', updatedAt: 1},
              '1:1': {text: 'Kept', updatedAt: 1},
            },
          },
        },
      }),
    );
    await useReflectionDraftsStore.persist.rehydrate();
    expect(store().drafts['account-1']).toEqual({
      '2:255': {text: 'Typed', updatedAt: 9},
      '1:1': {text: 'Kept', updatedAt: 1},
    });
  });
});
