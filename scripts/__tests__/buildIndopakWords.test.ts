// @ai-generated
/**
 * scripts/indopak/build-indopak-words.mjs writes the IndoPak words DB also
 * where the temporary folder it builds the DB in is on another filesystem
 * than the repo (a tmpfs /tmp, another drive), where a rename out of that
 * folder fails with EXDEV. A preload stands in for such a folder: in the
 * script's process, a rename into or out of its temporary folder fails as it
 * does across filesystems.
 *
 * The script runs on a copy of its inputs, laid out as in the repo, with a
 * stale DB in place of the committed one. It replaces it with a DB of the
 * committed one's rows, and leaves no file behind. Needs node:sqlite (Node >=
 * 22.13), like the script; skipped without it.
 */
import {spawnSync} from 'child_process';
import {createHash} from 'crypto';
import fs from 'fs';
import os from 'os';
import path from 'path';
import {pathToFileURL} from 'url';
import {hasNodeSqlite} from '../../services/mushaf/__fixtures__/bundledDkSqlite';

const ROOT = path.resolve(__dirname, '..', '..');
const SCRIPT = 'scripts/indopak/build-indopak-words.mjs';
const OUT = 'data/mushaf/digitalkhatt/dk_words_indopak.db';
// The Uthmani words: the same schema, other text.
const STALE = 'data/mushaf/digitalkhatt/digital-khatt-v2.db';
const INPUTS = [
  SCRIPT,
  'scripts/indopak/sources/quran_text_indopak_15.json',
  STALE,
  'data/mushaf/indopak/DigitalKhattIndoPak.otf',
  'data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db',
];

// Loaded with --import before the script. syncBuiltinESMExports() hands the
// patched function to every later `import {renameSync} from 'node:fs'`.
const OTHER_FILESYSTEM_TMP = `
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import os from 'node:os';
import path from 'node:path';

const tmp = path.resolve(os.tmpdir());
const inTmp = file => {
  const resolved = path.resolve(file);
  return resolved === tmp || resolved.startsWith(tmp + path.sep);
};
const rename = fs.renameSync;
fs.renameSync = (from, to) => {
  if (inTmp(from) !== inTmp(to)) {
    const error = new Error(
      'EXDEV: cross-device link not permitted, rename ' + from + ' -> ' + to,
    );
    error.code = 'EXDEV';
    throw error;
  }
  return rename(from, to);
};
syncBuiltinESMExports();
`;

// Each run writes into its own folder under the Jest run's temp root
// (test-utils/jestGlobalSetup.js), which the teardown removes.
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'indopak-words-'));
const repo = path.join(dir, 'repo');
const childTmp = path.join(dir, 'tmp');
const preload = path.join(dir, 'other-filesystem-tmp.mjs');
afterAll(() => fs.rmSync(dir, {recursive: true, force: true}));

/** Runs `node --import <preload> <args>` with its own temporary folder. */
function runWithOtherFilesystemTmp(args: string[]) {
  return spawnSync(
    process.execPath,
    ['--no-warnings', '--import', pathToFileURL(preload).href, ...args],
    {
      cwd: repo,
      encoding: 'utf8',
      env: {...process.env, TMPDIR: childTmp, TEMP: childTmp, TMP: childTmp},
    },
  );
}

/** SHA-256 of a words DB's rows, in id order. */
function rowsSha256(file: string): string {
  const {DatabaseSync} = require('node:sqlite');
  const db = new DatabaseSync(file, {readOnly: true});
  try {
    const hash = createHash('sha256');
    for (const row of db
      .prepare(
        'SELECT id, location, surah, ayah, word, text FROM words ORDER BY id',
      )
      .all()) {
      hash.update(JSON.stringify(row));
      hash.update('\n');
    }
    return hash.digest('hex');
  } finally {
    db.close();
  }
}

(hasNodeSqlite() ? describe : describe.skip)(
  'build-indopak-words.mjs with its temporary folder on another filesystem',
  () => {
    beforeAll(() => {
      for (const input of INPUTS) {
        fs.mkdirSync(path.dirname(path.join(repo, input)), {recursive: true});
        fs.copyFileSync(path.join(ROOT, input), path.join(repo, input));
      }
      fs.copyFileSync(path.join(ROOT, STALE), path.join(repo, OUT));
      fs.mkdirSync(childTmp);
      fs.writeFileSync(preload, OTHER_FILESYSTEM_TMP);
    });

    it('stands in for one: a rename out of the temporary folder fails', () => {
      const from = path.join(childTmp, 'built.db');
      const to = path.join(repo, 'moved.db');
      const result = runWithOtherFilesystemTmp([
        '--input-type=module',
        '-e',
        `import {renameSync, writeFileSync} from 'node:fs';
         writeFileSync(${JSON.stringify(from)}, 'x');
         try {
           renameSync(${JSON.stringify(from)}, ${JSON.stringify(to)});
           console.log('renamed');
         } catch (error) {
           console.log(error.code);
         }`,
      ]);
      expect(result.stderr).toBe('');
      expect(result.stdout.trim()).toBe('EXDEV');
      fs.rmSync(from, {force: true});
    });

    it('replaces a stale DB with the committed rows, and leaves nothing behind', () => {
      const out = path.join(repo, OUT);
      const committed = rowsSha256(path.join(ROOT, OUT));
      expect(rowsSha256(out)).not.toBe(committed);

      const result = runWithOtherFilesystemTmp([path.join(repo, SCRIPT)]);
      expect(result.stderr).toBe('');
      expect(result.status).toBe(0);
      expect(result.stdout).toContain(`wrote ${OUT}`);

      expect(rowsSha256(out)).toBe(committed);
      expect(fs.readdirSync(path.dirname(out)).sort()).toEqual(
        [path.basename(STALE), path.basename(OUT)].sort(),
      );
      expect(fs.readdirSync(childTmp)).toEqual([]);
    }, 120_000);
  },
);
