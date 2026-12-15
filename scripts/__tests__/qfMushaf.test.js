// @ai-generated
const {spawnSync} = require('child_process');
const {mkdtempSync, readFileSync, rmSync, writeFileSync} = require('fs');
const {tmpdir} = require('os');
const {join} = require('path');

// Reconstruct the relevant snapshot fields without shipping a 25 MB fixture.
function snapshot19() {
  const {pages} = JSON.parse(
    readFileSync(
      join(__dirname, '../../data/mushaf/qcf/qcf-pages.json'),
      'utf8',
    ),
  );
  const records = [
    {
      record_type: 'mushaf',
      id: 19,
      name: 'QCF V4 Tajweed',
      pages_count: 604,
      lines_per_page: 15,
    },
  ];
  const overrides = new Set(['2:4', '2:5', '528:9', '600:10', '602:11']);
  const joined = new Set(['2:181:4', '8:6:5', '13:37:9']);
  let last;
  let verse = 0;
  let pos = 0;
  for (const {p, l} of pages) {
    const page = {mushaf_id: 19, page_number: p};
    records.push({...page, record_type: 'mushaf_page'});
    for (const {n, k, c, s, w} of l) {
      const line = {...page, line_number: n};
      if (k !== 'a' || (c && !overrides.has(`${p}:${n}`))) {
        records.push({
          ...line,
          record_type: 'mushaf_line',
          line_type: {a: 'center', s: 'surah_name', b: 'bismillah'}[k],
          surah_number: k === 's' ? s : null,
        });
      }
      for (const [, key, text] of w ?? []) {
        if (joined.has(key)) {
          last.text += ` ${text}`;
          continue;
        }
        if (key.endsWith(':1')) {
          if (last) last.char_type_name = 'end';
          verse++;
          pos = 0;
        }
        last = {
          ...line,
          record_type: 'mushaf_word',
          verse_id: verse,
          position_in_verse: ++pos,
          char_type_name: 'word',
          text,
        };
        records.push(last);
      }
    }
  }
  last.char_type_name = 'end';
  return {
    resource_group: 'mushafs',
    resource_id: 19,
    schema_version: 1,
    records: records.reverse(),
  };
}

const [major, minor] = process.versions.node.split('.').map(Number);
const sqlite = major > 22 || (major === 22 && minor >= 13);
(sqlite ? describe : describe.skip)('Content Sync layout generation', () => {
  const check = snapshot => {
    const dir = mkdtempSync(join(tmpdir(), 'qf-layout-'));
    try {
      const file = join(dir, 'snapshot.json');
      writeFileSync(file, JSON.stringify(snapshot));
      return spawnSync(
        process.execPath,
        [
          join(__dirname, '../build-qcf-1441-layout.mjs'),
          '--snapshot',
          file,
          '--check',
        ],
        {encoding: 'utf8', timeout: 15000},
      );
    } finally {
      rmSync(dir, {recursive: true, force: true});
    }
  };
  it('round trips reversed records, joined words and missing print centres', () => {
    const result = check(snapshot19());
    expect(result.status).toBe(0);
  });
  it('rejects even one extra centred line', () => {
    const snapshot = snapshot19();
    snapshot.records.push({
      record_type: 'mushaf_line',
      mushaf_id: 19,
      page_number: 3,
      line_number: 1,
      line_type: 'center',
    });
    expect(check(snapshot).stderr).toContain('unexpected layout change');
  });
  it('rejects a missing verse end', () => {
    const snapshot = snapshot19();
    snapshot.records.splice(
      snapshot.records.findIndex(r => r.char_type_name === 'end'),
      1,
    );
    expect(check(snapshot).stderr).toContain('Expected QF word 114:6:');
  });
});
