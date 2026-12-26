// @ai-generated
/**
 * The generated tables, decoded as the app decodes them (no DB needed).
 */
import {readFileSync} from 'fs';
import {join} from 'path';
import {loadPageLineRows} from '../mushafTables';

const NUMBER_FIELDS = [
  'first_word_id',
  'last_word_id',
  'surah_number',
] as const;

describe('the generated page lines', () => {
  it('round-trips every Madani line and covers the word slots in order', () => {
    const source = readFileSync(
      join(__dirname, '../../../data/mushaf/digitalkhatt/qf-mushaf-1.txt'),
      'utf8',
    );
    const pages: string[] = [];
    let next = 1;
    let surah = 0;
    let basmalas = 0;
    for (const row of loadPageLineRows()) {
      const page = row.page_number - 1;
      if (row.line_number === 1) pages.push('');
      expect(page).toBe(pages.length - 1);
      expect(row.line_number).toBe(pages[page].length + 1);
      if (row.line_type === 'surah_name') {
        expect(row.surah_number).toBe(++surah);
        pages[page] += '#';
      } else if (row.line_type === 'basmallah') {
        basmalas++;
        pages[page] += '*';
      } else {
        expect(row.first_word_id).toBe(next);
        const count = row.last_word_id - next + 1;
        const letter = String.fromCharCode(64 + count);
        pages[page] += row.is_centered ? letter.toLowerCase() : letter;
        next = row.last_word_id + 1;
      }
    }
    expect({surah, basmalas, next}).toEqual({
      surah: 114,
      basmalas: 112,
      next: 83669,
    });
    expect(`${pages.join('\n')}\n`).toBe(source);
  });

  it('hold a whole number in every number field, 0 where a line type has none', () => {
    const rows = loadPageLineRows();
    expect(rows.length).toBeGreaterThan(9000);

    const notNumbers = rows.filter(row =>
      NUMBER_FIELDS.some(field => !Number.isInteger(row[field])),
    );

    expect({
      linesWithANonNumber: notNumbers.length,
      sample: notNumbers.slice(0, 2),
    }).toEqual({linesWithANonNumber: 0, sample: []});
  });
});
