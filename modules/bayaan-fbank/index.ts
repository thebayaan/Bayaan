// @ai-generated
import {requireOptionalNativeModule} from 'expo';

// Log-mel features for the recitation follower in native code: the same
// frames as Tilawa's JS Fbank (25 ms window, 10 ms shift, snip_edges, 80 bins),
// without paying for them in the JS interpreter on every 480 ms chunk.

interface BayaanFbankNative {
  /**
   * Writes every complete frame of the first `count` samples into `out`,
   * 80 floats a frame, at most out.length / 80 of them.
   * @returns the frames written
   */
  computeFrames: (
    samples: Float32Array,
    count: number,
    out: Float32Array,
    highFrequency: number,
  ) => number;
}

export const MELS = 80;
export const WINDOW = 400;
export const HOP = 160;
/** Tilawa's default upper mel edge: 400 Hz under Nyquist at 16 kHz. */
export const DEFAULT_HIGH_FREQUENCY = 16000 / 2 - 400;

// Missing in a build older than this JS (an update over the air) and in tests.
const native = requireOptionalNativeModule<BayaanFbankNative>('BayaanFbank');

/** Whether this build has the native fbank. */
export function hasNativeFbank(): boolean {
  return native != null;
}

/** Frames a run of `count` samples holds, with snip_edges. */
export function framesIn(count: number): number {
  return count >= WINDOW ? Math.floor((count - WINDOW) / HOP) + 1 : 0;
}

type Compute = BayaanFbankNative['computeFrames'];

/**
 * A streaming fbank with Tilawa's push(): samples in, every newly complete
 * frame out. The leftover samples wait here for the next push; the native
 * side keeps no state between calls.
 */
export class NativeFbank {
  private pending = new Float32Array(0);
  private readonly compute: Compute;

  constructor(
    private readonly highFrequency: number = DEFAULT_HIGH_FREQUENCY,
    compute?: Compute,
  ) {
    const run = compute ?? native?.computeFrames;
    if (!run) throw new Error('The native fbank is not in this build');
    this.compute = run;
  }

  push(samples: Float32Array): Float32Array[] {
    let buf: Float32Array;
    if (this.pending.length === 0) {
      buf = samples;
    } else {
      buf = new Float32Array(this.pending.length + samples.length);
      buf.set(this.pending);
      buf.set(samples, this.pending.length);
    }
    const want = framesIn(buf.length);
    if (want === 0) {
      this.pending = buf.slice();
      return [];
    }
    const out = new Float32Array(want * MELS);
    const got = this.compute(buf, buf.length, out, this.highFrequency);
    if (got !== want) {
      throw new Error(`The native fbank made ${got} frames, not ${want}`);
    }
    this.pending = buf.slice(got * HOP);
    const frames: Float32Array[] = [];
    for (let t = 0; t < got; t++) {
      frames.push(out.subarray(t * MELS, (t + 1) * MELS));
    }
    return frames;
  }
}
