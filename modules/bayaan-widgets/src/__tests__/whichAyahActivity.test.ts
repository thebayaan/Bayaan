// @ai-generated
import states from '../__fixtures__/whichAyahActivity.states.json';
import {isWhichAyahActivityState} from '../whichAyahActivity';

describe('isWhichAyahActivityState', () => {
  it('accepts the shared fixtures', () => {
    expect(states.every(isWhichAyahActivityState)).toBe(true);
  });

  it('rejects an unknown phase, missing fields and non objects', () => {
    expect(isWhichAyahActivityState({...states[0], phase: 'done'})).toBe(false);
    const {twins: _twins, ...noTwins} = states[1];
    expect(isWhichAyahActivityState(noTwins)).toBe(false);
    expect(isWhichAyahActivityState({...states[1], ayah: 1.5})).toBe(false);
    expect(isWhichAyahActivityState(null)).toBe(false);
  });
});
