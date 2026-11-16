// @ai
// DO NOT DROP — guards the TECH_DEBT #391 hooks in two upstream files.
//
// The rules live in services/analytics/qariahEventGates.ts; the upstream files
// call them from small `@ai` hooks. A wholesale upstream take of one of these
// files is the known way to lose such lines (see ReciterProfile.tsx). The
// behavior test is qariahEventGates.test.ts. The Mushaf reader costs more
// mocking to mount than the assertion is worth, so this test reads the source
// (as main.rotationStage.test.ts does). The pause, resume, skip, autoplay and
// background rules moved to upstream's ListenSession (2026-11-16 sync); their
// hooks and checks retired with it.
import {readFileSync} from 'fs';
import {join} from 'path';

const ROOT = join(__dirname, '..', '..', '..');
const read = (file: string) => readFileSync(join(ROOT, file), 'utf8');

/** `length` characters of the source, from `start`. */
function after(source: string, start: string, length = 600): string {
  const i = source.indexOf(start);
  expect(i).toBeGreaterThan(-1);
  return source.slice(i, i + length);
}

describe('TECH_DEBT #391 hooks', () => {
  it('components/mushaf/main.tsx sends mushaf_page_opened only for the first open of a page', () => {
    const src = read('components/mushaf/main.tsx');
    expect(src).toContain('const openedPagesRef = useRef(new Set<number>())');
    const gate = after(
      src,
      'if (firstOpenInSession(openedPagesRef.current, page))',
      120,
    );
    expect(gate).toContain('analyticsService.trackMushafPageOpened(');
    expect(src.match(/trackMushafPageOpened\(/g)).toHaveLength(1);
  });

  it('services/player/store/playerStore.ts merges the seeks', () => {
    const src = read('services/player/store/playerStore.ts');
    expect(src).toContain('noteSeek(currentTrack.id, {');
    expect(src).not.toContain('analyticsService.trackPlaybackSeeked(');
  });
});
