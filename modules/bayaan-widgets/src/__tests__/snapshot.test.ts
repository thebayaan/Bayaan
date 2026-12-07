import full from '../__fixtures__/snapshot.full.json';
import empty from '../__fixtures__/snapshot.empty.json';
import indopak from '../__fixtures__/snapshot.indopak.json'; // @ai
import {isWidgetSnapshot, WIDGET_SNAPSHOT_VERSION} from '../snapshot';

describe('isWidgetSnapshot', () => {
  it('accepts the shared fixtures', () => {
    expect(isWidgetSnapshot(full)).toBe(true);
    expect(isWidgetSnapshot(empty)).toBe(true);
  });

  it('rejects a future version', () => {
    expect(
      isWidgetSnapshot({...full, version: WIDGET_SNAPSHOT_VERSION + 1}),
    ).toBe(false);
  });

  it('rejects a malformed track', () => {
    const bad = {...full, upNext: [{surahId: '18'}]};
    expect(isWidgetSnapshot(bad)).toBe(false);
  });

  it('rejects non objects', () => {
    expect(isWidgetSnapshot(null)).toBe(false);
    expect(isWidgetSnapshot('x')).toBe(false);
  });

  // @ai-start
  it('accepts a last read on an IndoPak page, with its Madani page', () => {
    expect(isWidgetSnapshot(indopak)).toBe(true);
    expect(indopak.lastRead).toMatchObject({
      page: 603,
      edition: 'indopak',
      editionPage: 609,
      pageCount: 610,
    });
    // The full fixture is a Madani page: none of the edition fields.
    expect(Object.keys(full.lastRead)).toEqual([
      'page',
      'surahId',
      'surahName',
      'juz',
      'openingText',
    ]);
  });

  it('rejects edition fields of another type', () => {
    for (const fields of [
      {editionPage: '609'},
      {pageCount: '610'},
      {edition: 1},
    ]) {
      const bad = {...indopak, lastRead: {...indopak.lastRead, ...fields}};
      expect(isWidgetSnapshot(bad)).toBe(false);
    }
  });
  // @ai-end
});
