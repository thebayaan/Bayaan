import type {SearchHint, WorkerOutbound} from '@tilawa/core';
import {
  BayaanCore,
  type NativeV1WordUpdate,
} from '@/modules/bayaan-core';
import {SURAHS} from '@/data/surahData';
import type {
  EngineMessage,
  RecitationStats,
} from '../recitationEngine';
import type {V1AssetPaths} from './assets';
import type {V1Engine} from './engine';
import type {V1MarkMessage, V1Timeline, WordTime} from './types';

const SAMPLE_RATE = 16000;
const FRAME_SECONDS = 0.04;
const BASE64_CHARS =
  'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

/** Converts Float32 PCM [-1, 1] directly to little-endian Int16 base64 for fast native transfer. */
function float32PcmToInt16Base64(pcm: Float32Array): string {
  const byteLen = pcm.length * 2;
  const bytes = new Uint8Array(byteLen);
  for (let i = 0; i < pcm.length; i++) {
    const clamped = Math.max(-1, Math.min(1, pcm[i]));
    const s = clamped < 0 ? Math.round(clamped * 32768) : Math.round(clamped * 32767);
    bytes[i * 2] = s & 0xff;
    bytes[i * 2 + 1] = (s >> 8) & 0xff;
  }
  const chunks: string[] = [];
  for (let i = 0; i < byteLen; i += 3) {
    const b0 = bytes[i];
    const b1 = i + 1 < byteLen ? bytes[i + 1] : 0;
    const b2 = i + 2 < byteLen ? bytes[i + 2] : 0;
    const triple = (b0 << 16) | (b1 << 8) | b2;
    chunks.push(
      BASE64_CHARS[(triple >> 18) & 63] +
        BASE64_CHARS[(triple >> 12) & 63] +
        (i + 1 < byteLen ? BASE64_CHARS[(triple >> 6) & 63] : '=') +
        (i + 2 < byteLen ? BASE64_CHARS[triple & 63] : '='),
    );
  }
  return chunks.join('');
}

const wordKey = (w: {surah: number; ayah: number; word: number}) =>
  `${w.surah}:${w.ayah}:${w.word}`;

/** Computes a generous tracking range starting at `hint` (covering the page + rest of surah or adjacent short surahs). */
function trackingRangeForHint(hint: SearchHint | null): {
  fromSurah: number;
  fromAyah: number;
  toSurah: number;
  toAyah: number;
} {
  const fromSurah = Math.max(1, Math.min(114, hint?.surah ?? 1));
  const surahInfo = SURAHS[fromSurah - 1];
  const maxAyah = surahInfo?.verses_count ?? 7;
  const fromAyah = Math.max(1, Math.min(maxAyah, hint?.ayah ?? 1));

  // For short surahs (e.g. Juz Amma pages with 2-3 surahs on one page), include following surahs
  // up to ~35 ayahs so continuous recitation flows across surah boundaries seamlessly.
  let toSurah = fromSurah;
  let toAyah = Math.min(maxAyah, fromAyah + 35);
  let remaining = 35 - (toAyah - fromAyah + 1);
  while (remaining > 0 && toSurah < 114) {
    const nextSurah = SURAHS[toSurah];
    if (!nextSurah) break;
    toSurah += 1;
    const take = Math.min(nextSurah.verses_count, remaining);
    toAyah = take;
    remaining -= take;
  }

  return {fromSurah, fromAyah, toSurah, toAyah};
}

/**
 * Native Rust (`FfiHifzEngine`) + ObjC++ (`BayaanOrtSessionManager` with CoreML EP)
 * implementation of Bayaan's `V1Engine` interface.
 *
 * Keeps 100% of `RecitationTrackingService`, `RecitationMicButton`, Hide-and-Reveal,
 * live mistake markings, and all 5 native SwiftUI recitation sheets intact while moving
 * fbank extraction, ONNX acoustic inference, CTC decoding, alignment, and second-look
 * judging off the JS thread into compiled Rust + C++.
 */
export async function createRustNativeTilawaEngine(
  assets: V1AssetPaths,
  onEvent: (msg: EngineMessage) => void,
  judgePath: string | null = null,
): Promise<V1Engine> {
  const loadStart = performance.now();
  const loaded = await BayaanCore.tilawaLoadNativeV1(
    assets.modelPath,
    assets.referencePath,
    judgePath,
  );
  if (!loaded.loaded) {
    throw new Error(loaded.error ?? 'Failed to initialize native Rust Tilawa engine');
  }

  const wordCounts = new Map<string, number>();
  if (loaded.wordCounts) {
    for (const [key, count] of Object.entries(loaded.wordCounts)) {
      wordCounts.set(key, count);
    }
  }

  const stats: RecitationStats = {
    audioSeconds: 0,
    busyMs: 0,
    ortMs: 0,
    maxFeedMs: 0,
    backlog: 0,
    loadMs: loaded.loadMs ?? performance.now() - loadStart,
    chunks: 0,
    lastError: null,
  };

  let disposed = false;
  let settled = false;
  let rangeStarted = false;
  let currentHint: SearchHint | null = null;
  let chain: Promise<unknown> = Promise.resolve();

  let words = new Map<string, WordTime>();
  let ayahEntered = new Map<string, number>();
  let path: [number, {surah: number; ayah: number; word: number}][] = [];
  let lockedAt: {surah: number; ayah: number; word: number} | null = null;
  let tracking: 'none' | 'locked' | 'searching' = 'none';
  let recited: {surah: number; ayah: number; confidence: number}[] = [];
  let markCounter = 0;
  const emittedMarks = new Set<string>();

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
    recited.push({surah, ayah, confidence: 0.9});
    onEvent(verseMatch(surah, ayah, 0.9));
  }

  function processNativeUpdates(updates: NativeV1WordUpdate[]): void {
    if (disposed || updates.length === 0) return;
    const t = stats.audioSeconds;

    for (const u of updates) {
      const at = {surah: u.surah, ayah: u.ayah, word: u.wordInAyah};
      const key = wordKey(at);
      const ayahKey = `${at.surah}:${at.ayah}`;

      if (u.status === 'current' || u.status === 'revealed') {
        if (tracking !== 'locked') {
          tracking = 'locked';
          debug('located', at);
        }
        const before = lockedAt ? words.get(wordKey(lockedAt)) : undefined;
        if (before && lockedAt && wordKey(lockedAt) !== key) {
          before.to = Math.max(before.to, t);
        }
        const known = words.get(key);
        if (known) known.to = Math.max(known.to, t);
        else words.set(key, {from: t, to: t});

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
      } else if (u.status === 'mistake' || u.status === 'skipped') {
        const errorClass = u.status === 'mistake' ? 'wrong_word' : 'omitted_word';
        const dedupeKey = `${key}|${errorClass}`;
        if (!emittedMarks.has(dedupeKey)) {
          emittedMarks.add(dedupeKey);
          const msg: V1MarkMessage = {
            type: 'v1_mark',
            id: `rust-${++markCounter}`,
            state: 'confirmed',
            errorClass,
            surah: at.surah,
            ayah: at.ayah,
            word: at.word,
            totalWords: totalWords(at.surah, at.ayah),
            audioTime: t,
            confidence: 0.85,
          };
          onEvent(msg);
        }
      }
    }
  }

  async function ensureRangeStarted(): Promise<void> {
    if (rangeStarted) return;
    rangeStarted = true;
    const r = trackingRangeForHint(currentHint);
    await BayaanCore.tilawaStartNativeV1Range(
      r.fromSurah,
      r.fromAyah,
      r.toSurah,
      r.toAyah,
    );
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
        console.warn('[recitation] native Rust Tilawa task failed', error);
        return fallback;
      }
    });
    chain = result;
    return result;
  }

  async function endSession(): Promise<void> {
    if (!rangeStarted || settled) return;
    settled = true;
    const tail = await BayaanCore.tilawaFinishNativeV1Range();
    processNativeUpdates(tail);
    if (
      lockedAt &&
      lockedAt.word >= totalWords(lockedAt.surah, lockedAt.ayah) - 1
    ) {
      leaveAyah(null);
    }
    rangeStarted = false;
  }

  function clearTake(): void {
    words = new Map();
    ayahEntered = new Map();
    path = [];
    lockedAt = null;
    tracking = 'none';
    recited = [];
    emittedMarks.clear();
    settled = false;
    rangeStarted = false;
    stats.audioSeconds = 0;
    stats.busyMs = 0;
    stats.ortMs = 0;
    stats.maxFeedMs = 0;
    stats.chunks = 0;
    stats.lastError = null;
  }

  return {
    feed(pcm) {
      const b64 = float32PcmToInt16Base64(pcm);
      const samples = pcm.length;
      void enqueue(async () => {
        if (settled) return;
        await ensureRangeStarted();
        const t0 = performance.now();
        const res = await BayaanCore.tilawaFeedNativeV1PcmBase64(b64);
        const elapsed = performance.now() - t0;
        stats.busyMs += elapsed;
        stats.ortMs += res.ortMs;
        stats.maxFeedMs = Math.max(stats.maxFeedMs, elapsed);
        stats.audioSeconds += samples / SAMPLE_RATE;
        stats.chunks += 1;
        processNativeUpdates(res.updates);
      }, undefined);
    },
    settle() {
      return enqueue(endSession, undefined);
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
            confidence: 0.9,
          });
        }
        return out;
      }, [] as WorkerOutbound[]);
    },
    reset() {
      void enqueue(async () => {
        if (rangeStarted) {
          await BayaanCore.tilawaFinishNativeV1Range();
        }
        clearTake();
      }, undefined);
    },
    setHint(hint) {
      const changed =
        currentHint?.surah !== hint?.surah || currentHint?.ayah !== hint?.ayah;
      currentHint = hint;
      // If the reader turns pages before locking onto a verse, re-anchor the Rust range.
      if (changed && tracking !== 'locked' && rangeStarted && !settled) {
        void enqueue(async () => {
          if (tracking !== 'locked' && !settled) {
            rangeStarted = false;
            await ensureRangeStarted();
          }
        }, undefined);
      }
    },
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
      await BayaanCore.tilawaUnloadNativeV1();
    },
  };
}
