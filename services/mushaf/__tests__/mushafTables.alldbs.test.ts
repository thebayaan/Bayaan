// @ai-generated
/**
 * LOCAL-ONLY unless BAYAAN_OVERLAY_DB_DIR is set (CI sets it); needs Node >=
 * 22.13 for node:sqlite. The generated verse index must match all 8 words DBs.
 * mushafTables.test.ts checks the layout against the Madani page codes.
 * rewayahDataManifest.test.ts runs gen-mushaf-tables.mjs --check.
 */
import {loadVerseIndex} from '../mushafTables';
import {bundledDkFile, hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';

const WORDS_BASES = [
  'dk_words',
  'dk_words_shouba',
  'dk_words_bazzi',
  'dk_words_qumbul',
  'dk_words_warsh',
  'dk_words_qaloon',
  'dk_words_doori',
  'dk_words_soosi',
];

interface SqliteDb {
  prepare(s: string): {all(): Record<string, unknown>[]};
  close(): void;
}

function readAll(base: string, sql: string): Record<string, unknown>[] {
  const {DatabaseSync} = require('node:sqlite') as {
    DatabaseSync: new (file: string, options?: object) => SqliteDb;
  };
  const db = new DatabaseSync(bundledDkFile(base), {readOnly: true});
  try {
    return db.prepare(sql).all();
  } finally {
    db.close();
  }
}

const run =
  process.env.BAYAAN_OVERLAY_DB_DIR && hasNodeSqlite()
    ? describe
    : describe.skip;

run('the generated Mushaf tables', () => {
  it.each(WORDS_BASES)('%s: the verse index is its GROUP BY', base => {
    const rows = readAll(
      base,
      'SELECT surah, ayah, MIN(id) AS first, MAX(id) AS last FROM words GROUP BY surah, ayah ORDER BY first',
    );
    const index = loadVerseIndex();
    expect(index.keys).toHaveLength(6236);
    rows.forEach((row, i) => {
      expect(index.keys[i]).toBe(`${row.surah}:${row.ayah}`);
      expect(index.first[i]).toBe(row.first);
      expect(index.last[i]).toBe(row.last);
      expect(index.surah[i]).toBe(row.surah);
      expect(index.ayah[i]).toBe(row.ayah);
    });
  });
});
