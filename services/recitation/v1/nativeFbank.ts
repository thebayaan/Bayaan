// @ai-generated
import {Fbank, setFbankFactory} from '@tilawa/core-v1';
import {hasNativeFbank, NativeFbank} from '@/modules/bayaan-fbank';

// The follower's log-mel features in native code. Tilawa computes them in JS on
// every 480 ms chunk, which is a large share of the CPU a take costs in an
// interpreter. The native fbank is a port of the same recipe, so the first
// time a model loads it is checked against Tilawa's own on a fixed signal, and
// the follower keeps the JS one when the two disagree or the build has none.

/** Largest log-mel difference allowed between the two (float rounding). */
export const NATIVE_FBANK_TOLERANCE = 1e-3;

export type NativeFbankState =
  | {status: 'unchecked'}
  | {status: 'native'; maxDiff: number}
  | {status: 'js'; reason: 'missing' | 'mismatch' | 'error'; detail: string};

let state: NativeFbankState = {status: 'unchecked'};

/** What installNativeFbank decided, for the debug screen and tests. */
export function nativeFbankState(): NativeFbankState {
  return state;
}

/**
 * About 1.3 s of a voiced, modulated tone with a little noise and a silent
 * stretch, pushed in uneven pieces so the leftover samples carry over as they
 * do between mic chunks. Fixed, so a mismatch is the same on every run.
 */
function testSignal(): Float32Array {
  const n = 16000 + 4321;
  const s = new Float32Array(n);
  let seed = 12345;
  const noise = () => {
    seed = (Math.imul(seed, 1103515245) + 12345) >>> 0;
    return seed / 4294967296 - 0.5;
  };
  for (let i = 0; i < n; i++) {
    const t = i / 16000;
    s[i] =
      0.3 * Math.sin(2 * Math.PI * 220 * t) * Math.sin(2 * Math.PI * 3 * t) +
      0.1 * Math.sin(2 * Math.PI * 1300 * t) +
      0.05 * noise();
  }
  s.fill(0, 9000, 10200);
  return s;
}

const PIECES = [7680, 333, 4100, 7680];

function framesOf(fbank: {push: (s: Float32Array) => Float32Array[]}) {
  const signal = testSignal();
  const frames: Float32Array[] = [];
  let at = 0;
  for (let i = 0; at < signal.length; i++) {
    const size = PIECES[i % PIECES.length];
    frames.push(...fbank.push(signal.subarray(at, at + size)));
    at += size;
  }
  return frames;
}

/** The largest difference between two runs of frames; Infinity if they differ in shape. */
export function maxFrameDiff(
  a: readonly Float32Array[],
  b: readonly Float32Array[],
): number {
  if (a.length !== b.length || a.length === 0) return Infinity;
  let max = 0;
  for (let t = 0; t < a.length; t++) {
    if (a[t].length !== b[t].length) return Infinity;
    for (let m = 0; m < a[t].length; m++) {
      const d = Math.abs(a[t][m] - b[t][m]);
      if (!(d <= max)) max = Number.isNaN(d) ? Infinity : d;
    }
  }
  return max;
}

/**
 * Hands Tilawa's listener the native fbank when this build has one and it
 * gives Tilawa's frames. Checks once; later calls return the first answer.
 * @param makeNative - Builds the native fbank (tests pass a fake)
 */
export function installNativeFbank(
  makeNative: (() => NativeFbank) | null = hasNativeFbank()
    ? () => new NativeFbank()
    : null,
): NativeFbankState {
  if (state.status !== 'unchecked') return state;
  if (!makeNative) {
    state = {status: 'js', reason: 'missing', detail: 'not in this build'};
    return state;
  }
  try {
    const maxDiff = maxFrameDiff(framesOf(makeNative()), framesOf(new Fbank()));
    if (maxDiff <= NATIVE_FBANK_TOLERANCE) {
      setFbankFactory(makeNative);
      state = {status: 'native', maxDiff};
    } else {
      state = {status: 'js', reason: 'mismatch', detail: `max diff ${maxDiff}`};
    }
  } catch (error) {
    state = {
      status: 'js',
      reason: 'error',
      detail: error instanceof Error ? error.message : String(error),
    };
  }
  if (state.status === 'js' && state.reason !== 'missing') {
    console.warn('[recitation] keeping the JS fbank:', state.detail);
  }
  return state;
}

/** Back to Tilawa's own fbank and unchecked (tests). */
export function resetNativeFbankForTests(): void {
  setFbankFactory(null);
  state = {status: 'unchecked'};
}
