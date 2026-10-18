// @ai
// DO NOT DROP — guards the wiring of the rotation stage in main.tsx.
//
// Without the stage, an iOS rotation of the reader shows a blank page, then a
// cropped page or two pages side by side for about 0.3 s (the 2026-10-16
// rotation-artifact report). The stage needs three lines in main.tsx, and a
// wholesale upstream take of that file is the known way to lose such lines
// (see ReciterProfile.tsx). Like `main.metrics-parity.test.ts`, this reads
// the source: mounting `MushafViewer` would cost more mocking than the
// assertion is worth.
import {readFileSync} from 'fs';
import {join} from 'path';

const SOURCE = readFileSync(join(__dirname, '..', 'main.tsx'), 'utf8');

function element(tag: string): string {
  const start = SOURCE.indexOf(`<${tag}`);
  expect(start).toBeGreaterThan(-1);
  const end = SOURCE.indexOf('/>', start);
  expect(end).toBeGreaterThan(start);
  return SOURCE.slice(start, end);
}

describe('main.tsx wires the rotation stage', () => {
  it('wraps every list branch in MushafRotationStage', () => {
    const open = SOURCE.indexOf('<MushafRotationStage');
    const close = SOURCE.indexOf('</MushafRotationStage>');
    expect(open).toBeGreaterThan(-1);
    expect(close).toBeGreaterThan(open);
    const inside = SOURCE.slice(open, close);
    for (const branch of [
      '<ContinuousMushafView',
      '<ContinuousListView',
      '<FlatList',
    ]) {
      expect(inside).toContain(branch);
    }
  });

  it('reports the paint of BOTH page renderers to the stage', () => {
    // The stage uncovers the new layout when the current page reports. A
    // renderer that does not report keeps the cover up to its timeout.
    expect(element('SkiaPage')).toMatch(/onReady=\{handleReady\}/);
    expect(element('QCFPage')).toMatch(/onReady=\{handleReady\}/);
    expect(SOURCE).toMatch(/rotationStage\.notePagePainted\(pageNumber\)/);
  });

  it('gives each page view the testID that the stage looks for', () => {
    // The stage lifts its cover only when this view is on screen.
    expect(SOURCE).toMatch(/testID=\{mushafPageTestID\(pageNumber\)\}/);
  });

  it("keeps the reader's page when a spread shows it", () => {
    // Without this, an iPad turn to landscape and back moved an even page to
    // the odd page beside it (#258 keeps the page across a turn).
    expect(SOURCE).toMatch(/pageForSpread\(\s*currentPageRef\.current,/);
    expect(SOURCE).toMatch(/currentPageRef\.current = currentPage;/);
  });

  it('gives the stage the picture sources (TECH_DEBT #272)', () => {
    // Without them the portrait snapshot of a turn could come back after a
    // setting, a highlight or the theme changed in landscape.
    const open = SOURCE.indexOf('<MushafRotationStage');
    const end = SOURCE.indexOf('>', SOURCE.indexOf('backdropColor', open));
    expect(SOURCE.slice(open, end)).toMatch(
      /pictureSources=\{PICTURE_SOURCES\}/,
    );
  });

  it('keeps the page reveal gate (opacity 0 until the text paints)', () => {
    expect(SOURCE).toMatch(
      /const \[pageReady, setPageReady\] = useState\(false\)/,
    );
  });
});
