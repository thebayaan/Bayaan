// @ai-generated
import fs from 'fs';
import path from 'path';
import {createWbwInstaller, type WbwHost} from '../wbwInstaller';
import type {ContentEnvelope} from '@/types/content';
import type {WbwEdition} from '@/services/wbw/WbwContentDbService';

jest.mock('expo-sqlite', () => ({openDatabaseAsync: jest.fn()}));

const KEY = 'qf:word_by_word_translations:59';

function envelope(): ContentEnvelope {
  const file = path.join(
    __dirname,
    '../../../contracts/content/v1/envelope-wbw-translation.json',
  );
  return JSON.parse(fs.readFileSync(file, 'utf8'));
}

function setup(selected = '59', editions: WbwEdition[] = []) {
  const state = {selected};
  const host: jest.Mocked<WbwHost> = {
    selectedWbwTranslationId: jest.fn(() => state.selected),
    setSelectedWbwTranslationId: jest.fn((id: string) => {
      state.selected = id;
    }),
    reloadWordByWord: jest.fn(async () => undefined),
  };
  const db = {
    saveEdition: jest.fn(
      async (_edition: Omit<WbwEdition, 'wordCount'>, _words: unknown[]) =>
        undefined,
    ),
    deleteEdition: jest.fn(async (_key: string) => undefined),
    getEditions: jest.fn(async () => editions),
  };
  return {state, host, db};
}

describe('createWbwInstaller', () => {
  it('saves the placed words with the manifest name, then reloads the reader', async () => {
    const {host, db} = setup();
    const installer = createWbwInstaller({kind: 'wbw_translation', host, db});
    const outcome = await installer.install(KEY, envelope(), {
      name: 'English wbw translation',
      language: 'english',
      direction: 'ltr',
    });
    expect(outcome).toEqual({name: 'English wbw translation'});
    expect(db.saveEdition).toHaveBeenCalledWith(
      {
        key: KEY,
        name: 'English wbw translation',
        language: 'English',
        direction: 'ltr',
      },
      expect.arrayContaining([
        {verseKey: '1:1', position: 1, text: '1:1 word 1'},
      ]),
    );
    expect(db.saveEdition.mock.calls[0][1]).toHaveLength(8);
    expect(host.reloadWordByWord).toHaveBeenCalledTimes(1);
  });

  it('keeps the installed name when the manifest has none', async () => {
    const {host, db} = setup('59', [
      {
        key: KEY,
        name: 'Saved name',
        language: 'English',
        direction: 'ltr',
        wordCount: 8,
      },
    ]);
    const installer = createWbwInstaller({kind: 'wbw_translation', host, db});
    await installer.install(KEY, envelope(), undefined);
    expect(db.saveEdition.mock.calls[0][0]).toMatchObject({
      name: 'Saved name',
    });
  });

  it('writes nothing when the envelope does not parse', async () => {
    const {host, db} = setup();
    const installer = createWbwInstaller({kind: 'wbw_translation', host, db});
    const broken = envelope();
    broken.snapshot.records = [{word_id: 1, text: 'no keys'}];
    await expect(installer.install(KEY, broken, undefined)).rejects.toThrow();
    expect(db.saveEdition).not.toHaveBeenCalled();
    expect(host.reloadWordByWord).not.toHaveBeenCalled();
  });

  it('a failed save still reloads the reader, then fails the install', async () => {
    const {host, db} = setup();
    db.saveEdition.mockRejectedValueOnce(new Error('disk full'));
    const installer = createWbwInstaller({kind: 'wbw_translation', host, db});
    await expect(installer.install(KEY, envelope(), undefined)).rejects.toThrow(
      'disk full',
    );
    expect(host.reloadWordByWord).toHaveBeenCalledTimes(1);
  });

  it('removes the rows and reloads the reader', async () => {
    const {host, db} = setup();
    await createWbwInstaller({kind: 'wbw_translation', host, db}).remove(KEY);
    expect(db.deleteEdition).toHaveBeenCalledWith(KEY);
    expect(host.reloadWordByWord).toHaveBeenCalled();
  });

  it('a withdrawn selected meanings edition falls back to the bundled English', async () => {
    const {state, host, db} = setup('104');
    const installer = createWbwInstaller({kind: 'wbw_translation', host, db});
    await installer.onWithdrawn('qf:word_by_word_translations:100');
    expect(state.selected).toBe('104');
    await installer.onWithdrawn('qf:word_by_word_translations:104');
    expect(state.selected).toBe('59');
  });

  it('a withdrawn transliteration leaves the meanings selection alone', async () => {
    const {state, host, db} = setup('60');
    await createWbwInstaller({
      kind: 'wbw_transliteration',
      host,
      db,
    }).onWithdrawn('qf:word_by_word_transliterations:60');
    expect(state.selected).toBe('60');
    expect(host.setSelectedWbwTranslationId).not.toHaveBeenCalled();
  });
});
