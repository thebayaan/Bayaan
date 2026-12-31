// @ai-generated
/**
 * recentReadPageIn, on the real page editions (the generated tables; no DB):
 * a Recent reads entry of the other edition is converted by the page that
 * holds most of its words, with no anchor, and an entry of the same edition
 * keeps its page with nothing converted. convertPage is wrapped in jest.fn,
 * calling through, so the tests see each conversion.
 */
import type {PageEdition} from '@/services/mushaf/mushafLineLayout';
import {convertPage} from '@/services/mushaf/pageEditions';
import {recentReadPageIn} from '../recentReadPage';

jest.mock('@/services/mushaf/pageEditions', () => {
  const actual = jest.requireActual<
    typeof import('@/services/mushaf/pageEditions')
  >('@/services/mushaf/pageEditions');
  return {...actual, convertPage: jest.fn(actual.convertPage)};
});

const convert = convertPage as jest.MockedFunction<typeof convertPage>;

type Read = Parameters<typeof recentReadPageIn>[0];

beforeEach(() => convert.mockClear());

describe('recentReadPageIn', () => {
  it.each<[Read, PageEdition, number]>([
    [{page: 610, edition: 'indopak'}, 'madani', 604],
    [{page: 604}, 'indopak', 610],
  ])('%j in %s is page %i, converted with no anchor', (read, edition, page) => {
    expect(recentReadPageIn(read, edition)).toBe(page);
    expect(convert).toHaveBeenCalledTimes(1);
    expect(convert).toHaveBeenCalledWith(
      read.page,
      read.edition ?? 'madani',
      edition,
    );
  });

  it.each<[Read, PageEdition, number]>([
    [{page: 30}, 'madani', 30],
    [{page: 609, edition: 'indopak'}, 'indopak', 609],
  ])('%j in %s is page %i, with nothing converted', (read, edition, page) => {
    expect(recentReadPageIn(read, edition)).toBe(page);
    expect(convert).not.toHaveBeenCalled();
  });
});
