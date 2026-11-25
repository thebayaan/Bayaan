/**
 * Branding invariants — Bucket A standing regression test.
 *
 * config/branding.js is CJS at runtime; its function-valued fields lazy-`require()` RN code
 * (CLAUDE.md Sprint 24 rule), so a top-level require is safe in the jest/node env. If
 * branding.js ever gains a top-level RN import, add a mock for it here. Runs as part of
 * `npm run test:ci` (Tier 1+). Each assertion maps to a real shipped bug.
 */
const branding: any = require('../branding.js');

// @ai — #897: a partial recitation that starts at 2:255 (the catalog is mocked).
jest.mock('../../utils/surahMetadata', () => ({
  getSurahMetadataSync: (_reciter: string, _rewayat: string, surah: number) =>
    surah === 2 ? {is_full: false, range: {from: 255, to: 257}} : undefined,
}));

describe('branding invariants (config/branding.js)', () => {
  it('app identity is the Qariah brand, not the inherited upstream name', () => {
    expect(branding.appName).toBe('Qariah');
  });

  it('the car and widget surah artwork base comes from EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE (TECH_DEBT #286)', () => {
    // @ai-start
    const before = process.env.EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE;
    process.env.EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE =
      'https://cdn.example.com/s/';
    try {
      jest.isolateModules(() => {
        expect(require('../branding.js').surahArtworkCdnBase).toBe(
          'https://cdn.example.com/s/',
        );
      });
    } finally {
      if (before === undefined)
        delete process.env.EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE;
      else process.env.EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE = before;
    }
    const example = require('fs').readFileSync(
      require('path').join(__dirname, '../../.env.example'),
      'utf8',
    );
    expect(example).toMatch(/^EXPO_PUBLIC_SURAH_ARTWORK_CDN_BASE=https:\/\//m);
    // @ai-end
  });

  it("App Store id is Qariah's own listing, not the inherited upstream one (S32: 'Write a Review' had deep-linked to the wrong listing)", () => {
    expect(branding.appStoreId).toBe('1594917787');
  });

  it('homeRowConfig is a non-empty array with no duplicate rows (S26: a duplicate object key shadowed the curated lineup at runtime)', () => {
    expect(Array.isArray(branding.homeRowConfig)).toBe(true);
    expect(branding.homeRowConfig.length).toBeGreaterThan(0);
    const serialized = branding.homeRowConfig.map((row: unknown) =>
      JSON.stringify(row),
    );
    expect(serialized.length).toBe(new Set(serialized).size);
  });

  it('homeRowConfig shows "Newly Added" as recitations (Sprint 48): newly-added-recitations is on', () => {
    const recitations = branding.homeRowConfig.find(
      (row: {id: string}) => row.id === 'newly-added-recitations',
    );
    expect(recitations).toBeDefined();
    expect(recitations.enabled).toBe(true);
  });

  it('homeRowConfig shows "Follow Along" (recitations) right after Continue Listening, then "Newly Added Recitations" (owner: 2026-10-20, and #847 option C on 2026-11-12)', () => {
    const visible = branding.homeRowConfig
      .filter((row: {enabled: boolean}) => row.enabled)
      .map((row: {id: string}) => row.id);
    expect(visible.slice(0, 3)).toEqual([
      'continue-listening',
      'follow-along-recitations',
      'newly-added-recitations',
    ]);
  });

  it('homeRowConfig shows "Memorize with me" right after "Newly Added Recitations" (#531 option B, owner 2026-11-06)', () => {
    const visible = branding.homeRowConfig
      .filter((row: {enabled: boolean}) => row.enabled)
      .map((row: {id: string}) => row.id);
    const at = visible.indexOf('newly-added-recitations');
    expect(at).toBeGreaterThanOrEqual(0);
    expect(visible[at + 1]).toBe('memorize-with-me');
  });

  it('the upstream "Follow Along" row of qariahs stays off (#847: Qariah lists recitations)', () => {
    const upstream = branding.homeRowConfig.find(
      (row: {id: string}) => row.id === 'follow-along',
    );
    expect(upstream).toEqual({id: 'follow-along', enabled: false});
  });

  it('the tablet sidebar shows the Qariah mark, not the inherited starburst (TECH_DEBT #355: the 3.2.2 iPad screenshots)', () => {
    const {existsSync} = require('node:fs');
    const {join} = require('node:path');
    const descriptor = Object.getOwnPropertyDescriptor(branding, 'sidebarLogo');
    // A getter: a top-level PNG require() would crash the app.config.js eval.
    expect(typeof descriptor?.get).toBe('function');
    expect(branding.sidebarLogo.light).toBeTruthy();
    expect(branding.sidebarLogo.dark).toBeTruthy();
    for (const file of ['sidebar-logo.png', 'sidebar-logo-dark.png']) {
      expect(
        existsSync(join(__dirname, '..', '..', 'assets', 'branding', file)),
      ).toBe(true);
    }
  });

  it('the HomeRowId type has the newly-added-recitations id (config/branding.d.ts)', () => {
    // RecitersView's `rowNodes` is a Record<HomeRowId, …>, so tsc then
    // requires a node for the id; this test keeps the id in the type.
    const {readFileSync} = require('node:fs');
    const {join} = require('node:path');
    const dts: string = readFileSync(
      join(__dirname, '..', 'branding.d.ts'),
      'utf8',
    );
    // The union: `export type HomeRowId =` up to the first `;` that ends a
    // line (the comments inside the union have `;` in them too).
    const match = /export type HomeRowId =([\s\S]*?);\s*$/m.exec(dts);
    expect(match).not.toBeNull();
    const union = match?.[1] ?? '';
    expect(union).toContain("| 'newly-added-recitations'");
    expect(union).toContain("| 'follow-along-recitations'");
    expect(union).toContain("| 'memorize-with-me'");
  });

  it('the "Share as Image" file carries the Qariah name (GitHub #731: the iOS share sheet showed "bayaan-share" as its title)', () => {
    expect(branding.shareImageFileName).toBe('qariah-share.png');
    expect(branding.shareImageFileName).not.toMatch(/bayaan/i);
  });

  // @ai-start #897 (TECH_DEBT #383, owner "go" on #942): Qariah set 'native',
  // so the iOS ayah list never got the player surface's scroll component and
  // a swipe down at offset 0 did not close the full player (0 of 6).
  it("the player ayah list uses upstream's scroll behavior, so a swipe down closes the iOS full player (#897)", () => {
    // QuranView reads `branding.playerMushafScrollBehavior ?? 'gorhom'`.
    expect(branding.playerMushafScrollBehavior ?? 'gorhom').toBe('gorhom');
  });

  it('a partial recitation still opens the player ayah list at its first ayah (#897, RFC-013)', () => {
    const track = {surahId: '2', reciterId: 'r1', rewayatId: 'w1'};
    expect(branding.initialPlayerVerseKey(track)).toBe('2:255');
    expect(branding.initialPlayerVerseKey({...track, surahId: '3'})).toBe(
      undefined,
    );
  });
  // @ai-end
});
