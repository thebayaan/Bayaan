// @ai-generated
/**
 * The line layouts (mushafLineLayout.ts): which font is set on which lines,
 * and the one word Madani 1421's lines move against the 1421H print's.
 */
import {createHash} from 'crypto';

import {
  lineLayoutForRenderer,
  MADANI_1421_LINE_MOVES,
  MADANI_1421_LINES_SHA8,
  MUSHAF_LINE_LAYOUTS,
} from '../mushafLineLayout';
import {loadPageLineRows} from '../mushafTables';
import {MUSHAF_TABLES_SHA256} from '../rewayahDataManifest';

describe('lineLayoutForRenderer', () => {
  it.each([
    ['dk_v1', '1421'],
    ['dk_v2', '1421r'],
    ['dk_1441', '1441'],
    ['dk_indopak', '1421'],
    ['qcf_v2', '1421'],
    [undefined, '1421'],
  ] as const)('%s is set on the %s lines', (renderer, layout) => {
    expect(lineLayoutForRenderer(renderer)).toBe(layout);
  });

  it('lists every layout once', () => {
    expect([...MUSHAF_LINE_LAYOUTS].sort()).toEqual(['1421', '1421r', '1441']);
  });
});

describe("Madani 1421's lines", () => {
  const print = loadPageLineRows('1421');
  const madani = loadPageLineRows('1421r');
  const key = (row: {page_number: number; line_number: number}) =>
    `${row.page_number}:${row.line_number}`;

  it('names its tables by the 1421H tables and the moved words', () => {
    const moves = MADANI_1421_LINE_MOVES.map(m => `${m.page}:${m.line}`);
    const sha8 = createHash('sha256')
      .update(`${MUSHAF_TABLES_SHA256}+${moves.join(',')}`)
      .digest('hex')
      .slice(0, 8);
    expect(MADANI_1421_LINES_SHA8).toBe(sha8);
  });

  it('moves the last word of 254:6 to 254:7 and changes no other line', () => {
    expect(madani).toHaveLength(print.length);
    const changed = madani
      .map((row, i) => ({row, was: print[i]}))
      .filter(({row, was}) => JSON.stringify(row) !== JSON.stringify(was));
    expect(changed.map(({row}) => key(row))).toEqual(['254:6', '254:7']);
    const [six, seven] = changed;
    expect(six.row.first_word_id).toBe(six.was.first_word_id);
    expect(six.row.last_word_id).toBe(six.was.last_word_id - 1);
    expect(seven.row.first_word_id).toBe(seven.was.first_word_id - 1);
    expect(seven.row.last_word_id).toBe(seven.was.last_word_id);
  });

  it('keeps every line type and centring', () => {
    madani.forEach((row, i) => {
      expect(row.line_type).toBe(print[i].line_type);
      expect(row.is_centered).toBe(print[i].is_centered);
    });
  });
});
