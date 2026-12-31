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

  it('forgets the text sent before an edit, and keeps the edited one', () => {
    store().write('account-1', '2:255', 'Throne');
    store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
    store().unlock('account-1', '2:255', {text: 'Throne', final: false});
    store().write('account-1', '2:255', 'Throne verse');
    store().doubtEarlier('account-1', '2:255');
    expect(store().drafts['account-1']['2:255'].earlier).toMatchObject({
      key: 'key-1',
      doubt: true,
    });
    store().forgetEarlier('account-1', '2:255');
    const draft = store().drafts['account-1']['2:255'];
    expect(draft.text).toBe('Throne verse');
    expect(draft).not.toHaveProperty('earlier');
    store().forgetEarlier('account-1', '1:1');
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

  describe('a text that may be posted', () => {
    const earlier = {text: 'Throne', key: 'key-1', at: 5};
    const edited = () => {
      store().write('account-1', '2:255', 'Throne');
      store().markSent('account-1', '2:255', {key: 'key-1', at: 5});
      store().unlock('account-1', '2:255', {text: 'Throne', final: false});
    };

    it('is remembered when the draft is emptied, or posted as another text', async () => {
      edited();
      store().write('account-1', '2:255', '');
      expect((await saved())['account-1']['2:255']).toMatchObject({
        text: '',
        earlier,
      });
      store().write('account-1', '2:255', 'Another');
      store().removePosted('account-1', '2:255');
      expect((await saved())['account-1']['2:255']).toMatchObject({
        text: '',
        earlier,
      });
    });

    it('is counted apart from the drafts with a text', () => {
      for (let verse = 1; verse < MAX_DRAFTS_PER_ACCOUNT; verse += 1) {
        store().write('account-1', `3:${verse}`, 'Kept');
      }
      edited();
      store().write('account-1', '2:255', '');
      store().write('account-1', '4:1', 'New');
      const drafts = store().drafts['account-1'];
      expect(Object.keys(drafts)).toHaveLength(MAX_DRAFTS_PER_ACCOUNT + 1);
      expect(drafts['2:255']).toMatchObject({text: '', earlier});
    });

    it('is forgotten once it is posted or discarded', () => {
      edited();
      store().removePosted('account-1', '2:255');
      expect(store().drafts).toEqual({});
      edited();
      store().remove('account-1', '2:255');
      expect(store().drafts).toEqual({});
    });

    it.each([
      ['sent', {sent: {key: 'key-1', at: 5}}, earlier],
      [
        'unknown for good',
        {sent: {key: 'key-1', at: 5, final: true}},
        {...earlier, doubt: true},
      ],
      ['edited', {earlier}, earlier],
    ])(
      'is remembered when a draft typed before the saved ones were read replaces it (%s)',
      async (_name, known, expected) => {
        store().write('account-1', '2:255', 'Typed');
        await AsyncStorage.setItem(
          'reflection-drafts-store',
          JSON.stringify({
            state: {
              drafts: {
                'account-1': {
                  '2:255': {text: 'Throne', updatedAt: 1, ...known},
                },
              },
            },
            version: 1,
          }),
        );
        await useReflectionDraftsStore.persist.rehydrate();
        expect(store().drafts['account-1']['2:255']).toMatchObject({
          text: 'Typed',
          earlier: expected,
        });
      },
    );
  });
});
