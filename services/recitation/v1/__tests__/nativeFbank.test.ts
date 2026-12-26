// @ai-generated
// The native fbank's JS side: the leftover samples between pushes, the check
// against Tilawa's own frames, and the listener picking up the factory. The
// native compute is faked with Tilawa's JS Fbank run on each call's samples, so
// a correct port gives exactly what these fakes give.
import {Fbank, setFbankFactory} from '@tilawa/core-v1';
import {framesIn, HOP, MELS, NativeFbank, WINDOW} from '@/modules/bayaan-fbank';
import {
  installNativeFbank,
  maxFrameDiff,
  nativeFbankState,
  resetNativeFbankForTests,
} from '../nativeFbank';

const {createFbank} = jest.requireActual(
  '../../../../node_modules/@tilawa/core-v1/dist/runtime/fbank.js',
);

/** What the native computeFrames does, by way of a fresh JS Fbank. */
function fakeCompute(
  samples: Float32Array,
  count: number,
  out: Float32Array,
): number {
  const frames = new Fbank().push(samples.slice(0, count));
  const n = Math.min(frames.length, Math.floor(out.length / MELS));
  for (let t = 0; t < n; t++) out.set(frames[t], t * MELS);
  return n;
}

function signal(n: number): Float32Array {
  const s = new Float32Array(n);
  for (let i = 0; i < n; i++) s[i] = 0.4 * Math.sin(i / 7) * Math.cos(i / 300);
  return s;
}

afterEach(() => {
  resetNativeFbankForTests();
});

describe('NativeFbank', () => {
  test('counts frames with snip_edges', () => {
    expect(framesIn(WINDOW - 1)).toBe(0);
    expect(framesIn(WINDOW)).toBe(1);
    expect(framesIn(WINDOW + HOP - 1)).toBe(1);
    expect(framesIn(WINDOW + HOP)).toBe(2);
    expect(framesIn(7680)).toBe(46);
  });

  test('pushes in mic-sized pieces give the JS Fbank frames', () => {
    const s = signal(7680 * 3 + 517);
    const js = new Fbank();
    const native = new NativeFbank(undefined, fakeCompute);
    const want: Float32Array[] = [];
    const got: Float32Array[] = [];
    let at = 0;
    for (const size of [7680, 7680, 100, 7680, 417]) {
      const piece = s.subarray(at, at + size);
      want.push(...js.push(piece));
      got.push(...native.push(piece));
      at += size;
    }
    expect(got.length).toBe(want.length);
    expect(maxFrameDiff(got, want)).toBe(0);
  });

  test('a push shorter than a window waits for the next one', () => {
    const native = new NativeFbank(undefined, fakeCompute);
    expect(native.push(signal(WINDOW - 10))).toEqual([]);
    expect(native.push(signal(10))).toHaveLength(1);
  });

  test('a native frame count that disagrees throws', () => {
    const native = new NativeFbank(undefined, () => 0);
    expect(() => native.push(signal(WINDOW * 2))).toThrow(/0 frames/);
  });

  test('without the native module it cannot be built', () => {
    expect(() => new NativeFbank()).toThrow(/not in this build/);
  });
});

describe('installNativeFbank', () => {
  test('a native fbank that matches is handed to the listener', () => {
    const make = jest.fn(() => new NativeFbank(undefined, fakeCompute));
    const result = installNativeFbank(make);
    expect(result).toEqual({status: 'native', maxDiff: 0});
    make.mockClear();
    const fbank = createFbank();
    expect(make).toHaveBeenCalledTimes(1);
    expect(fbank).toBeInstanceOf(NativeFbank);
  });

  test('a native fbank that disagrees is not used', () => {
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    const off = (s: Float32Array, c: number, out: Float32Array) => {
      const n = fakeCompute(s, c, out);
      out[3] += 0.01;
      return n;
    };
    const result = installNativeFbank(() => new NativeFbank(undefined, off));
    expect(result.status).toBe('js');
    expect(result.status === 'js' && result.reason).toBe('mismatch');
    expect(createFbank()).toBeInstanceOf(Fbank);
    expect(warn).toHaveBeenCalled();
    warn.mockRestore();
  });

  test('a native fbank that throws is not used', () => {
    const warn = jest
      .spyOn(console, 'warn')
      .mockImplementation(() => undefined);
    const result = installNativeFbank(
      () =>
        new NativeFbank(undefined, () => {
          throw new Error('boom');
        }),
    );
    expect(result).toEqual({status: 'js', reason: 'error', detail: 'boom'});
    expect(createFbank()).toBeInstanceOf(Fbank);
    warn.mockRestore();
  });

  test('a build without it keeps the JS fbank quietly', () => {
    expect(installNativeFbank()).toEqual({
      status: 'js',
      reason: 'missing',
      detail: 'not in this build',
    });
    expect(createFbank()).toBeInstanceOf(Fbank);
  });

  test('checks once', () => {
    const make = jest.fn(() => new NativeFbank(undefined, fakeCompute));
    installNativeFbank(make);
    const calls = make.mock.calls.length;
    installNativeFbank(make);
    expect(make.mock.calls.length).toBe(calls);
    expect(nativeFbankState().status).toBe('native');
  });

  test('reset goes back to the JS fbank', () => {
    installNativeFbank(() => new NativeFbank(undefined, fakeCompute));
    resetNativeFbankForTests();
    setFbankFactory(null);
    expect(createFbank()).toBeInstanceOf(Fbank);
    expect(nativeFbankState()).toEqual({status: 'unchecked'});
  });
});

describe('maxFrameDiff', () => {
  test('different shapes are infinitely apart', () => {
    expect(maxFrameDiff([], [])).toBe(Infinity);
    expect(maxFrameDiff([new Float32Array(2)], [])).toBe(Infinity);
  });

  test('NaN is infinitely apart', () => {
    expect(maxFrameDiff([Float32Array.of(NaN)], [Float32Array.of(0)])).toBe(
      Infinity,
    );
  });
});
