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

function run(code) {
  return execFileSync(
    process.execPath,
    [
      '--input-type=module',
      '-e',
      `import {projectPages,lineCode,verifySnapshot} from './qf-mushaf.mjs'; ${code}`,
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
