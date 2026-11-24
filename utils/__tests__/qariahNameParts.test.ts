// @ai-generated
// Qariah (#920, TECH_DEBT #402): the name, honorific and era note of a qariah
// display name. The names come from the shipped catalog, so the test holds no
// typed Arabic.
import {splitQariahName} from '../qariahNameParts';

type CatalogEntry = {name: string; name_arabic?: string | null};
const catalog: CatalogEntry[] = require('../../assets/data/catalog.json');

function entry(english: string): CatalogEntry {
  const found = catalog.find(r => r.name.startsWith(english));
  if (!found) throw new Error(`no catalog entry for ${english}`);
  return found;
}

// The honorific of the English names: the Arabic text between the Latin
// name and the era note.
const anwar = entry('Anwar Mansour');
const HONORIFIC = anwar.name
  .replace('Anwar Mansour', '')
  .replace('(~2010s)', '')
  .trim();

describe('splitQariahName', () => {
  it('splits a Latin name, its honorific and its era note', () => {
    expect(splitQariahName(anwar.name)).toEqual({
      base: 'Anwar Mansour',
      honorific: HONORIFIC,
      era: '~2010s',
    });
  });

  it('copes with two spaces before the era note', () => {
    const mabrooka = entry('Shaykha Mabrooka');
    expect(mabrooka.name).toContain('  (');
    expect(splitQariahName(mabrooka.name)).toEqual({
      base: 'Shaykha Mabrooka',
      honorific: HONORIFIC,
      era: '~1910s',
    });
  });

  it('splits a Latin name with an honorific and no era note', () => {
    expect(splitQariahName(`Sakina Hassan ${HONORIFIC}`)).toEqual({
      base: 'Sakina Hassan',
      honorific: HONORIFIC,
      era: '',
    });
  });

  it('splits an Arabic-only name with the honorific (the Arabic catalog name)', () => {
    const arabic = anwar.name_arabic ?? '';
    const parts = splitQariahName(arabic);
    expect(parts.honorific).toBe(HONORIFIC);
    expect(parts.base.length).toBeGreaterThan(0);
    expect(parts.base).not.toContain(HONORIFIC);
    expect(parts.era.length).toBeGreaterThan(0);
    expect(arabic.startsWith(parts.base)).toBe(true);
    expect(arabic).toContain(`(${parts.era})`);
  });

  it('every catalog name with the honorific splits, in English and in Arabic', () => {
    const withHonorific = catalog.filter(r => r.name.includes(HONORIFIC));
    expect(withHonorific.length).toBeGreaterThanOrEqual(8);
    for (const r of withHonorific) {
      for (const name of [r.name, r.name_arabic ?? '']) {
        const parts = splitQariahName(name);
        expect(parts.honorific).toBe(HONORIFIC);
        expect(parts.base).not.toMatch(/[()]/);
        expect(parts.era).not.toBe('');
      }
    }
  });

  it('keeps a name with no honorific whole', () => {
    expect(splitQariahName('Zaynab Talha')).toEqual({
      base: 'Zaynab Talha',
      honorific: '',
      era: '',
    });
    // An era note alone is not split off: the name draws as before.
    expect(splitQariahName('Some Qariah (~1990s)')).toEqual({
      base: 'Some Qariah (~1990s)',
      honorific: '',
      era: '',
    });
  });

  it('keeps an Arabic-only name with no honorific whole', () => {
    const zaynab = entry('Zaynab Talha');
    const arabic = zaynab.name_arabic ?? '';
    expect(arabic).not.toBe('');
    expect(splitQariahName(arabic)).toEqual({
      base: arabic,
      honorific: '',
      era: '',
    });
  });

  it('keeps an honorific alone whole (no name before it)', () => {
    expect(splitQariahName(HONORIFIC)).toEqual({
      base: HONORIFIC,
      honorific: '',
      era: '',
    });
  });

  it('keeps every catalog name with no honorific whole', () => {
    for (const r of catalog.filter(x => !x.name.includes(HONORIFIC))) {
      expect(splitQariahName(r.name).honorific).toBe('');
      if (r.name_arabic) {
        expect(splitQariahName(r.name_arabic).honorific).toBe('');
      }
    }
  });
});
