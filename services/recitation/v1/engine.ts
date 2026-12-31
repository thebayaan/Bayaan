import * as FileSystem from 'expo-file-system/legacy';
import * as ort from 'onnxruntime-react-native';
import {
  createWordVerifier,
  MODEL_REGISTRY,
  ortBackend,
  type CheckerEvent,
  type EngineEvent,
  type LoadedModel,
  type PositionEvent,
  type PronunciationConfig,
  type ReferenceAsset,
  type ReferenceAssetV3,
  type SessionPolicy,
  type TilawaSession,
} from '@tilawa/core-v1';
import {createTilawa, type Tilawa} from '@tilawa/core-v1/react-native';
import type {WorkerOutbound} from '@tilawa/core';
import type {
  EngineMessage,
  RecitationEngine,
  RecitationStats,
} from '../recitationEngine';
import type {V1AssetPaths, V1ModelTier} from './assets';
import {installNativeFbank} from './nativeFbank';
import {ALL_V1_ERROR_CLASSES} from './pronunciation';
import type {V1MarkClass, V1MarkMessage, V1Timeline, WordTime} from './types';

// Tilawa v5 (@tilawa/core@2.5.1) behind the app's engine interface, running
// the 10-head v3 streaming model + V5 word verifier, matching tilawa.dev.
// Position events become word_progress, verse_match, and located / lost /
// tentative debug events; checker events (memorization + opt-in Tashkeel Beta
// & Tajweed Alpha) become v1_mark messages shown directly on confirmation.

export const V1_POLICY: SessionPolicy = {
  confirm: {after: 'next-word'},
  minConfidence: 0.6,
  countSelfCorrections: false,
  pronunciation: false,
};

/** The mic's rate, as for the 0.4 engine (RECITATION_SAMPLE_RATE). */
const SAMPLE_RATE = 16000;

/** Seconds a model frame of the place timeline stands for (wordFrames' unit). */
const FRAME_SECONDS = 0.04;

export interface V1Engine extends RecitationEngine {
  /**
   * Ends Tilawa's session while the take still listens, so the mistakes it decides
   * only at the end reach the app before shutdown. Feeding stops; stop() afterwards
   * only returns the take's last messages.
   */
  settle: () => Promise<void>;
  /** Sets the pronunciation/tajweed policy for the next take (applied on reset/start). */
  setPronunciation: (pronunciation: false | PronunciationConfig) => void;
  /** Where the follower put words so far this take. */
  timeline: () => V1Timeline;
}

/** The pieces of the SDK the adapter uses, so tests can stand in for them. */
export interface V1Sdk {
  loadModel: (
    modelPath: string,
    tier?: V1ModelTier,
    verifierPath?: string,
    requireVerifier?: boolean, // @ai
  ) => Promise<LoadedModel>;
  loadReference: (
    referencePath: string,
  ) => Promise<ReferenceAsset | ReferenceAssetV3>;
  create: (
    model: LoadedModel,
    reference: ReferenceAsset | ReferenceAssetV3,
    tier?: V1ModelTier,
  ) => Promise<Tilawa>;
}

function stripFileScheme(uri: string): string {
  return uri.startsWith('file://') ? uri.slice('file://'.length) : uri;
}

const tierSpec = (tier: V1ModelTier = 'full') => {
  const entry = MODEL_REGISTRY.tiers.find(t => t.tier === tier);
  if (!entry) throw new Error(`No ${tier} tier in the model registry`);
  return entry;
};

export const defaultV1Sdk: V1Sdk = {
  // @ai-start
  async loadModel(modelPath, tier = 'full', verifierPath, requireVerifier) {
    // @ai-end
    // @ai
    const spec = tierSpec(tier);
    const ortOpts = {executionProviders: ['cpu'], intraOpNumThreads: 1};
    const backend = await ortBackend(
      ort as never,
      stripFileScheme(modelPath),
      'onnxruntime-react-native',
      ortOpts,
    );
    const loaded: LoadedModel = {
      manifest: spec.manifest,
      backend,
      supported: spec.supported,
    };
    const vSpec = MODEL_REGISTRY.verifier;
    // @ai-start
    if (verifierPath && vSpec && vSpec.inventory === spec.manifest.inventory) {
      // @ai-end
      // @ai
      try {
        const vBackend = await ortBackend(
          ort as never,
          stripFileScheme(verifierPath),
          'onnxruntime-react-native',
          ortOpts,
        );
        loaded.wordVerifier = createWordVerifier(vSpec, vBackend);
      } catch (error) {
        // @ai-start
        if (requireVerifier) {
          await backend.release().catch(() => undefined);
          throw error;
          // @ai-end
        }
        console.warn('[recitation] v5 word verifier failed to load', error);
      }
    }
    return loaded;
  },
  async loadReference(referencePath) {
    return JSON.parse(await FileSystem.readAsStringAsync(referencePath)) as
      | ReferenceAsset
      | ReferenceAssetV3;
  },
  create: (model, reference, tier = 'full') => {
    // Before the session's listener asks for its fbank.
    installNativeFbank();
    return createTilawa({model, reference, tier, telemetry: false});
  },
};

const wordKey = (w: {surah: number; ayah: number; word: number}) =>
  `${w.surah}:${w.ayah}:${w.word}`;

// @ai-start
/** An ayah of ref-v3: its words, and their phonemes with `|` between them. */
export interface RefAyah {
  s: number;
  a: number;
  w: string[];
  p?: string;
}

/**
 * The first word after a skipped passage. Tilawa names only the first word left
 * out, and gives the phonemes of all of them as `expected`, so words are
 * counted off the reference until they cover it. Words are 0-based.
 * @param ayahs - The reference's ayahs, in mushaf order
 */
export function resumedAfter(
  ayahs: readonly RefAyah[],
  from: {surah: number; ayah: number; word: number},
  expected: string,
): {surah: number; ayah: number; word: number} | undefined {
  let left = expected.length;
  let index = ayahs.findIndex(a => a.s === from.surah && a.a === from.ayah);
  let word = from.word;
  for (; index >= 0 && index < ayahs.length; index++, word = 0) {
    const {s, a, w, p} = ayahs[index];
    const phonemes = p?.split('|') ?? [];
    if (phonemes.length !== w.length) return undefined;
    for (; word < phonemes.length; word++) {
      left -= phonemes[word].length;
      if (left > 0) continue;
      return word + 1 < phonemes.length
        ? {surah: s, ayah: a, word: word + 1}
        : {surah: s, ayah: a + 1, word: 0};
    }
  }
  return undefined;
  // @ai-end
}

export async function createTilawaV1Engine(
  // @ai-start
  // requireVerifier: fail, rather than go on without, if the verifier won't load.
  assets: V1AssetPaths & {requireVerifier?: boolean},
  // @ai-end
  onEvent: (msg: EngineMessage) => void,
  sdk: V1Sdk = defaultV1Sdk,
): Promise<V1Engine> {
  const tier: V1ModelTier = assets.tier ?? 'full';
  const loadStart = performance.now();
  const [model, reference] = await Promise.all([
    // @ai-start
    sdk.loadModel(
      assets.modelPath,
      tier,
      assets.verifierPath,
      assets.requireVerifier,
      // @ai-end
    ),
    sdk.loadReference(assets.referencePath),
  ]);
  let tilawa: Tilawa;
  try {
    tilawa = await sdk.create(model, reference, tier);
  } catch (error) {
    await model.wordVerifier?.release().catch(() => undefined);
    await model.backend.release().catch(() => undefined);
    throw error;
  }
  const refAyahs = (reference as {ayahs?: RefAyah[]}).ayahs ?? []; // @ai
  const wordCounts = new Map<string, number>();
  // @ai-start
  for (const a of refAyahs) {
    // @ai-end
    // @ai
    wordCounts.set(`${a.s}:${a.a}`, a.w.length);
  }
  const stats: RecitationStats = {
    audioSeconds: 0,
    busyMs: 0,
    ortMs: 0,
    maxFeedMs: 0,
    backlog: 0,
    loadMs: performance.now() - loadStart,
    chunks: 0,
    lastError: null,
  };

  let disposed = false;
  let session: TilawaSession | null = null;
  let unsubscribe: (() => void) | null = null;
  let settled = false;
  let pronunciation: false | PronunciationConfig = false;
  // Every call to the session goes through one chain, in call order.
  let chain: Promise<unknown> = Promise.resolve();

  // The take's places, from the locked position events.
  let words = new Map<string, WordTime>();
  let ayahEntered = new Map<string, number>();
  let path: [number, {surah: number; ayah: number; word: number}][] = [];
  let lockedAt: {surah: number; ayah: number; word: number} | null = null;
  let tracking: 'none' | 'locked' | 'searching' = 'none';
  // Ayat the cursor left, reported as recited, in order.
  let recited: {surah: number; ayah: number; confidence: number}[] = [];
  let lastConfidence = 0;

  const totalWords = (surah: number, ayah: number) =>
    wordCounts.get(`${surah}:${ayah}`) ?? 0;

  const debug = (event: string, data: Record<string, unknown>) =>
    onEvent({type: 'debug', event, at: Date.now(), data});

  function verseMatch(
    surah: number,
    ayah: number,
    confidence: number,
  ): WorkerOutbound {
    return {
      type: 'verse_match',
      surah,
      ayah,
      verse_text: '',
      surah_name: '',
      confidence,
      surrounding_verses: [],
    };
  }

  function leaveAyah(next: {surah: number; ayah: number} | null): void {
    if (!lockedAt) return;
    if (next && next.surah === lockedAt.surah && next.ayah === lockedAt.ayah) {
      return;
    }
    const {surah, ayah} = lockedAt;
    const last = recited[recited.length - 1];
    if (last && last.surah === surah && last.ayah === ayah) return;
    recited.push({surah, ayah, confidence: lastConfidence});
    onEvent(verseMatch(surah, ayah, lastConfidence));
  }

  function onPosition(e: PositionEvent): void {
    const best = e.observed[0];
    const t = e.timeMs / 1000;
    if (e.state === 'locked' && best) {
      const at = {
        surah: best.word.surah,
        ayah: best.word.ayah,
        word: best.word.word - 1,
      };
      if (tracking !== 'locked') {
        tracking = 'locked';
        debug('located', at);
      } else if (
        e.relocated &&
        (e.relocated.from.surah !== e.relocated.to.surah ||
          e.relocated.from.ayah !== e.relocated.to.ayah ||
          e.relocated.from.word !== e.relocated.to.word)
      ) {
        debug('relocated', {
          from: {
            surah: e.relocated.from.surah,
            ayah: e.relocated.from.ayah,
            word: e.relocated.from.word - 1,
          },
          to: {
            surah: e.relocated.to.surah,
            ayah: e.relocated.to.ayah,
            word: e.relocated.to.word - 1,
          },
        });
      }
      if (e.withdrawn?.length) {
        for (const w of e.withdrawn) {
          // @ai-start
          words.delete(
            wordKey({surah: w.surah, ayah: w.ayah, word: w.word - 1}),
            // @ai-end
          );
        }
      }
      lastConfidence = best.confidence;
      const key = wordKey(at);
      const before = lockedAt ? words.get(wordKey(lockedAt)) : undefined;
      if (before && lockedAt && wordKey(lockedAt) !== key) {
        before.to = Math.max(before.to, t);
      }
      const known = words.get(key);
      if (known) known.to = Math.max(known.to, t);
      else words.set(key, {from: t, to: t});
      const ayahKey = `${at.surah}:${at.ayah}`;
      if (!ayahEntered.has(ayahKey)) ayahEntered.set(ayahKey, t);
      if (!lockedAt || wordKey(lockedAt) !== key) {
        path.push([t, at]);
        leaveAyah(at);
        lockedAt = at;
        onEvent({
          type: 'word_progress',
          surah: at.surah,
          ayah: at.ayah,
          word_index: at.word,
          total_words: totalWords(at.surah, at.ayah),
          matched_indices: [],
        });
      }
      return;
    }
    if (e.state === 'lost' || e.state === 'acquiring') {
      if (tracking === 'locked') debug('lost', {state: e.state});
      tracking = 'searching';
    }
    // Not locked: the best guess, which the app shows only on the open page.
    if (tracking !== 'locked' && best) {
      debug('tentative', {
        surah: best.word.surah,
        ayah: best.word.ayah,
        word: best.word.word - 1,
        totalWords: totalWords(best.word.surah, best.word.ayah),
      });
    }
  }

  function onChecker(e: CheckerEvent): void {
    if (!ALL_V1_ERROR_CLASSES.has(e.errorClass)) return;
    // @ai-start
    const resumedAt =
      e.errorClass === 'skipped_passage' && e.expected !== undefined
        ? resumedAfter(
            refAyahs,
            {...e.location, word: e.location.word - 1},
            e.expected,
          )
        : undefined;
    // @ai-end
    const msg: V1MarkMessage = {
      type: 'v1_mark',
      id: e.id,
      state: e.state,
      errorClass: e.errorClass as V1MarkClass,
      surah: e.location.surah,
      ayah: e.location.ayah,
      word: e.location.word - 1,
      totalWords: totalWords(e.location.surah, e.location.ayah),
      audioTime: e.timeMs / 1000,
      confidence: e.confidence,
      ...(e.expected !== undefined ? {expected: e.expected} : {}),
      ...(e.observed !== undefined ? {observed: e.observed} : {}),
      ...(e.madd !== undefined ? {madd: e.madd} : {}),
      ...(resumedAt ? {resumedAt} : {}), // @ai
      ...(e.due ? {due: true as const} : {}),
    };
    onEvent(msg);
  }

  function listen(e: EngineEvent): void {
    if (disposed) return;
    if (e.type === 'position') onPosition(e);
    else if (e.type === 'checker') onChecker(e);
  }

  function currentPolicy(): SessionPolicy {
    return {
      ...V1_POLICY,
      pronunciation,
    };
  }

  function startSession(): TilawaSession {
    const next = tilawa.startFreeRecitation(currentPolicy());
    unsubscribe = next.subscribe(listen);
    session = next;
    settled = false;
    return next;
  }

  function closeSession(): void {
    unsubscribe?.();
    unsubscribe = null;
    session?.dispose();
    session = null;
  }

  function enqueue<T>(task: () => Promise<T>, fallback: T): Promise<T> {
    stats.backlog += 1;
    const result = chain.then(async () => {
      stats.backlog -= 1;
      if (disposed) return fallback;
      try {
        return await task();
      } catch (error) {
        stats.lastError =
          error instanceof Error ? error.message : String(error);
        console.warn('[recitation] v1 engine task failed', error);
        return fallback;
      }
    });
    chain = result;
    return result;
  }

  /** Ends the session once, and lets the cursor's last ayah count if it reached its end. */
  async function endSession(): Promise<void> {
    if (!session || settled) return;
    settled = true;
    await session.end();
    if (
      lockedAt &&
      lockedAt.word >= totalWords(lockedAt.surah, lockedAt.ayah) - 1
    ) {
      leaveAyah(null);
    }
  }

  function clearTake(): void {
    words = new Map();
    ayahEntered = new Map();
    path = [];
    lockedAt = null;
    tracking = 'none';
    recited = [];
    lastConfidence = 0;
    stats.audioSeconds = 0;
    stats.busyMs = 0;
    stats.maxFeedMs = 0;
    stats.chunks = 0;
    stats.lastError = null;
  }

  return {
    feed(pcm) {
      void enqueue(async () => {
        if (settled) return;
        const current = session ?? startSession();
        const start = performance.now();
        await current.pushAudio(pcm, SAMPLE_RATE);
        const elapsed = performance.now() - start;
        stats.busyMs += elapsed;
        stats.maxFeedMs = Math.max(stats.maxFeedMs, elapsed);
        stats.audioSeconds += pcm.length / SAMPLE_RATE;
        stats.chunks += 1;
      }, undefined);
    },
    settle() {
      return enqueue(endSession, undefined);
    },
    setPronunciation(next) {
      void enqueue(async () => {
        pronunciation = next;
        // If reset() already created a session with no audio pushed yet, recreate
        // it with the updated pronunciation policy before audio begins flowing.
        if (session && stats.chunks === 0 && !settled) {
          closeSession();
          startSession();
        }
      }, undefined);
    },
    stop() {
      return enqueue(async () => {
        await endSession();
        const out: WorkerOutbound[] = [];
        if (recited.length > 0) {
          out.push({
            type: 'final_sequence',
            verses: recited.map(v => ({
              surah: v.surah,
              ayah: v.ayah,
              confidence: v.confidence,
            })),
            confidence: lastConfidence,
          });
        }
        return out;
      }, [] as WorkerOutbound[]);
    },
    reset() {
      void enqueue(async () => {
        closeSession();
        clearTake();
        startSession();
      }, undefined);
    },
    // 0.4's search hint, modes, passages and structural rules: Tilawa v5 has none.
    setHint: () => undefined,
    setMode: () => undefined,
    setExpected: () => undefined,
    setStructural: () => undefined,
    correct: async () => [],
    readMelFrames: from => ({
      first: from,
      frames: 0,
      data: new Float32Array(0),
    }),
    wordFrames(word) {
      const time = words.get(wordKey(word));
      if (!time) return null;
      return {
        from: Math.floor(time.from / FRAME_SECONDS),
        to: Math.ceil(time.to / FRAME_SECONDS),
      };
    },
    ayahEnteredAt: (surah, ayah) => ayahEntered.get(`${surah}:${ayah}`) ?? null,
    wordCount: totalWords,
    getStats: () => ({...stats}),
    timeline: () => ({words, ayahEntered, path}),
    async dispose() {
      disposed = true;
      await chain.catch(() => undefined);
      closeSession();
      await tilawa.dispose();
      await model.wordVerifier?.release().catch(() => undefined);
      await model.backend.release();
    },
  };
}
