// @ai-generated
/**
 * The page edition in params: only 'madani' and 'indopak' are read, only
 * IndoPak is written (a Madani page carries no edition: page-edition decision
 * 1, stock-layout.md), and a stored anchor gives its Hafs key.
 */
import {editionParams, hafsKeyOf, parsePageEdition} from '../pageEditionParams';

describe('parsePageEdition', () => {
  it.each(['indopak', 'madani'])('reads %s', value => {
    expect(parsePageEdition(value)).toBe(value);
  });

  it.each<[string, unknown]>([
    ['another case', 'IndoPak'],
    ['an empty string', ''],
    ['a repeated param (an array)', ['indopak']],
    ['a number', 3],
    ['nothing', undefined],
  ])('reads no edition from %s', (_label, value) => {
    expect(parsePageEdition(value)).toBeUndefined();
  });
});

describe('editionParams', () => {
  it('writes the edition for IndoPak', () => {
    expect(editionParams('indopak')).toEqual({edition: 'indopak'});
  });

  it.each<['madani' | undefined]>([['madani'], [undefined]])(
    'writes no key for %s',
    edition => {
      const params = editionParams(edition);
      expect(params).toEqual({});
      expect(Object.keys(params)).toEqual([]);
    },
  );
});

describe('hafsKeyOf', () => {
  it.each([
    ['2:255', '2:255'],
    ['2:255:3', '2:255'],
  ])('gives the Hafs key of %s: %s', (key, hafsKey) => {
    expect(hafsKeyOf(key)).toBe(hafsKey);
  });

  it.each<[string | null | undefined]>([
    ['115:1'],
    ['2'],
    [''],
    [null],
    [undefined],
  ])('gives none for %p', key => {
    expect(hafsKeyOf(key)).toBeNull();
  });

  it('checks the format, not that the verse exists', () => {
    expect(hafsKeyOf('2:999')).toBe('2:999');
  });
});
