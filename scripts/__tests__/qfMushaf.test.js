const {execFileSync} = require('child_process');
const {readFileSync} = require('fs');
const {join} = require('path');

// The relevant fields on page 1 are identical in both sequence 550839
// snapshots. Tuples are [line, type, surah] or [line, verse, pos, type, glyph].
function project(id, omitEnd = false) {
  const page = {page_number: 1, mushaf_id: id};
  const records = [{...page, record_type: 'mushaf_page'}];
  for (const [
    line_number,
    a,
    b,
    char_type_name,
    text,
  ] of require('../mushaf-page-one.json')) {
    if (omitEnd && char_type_name === 'end') continue;
    const line = {...page, line_number};
    records.push(
      text
        ? {
            ...line,
            record_type: 'mushaf_word',
            verse_id: a,
            position_in_verse: b,
            char_type_name,
            text,
          }
        : {...line, record_type: 'mushaf_line', line_type: a, surah_number: b},
    );
  }
  let first = 1;
  const verses = [5, 5, 3, 4, 5, 4, 10].map((count, i) => {
    const verse = {surah: 1, ayah: i + 1, first, count};
    first += count;
    return verse;
  });
  return JSON.parse(
    run(`const {result:[page]} = projectPages(${JSON.stringify(
      records.reverse(),
    )}, ${id}, ${JSON.stringify(verses)},1);
    console.log(JSON.stringify(${id} === 1 ? page.l.map(lineCode).join('') : page));`),
  );
}

// Two opening pages, with one synthetic verse per page. At 2:181 the
// third source word (بَعْدَ مَا) occupies slots 3 and 4 of the verse.
function openingPages(id, reverse) {
  const records = [];
  for (const p of [1, 2]) {
    const page = {page_number: p, mushaf_id: id};
    records.push({...page, record_type: 'mushaf_page'});
    const line = {...page, record_type: 'mushaf_line', surah_number: p};
    records.push({...line, line_number: 1, line_type: 'surah_name'});
    if (p === 2)
      records.push({...line, line_number: 2, line_type: 'bismillah'});
    for (let n = p + 1; n <= 8; n++) {
      records.push({
        ...page,
        record_type: 'mushaf_word',
        verse_id: p,
        line_number: n,
        position_in_verse: n - p,
        char_type_name: n === 8 ? 'end' : 'word',
        text: p === 2 && n === 5 ? 'X Y' : String(n),
      });
    }
  }
  const verses = [
    {surah: 1, ayah: 1, first: 1, count: 7},
    {surah: 2, ayah: 181, first: 8, count: 7},
  ];
  if (reverse) records.reverse();
  return JSON.parse(
    run(
      `console.log(JSON.stringify(projectPages(${JSON.stringify(
        records,
      )},${id},${JSON.stringify(verses)},2)))`,
    ),
  );
}

function run(code) {
  return execFileSync(
    process.execPath,
    [
      '--input-type=module',
      '-e',
      `import {projectPages,lineCode,verifySnapshot,validateSnapshotHeader,split4077} from './qf-mushaf.mjs'; ${code}`,
    ],
    {
      cwd: join(__dirname, '..'),
      encoding: 'utf8',
      stdio: 'pipe',
      timeout: 15000,
    },
  );
}

const [major, minor] = process.versions.node.split('.').map(Number);
const sqlite = major > 22 || (major === 22 && minor >= 13);
(sqlite ? describe : describe.skip)('Content Sync layout generation', () => {
  it('projects Mushaf 1 print lines', () => {
    expect(project(1)).toBe(
      readFileSync(
        join(__dirname, '../../data/mushaf/digitalkhatt/qf-mushaf-1.txt'),
        'utf8',
      ).split('\n')[0],
    );
  });
  it('projects the 1440 glyphs, positions and centres', () => {
    expect(project(19)).toEqual(
      require('../../data/mushaf/qcf/qcf-pages.json').pages[0],
    );
  });
  it.each([1, 19])(
    'projects split slots, centres and headings in either record order for %i',
    id => {
      const pages = openingPages(id, false);
      expect(openingPages(id, true)).toEqual(pages);
      expect(pages).toMatchObject({surah: 2, basmalas: 1, next: 15});
      const second = pages.result[1].l;
      expect(second.slice(0, 2)).toEqual([
        {n: 1, k: 's', s: 2},
        {n: 2, k: 'b', s: 2},
      ]);
      expect(second.filter(line => line.c).map(line => line.n)).toEqual([4, 5]);
      expect(second[4].w).toEqual([
        [10, '2:181:3', 'X'],
        [11, '2:181:4', 'Y'],
      ]);
      expect(second[5].w).toEqual([[12, '2:181:5', '6']]);
      expect(second[7].w).toEqual([[14, '2:181:7', '8']]);
    },
  );
  it('only moves the middle glyph of the expected 40:77 pair', () => {
    expect(
      JSON.parse(run(`console.log(JSON.stringify(split4077('ﳉ','ﳊﳋ')))`)),
    ).toEqual(['ﳉﳊ', 'ﳋ']);
    expect(() => run(`split4077('ab','c')`)).toThrow('one glyph at 40:77:4');
    expect(() => run(`split4077('a','b')`)).toThrow('two glyphs at 40:77:5');
    expect(() => run(`split4077('a','bcd')`)).toThrow('two glyphs at 40:77:5');
  });
  it.each([
    [1, 'QCF V2'],
    [19, 'QCF V4 Tajweed'],
  ])(
    'checks the unique header and print dimensions for %i before loading words',
    (id, name) => {
      const header = {
        record_type: 'mushaf',
        id,
        name,
        pages_count: 604,
        lines_per_page: 15,
      };
      const check = records => {
        const snapshot = {...require('../qf-mushaf-inputs.json')[id], records};
        run(`validateSnapshotHeader(${JSON.stringify(snapshot)},${id})`);
      };
      check([header]);
      expect(() => check([])).toThrow('AssertionError');
      expect(() => check([header, header])).toThrow('AssertionError');
      for (const change of [
        {id: 2},
        {name: 'other'},
        {pages_count: 603},
        {lines_per_page: 16},
      ]) {
        expect(() => check([{...header, ...change}])).toThrow('AssertionError');
      }
    },
  );
  it('rejects a missing verse end', () => {
    expect(() => project(19, true)).toThrow('Expected QF word 1:1:5');
  });
  it.each([1, 19])('rejects changed metadata or bytes for %i', id => {
    const snapshot = {...require('../qf-mushaf-inputs.json')[id]};
    delete snapshot.sha256;
    const verify = () =>
      run(
        `verifySnapshot(Buffer.from(JSON.stringify(${JSON.stringify(
          snapshot,
        )})),${id})`,
      );
    expect(verify).toThrow('unexpected sha256');
    snapshot.sync_sequence++;
    expect(verify).toThrow('unexpected sync_sequence');
  });
});
