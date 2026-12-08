// @ai-generated
import {
  getMicLevels,
  levelOf,
  MIC_LEVEL_BARS,
  pushMicAudio,
  resetMicLevels,
  subscribeMicLevels,
} from '../micLevel';

describe('micLevel', () => {
  beforeEach(() => resetMicLevels());

  it('scales -50 dB to 0 and -10 dB to 1', () => {
    expect(levelOf(0)).toBe(0);
    expect(levelOf(1e-5)).toBe(0);
    expect(levelOf(0.1)).toBe(1);
    expect(levelOf(1e-3)).toBeCloseTo(0.5);
  });

  it('adds a bar every 1600 samples and tells listeners', () => {
    const listener = jest.fn();
    const off = subscribeMicLevels(listener);
    pushMicAudio(new Float32Array(1000).fill(0.1));
    expect(listener).not.toHaveBeenCalled();
    pushMicAudio(new Float32Array(2200).fill(0.1));
    expect(listener).toHaveBeenCalledTimes(1);
    const levels = getMicLevels();
    expect(levels).toHaveLength(MIC_LEVEL_BARS);
    expect(levels[MIC_LEVEL_BARS - 1]).toBeCloseTo(0.75);
    expect(levels[MIC_LEVEL_BARS - 2]).toBeCloseTo(0.75);
    off();
  });
});
