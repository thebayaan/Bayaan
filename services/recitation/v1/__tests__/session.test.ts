import type {V1Shown} from '../marks';
import type {V1Mark} from '../types';

type Session = typeof import('../session');
let session: Session;
let published: V1Shown[];
let buzzes: number;
let traces: string[];

const engine = {
  wordCount: () => 4,
  timeline: () => ({words: new Map(), ayahEntered: new Map(), path: []}),
};

const mark = (over: Partial<V1Mark>): V1Mark => ({
  id: 'm1',
  state: 'confirmed',
  errorClass: 'wrong_word',
  surah: 1,
  ayah: 1,
  word: 2,
  totalWords: 4,
  audioTime: 2,
  confidence: 0.8,
  ...over,
});

const last = () => published[published.length - 1];

beforeEach(() => {
  jest.clearAllMocks();
  published = [];
  buzzes = 0;
  traces = [];
  jest.isolateModules(() => {
    session = require('../session');
  });
  session.startV1Take({
    engine: () => engine as never,
    publish: shown => published.push(shown),
    buzz: () => {
      buzzes += 1;
    },
    trace: line => traces.push(line),
  });
});

afterEach(() => {
  session.endV1Take();
});

describe('v1 take (Tilawa v5 direct confirmation)', () => {
  it('shows a confirmed mark immediately and buzzes once without second-look delay', () => {
    session.noteV1Message(mark({state: 'suspected'}));
    expect(published).toEqual([]);
    expect(buzzes).toBe(0);

    session.noteV1Message(mark({state: 'confirmed'}));
    expect(last().marks).toEqual([
      expect.objectContaining({
        surah: 1,
        ayah: 1,
        word: 2,
        kind: 'wrong',
        status: 'mistake',
        errorClass: 'wrong_word',
      }),
    ]);
    expect(buzzes).toBe(1);
  });

  it('publishes tashkeel (Beta) and tajweed (Alpha) marks with metadata', () => {
    session.noteV1Message(
      mark({
        id: 't1',
        errorClass: 'short_vowel',
        word: 1,
        expected: 'kataba',
        observed: 'katba',
      }),
    );
    session.noteV1Message(
      mark({
        id: 'j1',
        errorClass: 'madd_natural',
        word: 3,
        madd: {held: 1, expected: {min: 4, max: 5}, direction: 'short', rule: 'muttasil'},
      }),
    );
    expect(last().marks).toEqual([
      expect.objectContaining({
        word: 1,
        kind: 'tashkeel',
        errorClass: 'short_vowel',
        expected: 'kataba',
        observed: 'katba',
      }),
      expect.objectContaining({
        word: 3,
        kind: 'tajweed',
        errorClass: 'madd_natural',
        madd: {held: 1, expected: {min: 4, max: 5}, direction: 'short', rule: 'muttasil'},
      }),
    ]);
    expect(buzzes).toBe(2);
  });

  it('a self-correction after a mark shows turns it corrected', () => {
    session.noteV1Message(mark({}));
    session.noteV1Message(mark({state: 'resolved'}));
    expect(last().marks[0].status).toBe('corrected');
  });

  it('re-reading past a shown mark corrects it', () => {
    session.noteV1Message(mark({}));
    session.noteV1Cursor({surah: 1, ayah: 1, word: 0});
    session.noteV1Cursor({surah: 1, ayah: 1, word: 3});
    expect(last().marks[0].status).toBe('corrected');
  });

  it('a dismissed word is not marked again this take', () => {
    session.noteV1Message(mark({}));
    session.dismissV1({surah: 1, ayah: 1, word: 2}, 'wrong');
    expect(last().marks).toEqual([]);
    session.noteV1Message(mark({id: 'm2'}));
    expect(last().marks).toEqual([]);
    expect(buzzes).toBe(1);
  });

  it('settleV1Checks resolves immediately and endV1Take isolates later events', async () => {
    session.noteV1Message(mark({}));
    await session.settleV1Checks(1500);
    const final = session.endV1Take();
    expect(final?.marks).toHaveLength(1);
    expect(session.v1TakeActive()).toBe(false);
    session.noteV1Message(mark({id: 'late'}));
    expect(buzzes).toBe(1);
  });
});
