// @ai-generated
/**
 * The loudness of the microphone, as bars for the Recite sheet's waveform.
 * The listening session feeds it every chunk; each bar is 100 ms of audio,
 * scaled from -50 dB (silence, 0) to -10 dB (loud recitation, 1).
 */

/** Bars kept: about five seconds of audio. */
export const MIC_LEVEL_BARS = 48;
const SAMPLES_PER_BAR = 1600; // 100 ms at 16 kHz
const FLOOR_DB = -50;
const RANGE_DB = 40;

const EMPTY: readonly number[] = new Array<number>(MIC_LEVEL_BARS).fill(0);
let levels: readonly number[] = EMPTY;
let sumSquares = 0;
let count = 0;
const listeners = new Set<() => void>();

/** 0 to 1 for a stretch of audio with this mean square. */
export function levelOf(meanSquare: number): number {
  if (meanSquare <= 0) return 0;
  const db = 10 * Math.log10(meanSquare);
  return Math.min(1, Math.max(0, (db - FLOOR_DB) / RANGE_DB));
}

/** Adds a chunk of 16 kHz audio; a new bar every 100 ms. */
export function pushMicAudio(pcm: Float32Array): void {
  let added = false;
  let next = levels;
  for (let i = 0; i < pcm.length; i += 1) {
    sumSquares += pcm[i] * pcm[i];
    count += 1;
    if (count === SAMPLES_PER_BAR) {
      next = [...next.slice(1), levelOf(sumSquares / count)];
      sumSquares = 0;
      count = 0;
      added = true;
    }
  }
  if (!added) return;
  levels = next;
  listeners.forEach(listener => listener());
}

/** Back to silence, for a new listening session. */
export function resetMicLevels(): void {
  levels = EMPTY;
  sumSquares = 0;
  count = 0;
  listeners.forEach(listener => listener());
}

/** The bars, oldest first. The same array until a bar is added. */
export function getMicLevels(): readonly number[] {
  return levels;
}

export function subscribeMicLevels(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}
