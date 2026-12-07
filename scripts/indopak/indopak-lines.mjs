// @ai-generated
/**
 * The lines renderer dk_indopak justifies: DigitalKhatt's IndoPak words
 * (data/mushaf/digitalkhatt/dk_words_indopak.db) on the 604-page Madani
 * lines (digital-khatt-15-lines.db). Each line's text is joined as
 * DigitalKhattDataService.getLineText joins it (the slots of its word range,
 * blank ones left out, one space between), and its width is the one
 * JustService gives a stock line: STOCK_LINE_UNITS, or the share of it that
 * STOCK_LINE_WIDTHS (services/mushaf/dkStockLayout.ts, read from there)
 * gives a centred line, rounded. Only ayah lines: the stock layout justifies
 * no other.
 *
 * Plain Node (>= 22.13: node:sqlite), no dependencies.
 */
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {DatabaseSync} from 'node:sqlite';

const ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '../..',
);
const DK_DIR = path.join(ROOT, 'data/mushaf/digitalkhatt');
export const WORDS_DB = path.join(DK_DIR, 'dk_words_indopak.db');
const LAYOUT_DB = path.join(DK_DIR, 'digital-khatt-15-lines.db');
const STOCK_LAYOUT = path.join(ROOT, 'services/mushaf/dkStockLayout.ts');
export const FONT_FILE = path.join(
  ROOT,
  'data/mushaf/indopak/DigitalKhattIndoPak.otf',
);

/** STOCK_LINE_UNITS and STOCK_LINE_WIDTHS, read from dkStockLayout.ts. */
function stockLineWidths() {
  const source = fs.readFileSync(STOCK_LAYOUT, 'utf8');
  const units = /export const STOCK_LINE_UNITS = (\d+);/.exec(source);
  const table = /const STOCK_LINE_WIDTHS[^{]*\{([^}]*)\}/.exec(source);
  if (!units || !table) {
    throw new Error('[indopak-lines] dkStockLayout.ts has no line widths');
  }
  const widths = new Map();
  for (const [, key, ratio] of table[1].matchAll(/'(\d+:\d+)': ([\d.]+),/g)) {
    widths.set(key, Number(ratio));
  }
  if (widths.size === 0) {
    throw new Error('[indopak-lines] STOCK_LINE_WIDTHS is empty');
  }
  return {units: Number(units[1]), widths};
}

/**
 * The ayah lines of pages `first`..`last`: page, line number (1-based),
 * index among the page's lines, text and width in font units.
 */
export function indoPakLines(first = 1, last = 604) {
  const {units, widths} = stockLineWidths();
  const words = new DatabaseSync(WORDS_DB, {readOnly: true});
  const layout = new DatabaseSync(LAYOUT_DB, {readOnly: true});
  const textOf = words.prepare('SELECT text FROM words WHERE id = ?');
  const rows = layout
    .prepare(
      'SELECT page_number, line_number, line_type, first_word_id, last_word_id FROM pages WHERE page_number BETWEEN ? AND ? ORDER BY page_number, line_number',
    )
    .all(first, last);
  const lines = [];
  let page = 0;
  let lineIndex = 0;
  for (const row of rows) {
    if (row.page_number !== page) {
      page = row.page_number;
      lineIndex = 0;
    } else {
      lineIndex += 1;
    }
    if (row.line_type !== 'ayah') continue;
    const parts = [];
    for (let id = row.first_word_id; id <= row.last_word_id; id++) {
      const text = textOf.get(id)?.text;
      if (text) parts.push(text);
    }
    const ratio = widths.get(`${row.page_number}:${row.line_number}`) ?? 1;
    lines.push({
      page: row.page_number,
      line: row.line_number,
      lineIndex,
      text: parts.join(' '),
      desiredWidth: Math.round(ratio * units),
    });
  }
  words.close();
  layout.close();
  return lines;
}
