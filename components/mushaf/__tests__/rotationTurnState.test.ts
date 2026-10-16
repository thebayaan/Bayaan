// @ai
// When a rotation turn of the Mushaf reader is ready: only the paint of the
// page the reader was on (the target) counts, whatever paints first.
import {
  isTurnReady,
  notePainted,
  startTurn,
  targetPageFor,
} from '../rotationTurnState';

describe('rotationTurnState', () => {
  it('is not ready before the target page paints', () => {
    expect(isTurnReady(startTurn(1, 'portrait', 50))).toBe(false);
  });

  it('ignores the paint of a neighbour page', () => {
    // The remounted list mounts and paints the neighbours too, and on iOS 26
    // can show one of them before it reaches its start page.
    let turn = startTurn(1, 'portrait', 50);
    turn = notePainted(turn, 49);
    turn = notePainted(turn, 51);
    expect(isTurnReady(turn)).toBe(false);
  });

  it('is ready when the target page paints, in any order', () => {
    let turn = startTurn(1, 'landscape', 50);
    turn = notePainted(turn, 51);
    turn = notePainted(turn, 50);
    expect(isTurnReady(turn)).toBe(true);
  });

  it('keeps the same object when nothing changes', () => {
    const turn = notePainted(startTurn(1, 'portrait', 50), 50);
    expect(notePainted(turn, 50)).toBe(turn);
    expect(notePainted(turn, 49)).toBe(turn);
  });

  it('names the right page of a spread as the target in a facing-pages layout', () => {
    expect(targetPageFor(50, true)).toBe(49);
    expect(targetPageFor(49, true)).toBe(49);
    expect(targetPageFor(1, true)).toBe(1);
    expect(targetPageFor(604, true)).toBe(603);
    expect(targetPageFor(50, false)).toBe(50);
  });
});
