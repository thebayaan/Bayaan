// @ai-generated
// Content Sync -> Bayaan's page model, offline. Only slot identities come
// from Digital Khatt. Neither its layout nor a font DB supplies any lines.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';

const names = {1: 'QCF V2', 19: 'QCF V4 Tajweed'};
// بَعْدَ مَا occupies two consecutive DK slots at these QF positions.
const splitAt = new Map([
  ['2:181', 3],
  ['8:6', 4],
  ['13:37', 8],
]);
// Opening frame and short surah endings confirmed against the print. A
// future snapshot with these hints already present gives the same output.
const centres = {
  1: new Set(['2:4', '2:5']),
  19: new Set(['2:4', '2:5', '528:9', '600:10', '602:11']),
};

// Pinned to the pre-migration bundles. After the three splits and the
// centre overrides, not even one other line may change without review.
export function guardLayout(id, data) {
  const expected = {
    1: '6fced72a84dff7e41920ff8067ae97e079829fd8e35b90c8183793b4520f52b5',
    19: '6aff565a126aa8485b9eada32957a2f4218344a538406ec1029d262bc55f4106',
  };
  assert.equal(
    createHash('sha256').update(data).digest('hex'),
    expected[id],
    `Mushaf ${id}: unexpected layout change; review against the bundled lines`,
  );
}

function hafsVerses() {
  const db = new DatabaseSync(
    fileURLToPath(
      new URL(
        '../data/mushaf/digitalkhatt/digital-khatt-v2.db',
        import.meta.url,
      ),
    ),
    {readOnly: true},
  );
  try {
    return db
      .prepare(
        'SELECT surah, ayah, MIN(id) AS first, COUNT(*) AS count FROM words GROUP BY surah, ayah ORDER BY first',
      )
      .all();
  } finally {
    db.close();
  }
}

// Walk the expected verse positions rather than trusting record order or
// position_in_page. This includes the end marker as each verse's last slot.
function placeWords(words, rows) {
  words.sort(
    (a, b) =>
      a.verse_id - b.verse_id || a.position_in_verse - b.position_in_verse,
  );
  let index = 0;
  let slot = 1;
  const verses = hafsVerses();
  assert.equal(verses.length, 6236);
  for (const [i, verse] of verses.entries()) {
    const key = `${verse.surah}:${verse.ayah}`;
    const split = splitAt.get(key);
    assert.equal(slot, verse.first, key);
    const count = verse.count - (split ? 1 : 0);
    for (let pos = 1; pos <= count; pos++) {
      const word = words[index++];
      const location = `${key}:${pos}`;
      assert(
        word && word.verse_id === i + 1 && word.position_in_verse === pos,
        `Expected QF word ${location}`,
      );
      assert.equal(
        word.char_type_name,
        pos === count ? 'end' : 'word',
        location,
      );
      const row = rows[word.page_number - 1][word.line_number - 1];
      const code = word.text.replaceAll(' ', '');
      assert(code.length > 0, `Missing glyph at ${location}`);
      const parts = pos === split ? [...code] : [code];
      assert.equal(parts.length, pos === split ? 2 : 1, location);
      for (const part of parts) {
        const dkPosition = slot - verse.first + 1;
        row.words.push([slot++, `${key}:${dkPosition}`, part]);
      }
    }
  }
  assert.equal(index, words.length);
  assert.equal(slot - 1, 83668);
}

export function readSnapshot(file, id) {
  const snapshot = JSON.parse(readFileSync(file, 'utf8'));
  assert.equal(snapshot.resource_group, 'mushafs');
  assert.equal(snapshot.schema_version, 1);
  assert.equal(snapshot.resource_id, id);
  const {records} = snapshot;
  const headers = records.filter(r => r.record_type === 'mushaf');
  assert.equal(headers.length, 1);
  const [header] = headers;
  assert.equal(header.id, id);
  assert.equal(header.name, names[id]);
  assert.equal(header.pages_count, 604);
  assert.equal(header.lines_per_page, 15);

  const rows = Array.from({length: 604}, (_, i) =>
    Array.from({length: i < 2 ? 8 : 15}, () => ({words: []})),
  );
  const pages = new Set();
  const words = [];
  for (const record of records) {
    if (record === header) continue;
    const {page_number: p, line_number: n, record_type: type} = record;
    assert.equal(record.mushaf_id, id);
    assert(Number.isInteger(p) && rows[p - 1], `Invalid page ${p}`);
    if (type === 'mushaf_page') {
      assert(!pages.has(p), `Duplicate page ${p}`);
      pages.add(p);
      continue;
    }
    const row = rows[p - 1][n - 1];
    assert(Number.isInteger(n) && row, `Invalid line ${p}:${n}`);
    if (type === 'mushaf_word') words.push(record);
    else {
      assert.equal(type, 'mushaf_line');
      assert(!row.hint, `Duplicate line ${p}:${n}`);
      row.hint = record;
    }
  }
  assert.equal(pages.size, 604);
  placeWords(words, rows);

  let surah = 0;
  let basmalas = 0;
  let next = 1;
  const result = rows.map((page, i) => {
    const p = i + 1;
    const l = page.map(({hint, words: w}, j) => {
      const n = j + 1;
      const where = `${p}:${n}`;
      if (hint?.line_type === 'surah_name') {
        assert.equal(w.length, 0, where);
        assert.equal(hint.surah_number, ++surah, where);
        return {n, k: 's', s: surah};
      }
      if (hint?.line_type === 'bismillah') {
        assert.equal(w.length, 0, where);
        assert(hint.surah_number == null || hint.surah_number === surah, where);
        basmalas++;
        return {n, k: 'b', s: surah};
      }
      assert(
        !hint || hint.line_type === 'center',
        `Unknown line type at ${where}`,
      );
      assert(w.length > 0 && w.length <= 26, `Invalid word count at ${where}`);
      for (const [slot] of w)
        assert.equal(slot, next++, `Word order at ${where}`);
      const line = {n, k: 'a'};
      if (hint || centres[id].has(where)) line.c = 1;
      line.w = w;
      return line;
    });
    return {p, l};
  });
  assert.equal(surah, 114);
  assert.equal(basmalas, 112);
  assert.equal(next - 1, 83668);
  return result;
}
