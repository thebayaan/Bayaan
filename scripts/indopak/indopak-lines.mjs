// @ai-generated
/**
 * The lines renderer dk_indopak justifies: DigitalKhatt's IndoPak words
 * (data/mushaf/digitalkhatt/dk_words_indopak.db) on IndoPak's own pages
 * (PAGE_LINES_INDOPAK of services/mushaf/mushafTablesIndoPak.generated.ts,
 * decoded as services/mushaf/mushafTables.ts decodes it). Each line's text is
 * joined as DigitalKhattDataService.getLineText joins it (the slots of its
 * word range, blank ones left out, one space between), and its width is the
 * one JustService gives a stock line: STOCK_LINE_UNITS
 * (services/mushaf/dkStockLayout.ts), or the share of it INDOPAK_LINE_WIDTHS
 * gives the line, rounded. These are the lines the stock layout justifies:
 * every ayah line, and a basmala line with a width of its own (2:2, which the
 * reference sets as text, like 1:2: the IndoPak basmala is the text of 1:1).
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
export const WORDS_DB = path.join(
  ROOT,
  'data/mushaf/digitalkhatt/dk_words_indopak.db',
);
export const FONT_FILE = path.join(
  ROOT,
  'data/mushaf/indopak/DigitalKhattIndoPak.otf',
);
const TABLES = path.join(
  ROOT,
  'services/mushaf/mushafTablesIndoPak.generated.ts',
);
const MANIFEST = path.join(ROOT, 'services/mushaf/rewayahDataManifest.ts');
const STOCK_LAYOUT = path.join(ROOT, 'services/mushaf/dkStockLayout.ts');
// The ayah lines hold every word slot of the Hafs words DB once.
const WORD_SLOTS = 83668;

function fail(message) {
  throw new Error(`[indopak-lines] ${message}`);
}

function read(file, pattern, what) {
  const match = pattern.exec(fs.readFileSync(file, 'utf8'));
  if (!match) fail(`${path.relative(ROOT, file)} has no ${what}`);
  return match[1];
}

/** STOCK_LINE_UNITS of dkStockLayout.ts: the units of a full line. */
export function stockLineUnits() {
  return Number(
    read(
      STOCK_LAYOUT,
      /export const STOCK_LINE_UNITS = (\d+);/,
      'STOCK_LINE_UNITS',
    ),
  );
}

/** MUSHAF_TABLES_INDOPAK_SHA256: names the lines and widths read here. */
export function tablesSha256() {
  return read(
    MANIFEST,
    /export const MUSHAF_TABLES_INDOPAK_SHA256 =\s*'([0-9a-f]{64})'/,
    'MUSHAF_TABLES_INDOPAK_SHA256',
  );
}

/** PAGE_LINES_INDOPAK (a line code for each page) and INDOPAK_LINE_WIDTHS. */
function indoPakTables() {
  const pages = [
    ...read(
      TABLES,
      /export const PAGE_LINES_INDOPAK[^=]*=\s*\[([^\]]*)\]/,
      'PAGE_LINES_INDOPAK',
    ).matchAll(/'([^']*)'/g),
  ].map(([, codes]) => codes);
  if (pages.length === 0 || pages.some(codes => !/^[#*A-Za-z]+$/.test(codes))) {
    fail('PAGE_LINES_INDOPAK is not a line code for each page');
  }
  const widths = new Map();
  const body = read(
    TABLES,
    /export const INDOPAK_LINE_WIDTHS[^=]*=\s*\{([^}]*)\}/,
    'INDOPAK_LINE_WIDTHS',
  );
  for (const [, key, ratio] of body.matchAll(
    /['"]?(\d+:\d+)['"]?:\s*([\d.]+)/g,
  )) {
    widths.set(key, Number(ratio));
  }
  if (widths.size === 0) fail('INDOPAK_LINE_WIDTHS is empty');
  return {pages, widths};
}

/** How many pages IndoPak has: PAGE_LINES_INDOPAK's. */
export function indoPakPageCount() {
  return indoPakTables().pages.length;
}

/**
 * The lines of pages `first`..`last` (every page by default) that the stock
 * layout justifies: page, line number (from 1), index among the page's lines
 * (from 0), text, and width in font units.
 */
export function indoPakLines(first = 1, last = Infinity) {
  const units = stockLineUnits();
  const {pages, widths} = indoPakTables();
  const db = new DatabaseSync(WORDS_DB, {readOnly: true});
  const lines = [];
  let lastWord = 0;
  try {
    const textOf = db.prepare('SELECT text FROM words WHERE id = ?');
    const joined = (firstId, lastId) => {
      const parts = [];
      for (let id = firstId; id <= lastId; id++) {
        const text = textOf.get(id)?.text;
        if (text) parts.push(text);
      }
      return parts.join(' ');
    };
    const basmala = db
      .prepare(
        'SELECT min(id) AS first, max(id) AS last FROM words WHERE surah = 1 AND ayah = 1',
      )
      .get();
    pages.forEach((codes, pageIndex) => {
      const page = pageIndex + 1;
      for (let lineIndex = 0; lineIndex < codes.length; lineIndex++) {
        const code = codes[lineIndex];
        const key = `${page}:${lineIndex + 1}`;
        let text = null;
        if (code !== '#' && code !== '*') {
          // Letter n: an ayah line of n words (lower case: centred).
          const count = code.charCodeAt(0) - (code >= 'a' ? 97 : 65) + 1;
          text = joined(lastWord + 1, lastWord + count);
          lastWord += count;
        } else if (code === '*' && widths.has(key)) {
          text = joined(basmala.first, basmala.last);
        }
        if (text === null || page < first || page > last) continue;
        lines.push({
          page,
          line: lineIndex + 1,
          lineIndex,
          text,
          desiredWidth: Math.round((widths.get(key) ?? 1) * units),
        });
      }
    });
  } finally {
    db.close();
  }
  if (lastWord !== WORD_SLOTS) {
    fail(`the ayah lines hold ${lastWord} word slots, not ${WORD_SLOTS}`);
  }
  return lines;
}
