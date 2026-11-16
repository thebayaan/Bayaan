// @ai
// Regression guard for GH #358 (and #364): both page renderers in `main.tsx`
// must get the same layout inputs. Bug #364 was born as drift between the two
// branches of one ternary: `SkiaPage` gained the layout props and `QCFPage`
// did not. Since the Mushaf 1440 rewrite (upstream 473a41cf0) `QCFPage` takes
// a `frame` that main.tsx builds from the same `metrics` that SkiaPage reads;
// Qariah's `centerShortPages` (#358) must reach both renderers with the same
// value. `DKPageView` is not exported, so this reads the source.
//
// Deliberately tolerant: it looks for `name: metrics.` / `name={metrics.` per
// field rather than matching formatted JSX, so a prettier reflow on the next
// upstream merge cannot fire it spuriously.

import {readFileSync} from 'fs';
import {join} from 'path';

const SOURCE = readFileSync(join(__dirname, '..', 'main.tsx'), 'utf8');

/** Slice out a single JSX element by tag name, from `<Tag` to its closing `/>`. */
function element(tag: string): string {
  const start = SOURCE.search(new RegExp(`<${tag}\\s`));
  expect(start).toBeGreaterThan(-1);
  const end = SOURCE.indexOf('/>', start);
  expect(end).toBeGreaterThan(start);
  return SOURCE.slice(start, end);
}

/** The object that main.tsx builds as QCFPage's frame. */
function qcfFrame(): string {
  const start = SOURCE.indexOf('const qcfFrame = useMemo<QCFPageFrame>(');
  expect(start).toBeGreaterThan(-1);
  const end = SOURCE.indexOf('}),', start);
  expect(end).toBeGreaterThan(start);
  return SOURCE.slice(start, end);
}

describe('main.tsx gives both page renderers the same layout inputs (GH #358, #364)', () => {
  it('passes the frame built from the live metrics to QCFPage', () => {
    expect(element('QCFPage')).toMatch(/\bframe=\{qcfFrame\}/);
    const frame = qcfFrame();
    // The same metrics fields that SkiaPage reads as props.
    const skia = element('SkiaPage');
    for (const [frameField, skiaProp, field] of [
      ['width', 'screenWidth', 'pageWidth'],
      ['height', 'screenHeight', 'screenHeight'],
      ['contentTop', 'paddingTop', 'paddingTop'],
      ['contentWidth', 'contentWidth', 'contentWidth'],
      ['contentHeight', 'contentHeight', 'contentHeight'],
      ['lineHeight', 'baseLineHeight', 'baseLineHeight'],
    ]) {
      expect(frame).toMatch(
        new RegExp(`\\b${frameField}: metrics\\.${field}\\b`),
      );
      expect(skia).toMatch(
        new RegExp(`\\b${skiaProp}=\\{metrics\\.${field}\\}`),
      );
    }
  });

  it('passes the same centerShortPages value to QCFPage and SkiaPage', () => {
    expect(qcfFrame()).toMatch(
      /\bcenterOpeningPages: metrics\.centerShortPages\b/,
    );
    expect(element('SkiaPage')).toMatch(
      /\bcenterShortPages=\{metrics\.centerShortPages\}/,
    );
  });
});
