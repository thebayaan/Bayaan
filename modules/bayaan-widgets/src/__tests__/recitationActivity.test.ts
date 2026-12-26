// @ai-generated
import states from '../__fixtures__/recitationActivity.states.json';
import {isRecitationActivityState} from '../recitationActivity';

describe('isRecitationActivityState', () => {
  it('accepts the shared fixtures', () => {
    expect(states.every(isRecitationActivityState)).toBe(true);
  });

  it('rejects missing fields, non-integer numbers and non objects', () => {
    const {ayahCount: _ayahCount, ...noCount} = states[0];
    expect(isRecitationActivityState(noCount)).toBe(false);
    expect(isRecitationActivityState({...states[0], ayah: 1.5})).toBe(false);
    expect(isRecitationActivityState({...states[0], isPaused: 'no'})).toBe(
      false,
    );
    expect(isRecitationActivityState(null)).toBe(false);
  });
});
