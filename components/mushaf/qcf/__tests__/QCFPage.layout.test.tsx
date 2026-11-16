// @ai
// QCFPage's place on the page and the commits it makes.
//
// GH #364 (the page drawn at the portrait constants in landscape): since the
// Mushaf 1440 rewrite (upstream 473a41cf0) QCFPage draws only where its
// `frame` says; main.metrics-parity.test.ts checks that main.tsx builds that
// frame from the live metrics, the same ones SkiaPage reads.
//
// TECH_DEBT #272: the rotation stage counts each commit of a page as a draw
// and drops its portrait snapshot. A page whose font is ready must not commit
// again when the font load ends: on the 2026-10-18 device run that one empty
// commit after each mount dropped the snapshot at the Mushaf 1440 turns.
// React skips such a render in the test renderer (and not on the device), so
// the guard reads the source: each font update keeps the previous state when
// it holds the same page, variant and typeface.
import {readFileSync} from 'fs';
import {join} from 'path';

const SOURCE = readFileSync(join(__dirname, '..', 'QCFPage.tsx'), 'utf8');

describe('QCFPage commits (TECH_DEBT #272)', () => {
  it('keeps the font state of a page that was already ready', () => {
    const updates = [
      ...SOURCE.matchAll(/setFonts\(previous =>\s*([^;]*?)\? previous/g),
    ];
    // The ready font at mount and the end of the font load (the plain
    // outlines that follow, when a word needs them, are a real change).
    const primaryUpdates = updates.filter(([, guard]) =>
      /previous\.primary ===/.test(guard),
    );
    expect(primaryUpdates.length).toBeGreaterThanOrEqual(2);
    for (const [, guard] of primaryUpdates) {
      expect(guard).toMatch(/previous\??\.page === pageNumber/);
      expect(guard).toMatch(/previous\.variant === variant/);
      expect(guard).toMatch(/previous\.primary === (ready|primary)/);
    }
    // No unconditional set of the fonts after the load.
    expect(SOURCE).not.toMatch(/if \(!cancelled\) setFonts\(\{/);
  });

  it('draws its view at the size of its frame', () => {
    expect(SOURCE).toMatch(/\bframe: QCFPageFrame;/);
    expect(SOURCE).toMatch(/const pageStyle = \{width, height\};/);
  });
});
