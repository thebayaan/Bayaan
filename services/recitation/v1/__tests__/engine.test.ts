jest.mock('onnxruntime-react-native', () => ({
  InferenceSession: {create: jest.fn()},
  Tensor: class {},
}));
jest.mock('expo-file-system/legacy', () => ({readAsStringAsync: jest.fn()}));

// @ai-start
import {
  loadReferenceIndex,
  type EngineEvent,
  type SessionPolicy,
} from '@tilawa/core-v1';
// @ai-end
import type {EngineMessage} from '../../recitationEngine';
// @ai-start
import {
  createTilawaV1Engine,
  resumedAfter,
  V1_POLICY,
  type RefAyah,
  type V1Sdk,
} from '../engine';
// @ai-end

type Listener = (e: EngineEvent) => void;

class FakeSession {
  listeners = new Set<Listener>();
  pushed: number[] = [];
  ended = 0;
  disposed = false;
  /** Events end() raises before it resolves. */
  atEnd: EngineEvent[] = [];
  constructor(readonly policy: SessionPolicy | undefined) {}
  subscribe(fn: Listener) {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  }
  emit(e: EngineEvent) {
    for (const fn of [...this.listeners]) fn(e);
  }
  async pushAudio(samples: Float32Array) {
    this.pushed.push(samples.length);
    return [];
  }
  async end() {
    this.ended += 1;
    for (const e of this.atEnd) this.emit(e);
    return this.atEnd;
  }
  dispose() {
    this.disposed = true;
    this.listeners.clear();
  }
}

const reference = {
  ayahs: [
    // @ai-start
    {s: 1, a: 1, w: ['a', 'b', 'c', 'd'], p: 'aa|b|cc|d'},
    {s: 1, a: 2, w: ['e', 'f', 'g', 'h'], p: 'ee|f|g|hhh'},
    {s: 1, a: 3, w: ['i', 'j', 'k', 'l', 'm', 'n'], p: 'i|j|k|l|m|n'},
    // @ai-end
  ],
};

let sessions: FakeSession[];
let releases: number;
let verifierReleases: number;
let disposedTilawa: number;

function sdk(): V1Sdk {
  return {
    loadModel: async () =>
      ({
        manifest: {},
        backend: {
          release: async () => {
            releases += 1;
          },
        },
        wordVerifier: {
          release: async () => {
            verifierReleases += 1;
          },
        },
        supported: [],
      }) as never,
    loadReference: async () => reference as never,
    create: async () =>
      ({
        startFreeRecitation: (policy?: SessionPolicy) => {
          const s = new FakeSession(policy);
          sessions.push(s);
          return s;
        },
        dispose: async () => {
          disposedTilawa += 1;
        },
      }) as never,
  };
}

const position = (
  timeMs: number,
  state: 'locked' | 'acquiring' | 'lost' | 'ambiguous',
  word?: {surah: number; ayah: number; word: number},
): EngineEvent =>
  ({
    type: 'position',
    v: 1,
    timeMs,
    referenceVersion: 'ref-v3',
    expected: null,
    observed: word
      ? [
          {
            word,
            span: {start: word, end: word},
            confidence: 0.9,
            cost: 0,
            per: 0,
          },
        ]
      : [],
    state,
  }) as EngineEvent;

const checker = (
  timeMs: number,
  state: string,
  errorClass: string,
  word: {surah: number; ayah: number; word: number},
  id = 'm1',
): EngineEvent =>
  ({
    type: 'checker',
    v: 1,
    id,
    timeMs,
    state,
    errorClass,
    location: word,
    confidence: 0.8,
  }) as EngineEvent;

/** Lets the engine's queue run. */
const flush = () => new Promise(r => setTimeout(r, 0));

beforeEach(() => {
  sessions = [];
  releases = 0;
  verifierReleases = 0;
  disposedTilawa = 0;
});

async function started() {
  const messages: EngineMessage[] = [];
  const engine = await createTilawaV1Engine(
    {
      modelPath: 'file:///m.onnx',
      referencePath: 'file:///r.json',
      verifierPath: 'file:///v.onnx',
      tier: 'full',
    },
    msg => messages.push(msg),
    sdk(),
  );
  engine.reset();
  await flush();
  return {engine, messages, session: () => sessions[sessions.length - 1]};
}

describe('createTilawaV1Engine', () => {
  it('runs free recitation with the confirm-at-the-next-word policy', async () => {
    const {session} = await started();
    expect(session().policy).toEqual(V1_POLICY);
    expect(V1_POLICY).toEqual({
      confirm: {after: 'next-word'},
      minConfidence: 0.6,
      countSelfCorrections: false,
      pronunciation: false,
    });
  });

  it('applies pronunciation policy when configured before audio flows', async () => {
    const {engine, session} = await started();
    engine.setPronunciation({classes: ['short_vowel', 'madd_natural']});
    await flush();
    expect(session().policy?.pronunciation).toEqual({
      classes: ['short_vowel', 'madd_natural'],
    });
  });

  it('feeds audio to the session in order', async () => {
    const {engine, session} = await started();
    engine.feed(new Float32Array(100));
    engine.feed(new Float32Array(200));
    await flush();
    expect(session().pushed).toEqual([100, 200]);
    expect(engine.getStats().audioSeconds).toBeCloseTo(300 / 16000);
  });

  it("reports places as the app's 0-based word, with the ayah's word count", async () => {
    const {messages, session} = await started();
    session().emit(position(1000, 'locked', {surah: 1, ayah: 2, word: 3}));
    expect(messages).toContainEqual(
      expect.objectContaining({
        type: 'word_progress',
        surah: 1,
        ayah: 2,
        word_index: 2,
        total_words: 4,
      }),
    );
  });

  it('says located on the first lock and lost when the place goes', async () => {
    const {messages, session} = await started();
    session().emit(position(500, 'acquiring', {surah: 1, ayah: 3, word: 1}));
    session().emit(position(900, 'locked', {surah: 1, ayah: 1, word: 1}));
    session().emit(position(1200, 'locked', {surah: 1, ayah: 1, word: 2}));
    session().emit(position(3000, 'lost'));
    const events = messages
      .filter(m => m.type === 'debug')
      .map(m => (m as {event: string}).event);
    expect(events).toEqual(['tentative', 'located', 'lost']);
    const tentative = messages.find(
      m => m.type === 'debug' && (m as {event: string}).event === 'tentative',
    ) as {data: Record<string, unknown>};
    expect(tentative.data).toEqual({surah: 1, ayah: 3, word: 0, totalWords: 6});
  });

  it('reports an ayah recited once, when the cursor leaves it', async () => {
    const {messages, session} = await started();
    session().emit(position(100, 'locked', {surah: 1, ayah: 1, word: 1}));
    session().emit(position(400, 'locked', {surah: 1, ayah: 1, word: 4}));
    session().emit(position(700, 'locked', {surah: 1, ayah: 2, word: 1}));
    session().emit(position(800, 'locked', {surah: 1, ayah: 2, word: 2}));
    const matches = messages.filter(m => m.type === 'verse_match');
    expect(matches).toEqual([
      expect.objectContaining({type: 'verse_match', surah: 1, ayah: 1}),
    ]);
  });

  it('turns checker events (memorization, tashkeel, and tajweed) into v1 marks, 0-based, in seconds', async () => {
    const {messages, session} = await started();
    session().emit(
      checker(2500, 'suspected', 'wrong_word', {surah: 1, ayah: 3, word: 2}),
    );
    session().emit(
      checker(3100, 'confirmed', 'wrong_word', {surah: 1, ayah: 3, word: 2}),
    );
    session().emit({
      ...checker(
        3200,
        'confirmed',
        'short_vowel',
        {surah: 1, ayah: 3, word: 3},
        'p1',
      ),
      expected: 'kataba',
      observed: 'katba',
    } as EngineEvent);
    session().emit({
      ...checker(
        3500,
        'confirmed',
        'madd_natural',
        {surah: 1, ayah: 3, word: 4},
        't1',
      ),
      // @ai-start
      madd: {
        held: 1,
        expected: {min: 4, max: 5},
        direction: 'short',
        rule: 'muttasil',
        // @ai-end
      },
    } as unknown as EngineEvent);
    session().emit(
      checker(
        3600,
        'confirmed',
        'unknown_future_class',
        {surah: 1, ayah: 3, word: 5},
        'u1',
      ),
    );
    const marks = messages.filter(m => m.type === 'v1_mark');
    expect(marks).toEqual([
      {
        type: 'v1_mark',
        id: 'm1',
        state: 'suspected',
        errorClass: 'wrong_word',
        surah: 1,
        ayah: 3,
        word: 1,
        totalWords: 6,
        audioTime: 2.5,
        confidence: 0.8,
      },
      expect.objectContaining({state: 'confirmed', audioTime: 3.1}),
      expect.objectContaining({
        id: 'p1',
        state: 'confirmed',
        errorClass: 'short_vowel',
        word: 2,
        expected: 'kataba',
        observed: 'katba',
      }),
      expect.objectContaining({
        id: 't1',
        state: 'confirmed',
        errorClass: 'madd_natural',
        word: 3,
        // @ai-start
        madd: {
          held: 1,
          expected: {min: 4, max: 5},
          direction: 'short',
          rule: 'muttasil',
          // @ai-end
        },
      }),
    ]);
  });

  it('keeps word times and ayah entries for the check', async () => {
    const {engine, session} = await started();
    session().emit(position(1000, 'locked', {surah: 1, ayah: 2, word: 1}));
    session().emit(position(1400, 'locked', {surah: 1, ayah: 2, word: 2}));
    session().emit(position(1800, 'locked', {surah: 1, ayah: 2, word: 3}));
    expect(engine.ayahEnteredAt(1, 2)).toBe(1);
    expect(engine.ayahEnteredAt(1, 3)).toBeNull();
    expect(engine.wordFrames({surah: 1, ayah: 2, word: 1})).toEqual({
      from: 35,
      to: 45,
    });
    expect(engine.timeline().words.get('1:2:0')).toEqual({from: 1, to: 1.4});
    expect(engine.timeline().path.map(([t]) => t)).toEqual([1, 1.4, 1.8]);
  });

  it('settle ends the session once, while marks still reach the app', async () => {
    const {engine, messages, session} = await started();
    session().emit(position(100, 'locked', {surah: 1, ayah: 1, word: 3}));
    session().emit(position(300, 'locked', {surah: 1, ayah: 1, word: 4}));
    session().atEnd = [
      checker(900, 'confirmed', 'omitted_word', {surah: 1, ayah: 1, word: 2}),
    ];
    await engine.settle();
    await engine.settle();
    expect(session().ended).toBe(1);
    expect(messages.filter(m => m.type === 'v1_mark')).toHaveLength(1);
    // The cursor reached the ayah's last word, so it counts as recited.
    expect(messages.filter(m => m.type === 'verse_match')).toHaveLength(1);
    engine.feed(new Float32Array(160));
    await flush();
    expect(session().pushed).toEqual([]);
    const final = await engine.stop();
    expect(final).toEqual([
      expect.objectContaining({
        type: 'final_sequence',
        verses: [expect.objectContaining({surah: 1, ayah: 1})],
      }),
    ]);
  });

  it('reset starts a fresh session and forgets the last take', async () => {
    const {engine, session} = await started();
    const first = session();
    first.emit(position(1000, 'locked', {surah: 1, ayah: 2, word: 1}));
    engine.reset();
    await flush();
    expect(first.disposed).toBe(true);
    expect(sessions).toHaveLength(2);
    expect(engine.ayahEnteredAt(1, 2)).toBeNull();
    expect(engine.timeline().path).toEqual([]);
  });

  it('after dispose nothing reaches the app, and the model is released', async () => {
    const {engine, messages, session} = await started();
    const live = session();
    await engine.dispose();
    const before = messages.length;
    live.emit(position(1000, 'locked', {surah: 1, ayah: 2, word: 1}));
    expect(messages).toHaveLength(before);
    expect(disposedTilawa).toBe(1);
    expect(verifierReleases).toBe(1);
    expect(releases).toBe(1);
  });

  it('a model that loads while the SDK fails releases both backend and verifier', async () => {
    const failing = {
      ...sdk(),
      create: async () => Promise.reject(new Error('no')),
    };
    await expect(
      createTilawaV1Engine(
        {
          modelPath: 'm',
          referencePath: 'r',
          verifierPath: 'v',
          tier: 'full',
        },
        () => undefined,
        failing,
      ),
    ).rejects.toThrow('no');
    expect(verifierReleases).toBe(1);
    expect(releases).toBe(1);
  });
});

// @ai-start
describe('a skipped passage', () => {
  it('reaches the app with the word the reader went on at', async () => {
    const messages: EngineMessage[] = [];
    const engine = await createTilawaV1Engine(
      {modelPath: 'm', referencePath: 'r', verifierPath: 'v', tier: 'full'},
      msg => messages.push(msg),
      sdk(),
    );
    engine.reset();
    await flush();
    // All of 1:2 (7 phonemes) left out; word numbers are 1-based here.
    sessions[0].emit({
      ...checker(10, 'confirmed', 'skipped_passage', {
        surah: 1,
        ayah: 2,
        word: 1,
      }),
      expected: 'eefghhh',
    } as EngineEvent);
    expect(messages).toContainEqual(
      expect.objectContaining({
        type: 'v1_mark',
        word: 0,
        resumedAt: {surah: 1, ayah: 3, word: 0},
      }),
    );
    await engine.dispose();
  });

  it('counts the words off the real reference as the checker joins them', () => {
    const asset = jest.requireActual('@tilawa/core-v1/assets/ref-v3.json') as {
      ayahs: RefAyah[];
    };
    const index = loadReferenceIndex(asset as never);
    const at = (surah: number, ayah: number, word: number) =>
      index.words.findIndex(
        w => w.surah === surah && w.ayah === ayah && w.word === word,
      );
    // What the checker sends: the phonemes from the first word left out to the
    // last.
    const spoken = (from: number, to: number) =>
      index.phonemes.slice(index.words[from].start, index.words[to].end);
    const basmala = {surah: 2, ayah: 3, word: 0};

    const whole = spoken(at(2, 3, 1), at(2, 4, 1) - 1);
    expect(resumedAfter(asset.ayahs, basmala, whole)).toEqual({
      surah: 2,
      ayah: 4,
      word: 0,
    });
    const two = spoken(at(2, 3, 1), at(2, 5, 1) - 1);
    expect(resumedAfter(asset.ayahs, basmala, two)).toEqual({
      surah: 2,
      ayah: 5,
      word: 0,
    });
    const part = spoken(at(2, 3, 2), at(2, 3, 4));
    expect(
      resumedAfter(asset.ayahs, {surah: 2, ayah: 3, word: 1}, part),
    ).toEqual({surah: 2, ayah: 3, word: 4});
    // @ai-end
  });
});
