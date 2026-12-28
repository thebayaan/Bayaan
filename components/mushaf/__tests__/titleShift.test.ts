// @ai-generated
// @ai-start
import {nextTitleShift} from '../titleShift';

const SCREEN = {windowWidth: 402, limit: 90};

describe('nextTitleShift', () => {
  it('moves a title that landed left of the midline', () => {
    expect(nextTitleShift({...SCREEN, x: 101, width: 160, shift: 0})).toBe(20);
  });

  it('stays put once the shift is applied', () => {
    expect(
      nextTitleShift({...SCREEN, x: 121, width: 160, shift: 20}),
    ).toBeNull();
  });

  it('ignores a title measured before the header placed it', () => {
    // At x = 0 the shift would be 131: under the header's right buttons.
    expect(nextTitleShift({...SCREEN, x: 0, width: 140, shift: 0})).toBeNull();
    expect(nextTitleShift({...SCREEN, x: 0, width: 0, shift: 0})).toBeNull();
  });

  it('ignores a title measured while its screen is still sliding in', () => {
    expect(
      nextTitleShift({...SCREEN, x: 500, width: 140, shift: 0}),
    ).toBeNull();
  });
});
// @ai-end
