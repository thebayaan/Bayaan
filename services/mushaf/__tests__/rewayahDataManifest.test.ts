/**
 * Guards contract C4: services/mushaf/rewayahDataManifest.ts must hold the
 * sha256 of exactly the Digital Khatt DB assets DigitalKhattDataService
 * bundles. On-device copies are named from these hashes, so a stale manifest
 * would let installed apps keep reading an outdated copy of corrected text.
 *
 * The manifest also keys the saved layouts on the generated tables
 * (mushafTables.generated.ts), and gen-manifest.mjs fails while the tables are
 * stale against the DBs they were generated from.
 *
 * Fix a failure with: node scripts/rewayah/gen-mushaf-tables.mjs (when the
 * tables are stale), then node scripts/rewayah/gen-manifest.mjs
 * @ai The same holds for the page lines of the 1441H print
 * (mushafTables1441.generated.ts, Madani 1441): when they are stale, run node
 * scripts/rewayah/gen-mushaf-tables-1441.mjs before gen-manifest.mjs.
 * @ai And for IndoPak's own pages and their line widths
 * (mushafTablesIndoPak.generated.ts): when they are stale, run node
 * scripts/rewayah/gen-mushaf-tables-indopak.mjs before gen-manifest.mjs.
 *
 * Plain Node APIs only (fs, crypto, child_process), so it runs under the
 * Node 20 CI job; only the full tables check needs node:sqlite (Node >= 22.13).
 */
jest.mock('@react-native-async-storage/async-storage', () =>
  require('@react-native-async-storage/async-storage/jest/async-storage-mock'),
);

import {execFileSync, spawnSync} from 'child_process'; // @ai
import {createHash} from 'crypto';
// @ai-start
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'fs';
import os from 'os';
// @ai-end
import path from 'path';

import {
  MUSHAF_TABLES_1441_SHA256, // @ai
  MUSHAF_TABLES_INDOPAK_SHA256, // @ai
  MUSHAF_TABLES_SHA256,
  REWAYAH_DATA_MANIFEST,
  REWAYAH_DATA_MD5,
} from '../rewayahDataManifest';
import {hasNodeSqlite} from '../__fixtures__/bundledDkSqlite';
import {
  getBundledDkDbAssetFiles,
  getCurrentDbNamesByBase,
  getRewayahDataIdentity,
} from '../DigitalKhattDataService';
import {ALL_REWAYAH_IDS, hasTextData} from '@/services/rewayah/RewayahIdentity';

const REPO_ROOT = path.resolve(__dirname, '..', '..', '..');
const ASSET_DIR = path.join(REPO_ROOT, 'data', 'mushaf', 'digitalkhatt');
const SERVICE_SOURCE = readFileSync(
  path.join(REPO_ROOT, 'services', 'mushaf', 'DigitalKhattDataService.ts'),
  'utf8',
);

function sha256(file: string): string {
  return createHash('sha256')
    .update(readFileSync(path.join(ASSET_DIR, file)))
    .digest('hex');
}

// @ai-start
function md5(file: string): string {
  return createHash('md5')
    .update(readFileSync(path.join(ASSET_DIR, file)))
    .digest('hex');
}
// @ai-end

function requiredDbAssets(source: string): string[] {
  const re =
    /require\(\s*['"]\.\.\/\.\.\/data\/mushaf\/digitalkhatt\/([^'"/\\]+\.db)['"]\s*\)/g;
  return [...new Set([...source.matchAll(re)].map(m => m[1]))].sort();
}

describe('rewayahDataManifest (contract C4)', () => {
  const manifestFiles = Object.keys(REWAYAH_DATA_MANIFEST).sort();

  it('covers exactly the DB assets DigitalKhattDataService requires', () => {
    const required = requiredDbAssets(SERVICE_SOURCE);
    expect(required.length).toBeGreaterThanOrEqual(8);
    expect(required).toContain('digital-khatt-v2.db');
    // The source of the generated page lines: never bundled.
    expect(required).not.toContain('digital-khatt-15-lines.db');
    expect(manifestFiles).toEqual(required);
    expect([...getBundledDkDbAssetFiles()].sort()).toEqual(required);
  });

  it('keys every bundled asset by its own file name', () => {
    const pairs = [
      ...SERVICE_SOURCE.matchAll(
        /'([^']+\.db)':\s*require\(\s*'\.\.\/\.\.\/data\/mushaf\/digitalkhatt\/([^']+\.db)'\s*\)/g,
      ),
    ];
    expect(pairs.length).toBe(manifestFiles.length);
    for (const [, key, file] of pairs) expect(key).toBe(file);
  });

  it.each(Object.entries(REWAYAH_DATA_MANIFEST))(
    '%s hash matches the file on disk',
    (file, hash) => {
      expect(statSync(path.join(ASSET_DIR, file)).size).toBeGreaterThan(0);
      expect(hash).toMatch(/^[0-9a-f]{64}$/);
      expect(sha256(file)).toBe(hash);
    },
  );

  // @ai-start
  it('holds the md5 of exactly the same assets, matching the files on disk', () => {
    expect(Object.keys(REWAYAH_DATA_MD5).sort()).toEqual(manifestFiles);
    for (const [file, hash] of Object.entries(REWAYAH_DATA_MD5)) {
      expect(hash).toMatch(/^[0-9a-f]{32}$/);
      expect(md5(file)).toBe(hash);
    }
  });
  // @ai-end

  it('resolves an identity and a unique on-device name for every rewayah with text', () => {
    const withText = ALL_REWAYAH_IDS.filter(hasTextData);
    expect(withText.length).toBe(8);
    for (const rewayah of withText) {
      const identity = getRewayahDataIdentity(rewayah);
      expect(identity).not.toBeNull();
      expect(identity?.wordsSha8).toMatch(/^[0-9a-f]{8}$/);
      expect(identity?.layoutSha8).toBe(MUSHAF_TABLES_SHA256.slice(0, 8));
    }
    // Throws if two assets would share an on-device base name.
    const names = getCurrentDbNamesByBase();
    expect(new Set(names.values()).size).toBe(names.size);
    expect(names.get('dk_words')).toBe(
      `dk_words.${REWAYAH_DATA_MANIFEST['digital-khatt-v2.db'].slice(0, 8)}.db`,
    );
    expect(names.has('dk_layout')).toBe(false);
  });

  it.each([
    'data/mushaf/digitalkhatt/qf-mushaf-1.txt',
    'services/mushaf/mushafTables.generated.ts',
    'services/mushaf/rewayahDataManifest.ts',
  ])('preserves the bytes of %s on checkout with core.autocrlf', file => {
    const git = (...args: string[]) =>
      execFileSync('git', args, {cwd: REPO_ROOT});
    const checkout = git(
      '-c',
      'core.autocrlf=true',
      'cat-file',
      '--filters',
      `:${file}`,
    );
    expect(checkout.equals(git('cat-file', 'blob', `:${file}`))).toBe(true);
  });

  it('is byte-identical to what gen-manifest.mjs generates', () => {
    // Throws (non-zero exit) when the committed manifest is stale.
    const out = execFileSync(
      process.execPath,
      [
        path.join(REPO_ROOT, 'scripts', 'rewayah', 'gen-manifest.mjs'),
        '--check',
      ],
      {cwd: REPO_ROOT, encoding: 'utf8'},
    );
    expect(out).toContain('up to date');
  });

  // @ai-start
  it('is checked before every release build, but not in development', () => {
    const {scripts} = JSON.parse(
      readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8'),
    ) as {scripts: Record<string, string>};
    const check = 'node scripts/rewayah/gen-manifest.mjs --check';
    expect(scripts['check:rewayah-manifest']).toBe(check);
    // EAS runs this npm hook first on every build, in the cloud or --local.
    expect(scripts['eas-build-pre-install']).toBe(check);
    // Local iOS release archives.
    for (const name of ['ios:archive', 'ios:archive:upload']) {
      expect(scripts[name].startsWith(`${check} && `)).toBe(true);
    }
    for (const name of ['start', 'ios', 'android', 'test', 'test:ci']) {
      expect(scripts[name]).not.toContain('gen-manifest');
    }
  });

  describe('in a copy of the scripts', () => {
    // IndoPak's sources: the layout DB of its pages, the vendored widths and
    // the measured ones.
    const INDOPAK_LAYOUT =
      'data/mushaf/legacy/indopak/qudratullah-indopak-15-lines.db';
    const INDOPAK_WIDTHS =
      'scripts/indopak/sources/indopak_15_line_widths.json';
    const INDOPAK_MEASURED_WIDTHS =
      'scripts/indopak/sources/indopak_15_line_widths_measured.json';
    let root = '';
    let assetDir = '';
    let script = '';
    let qcfPages = '';
    beforeEach(() => {
      root = mkdtempSync(path.join(os.tmpdir(), 'gen-manifest-'));
      assetDir = path.join(root, 'data', 'mushaf', 'digitalkhatt');
      script = path.join(root, 'scripts', 'rewayah', 'gen-manifest.mjs');
      qcfPages = path.join(root, 'data', 'mushaf', 'qcf', 'qcf-pages.json');
      mkdirSync(assetDir, {recursive: true});
      mkdirSync(path.dirname(script), {recursive: true});
      mkdirSync(path.join(root, 'services', 'mushaf'), {recursive: true});
      mkdirSync(path.dirname(qcfPages), {recursive: true});
      writeFileSync(qcfPages, "the 1441H print's lines");
      for (const [file, content] of [
        [INDOPAK_LAYOUT, 'the IndoPak layout'],
        [INDOPAK_WIDTHS, 'the IndoPak widths'],
        [INDOPAK_MEASURED_WIDTHS, 'the measured IndoPak widths'],
      ]) {
        mkdirSync(path.dirname(path.join(root, file)), {recursive: true});
        writeFileSync(path.join(root, file), content);
      }
      copyFileSync(
        path.join(REPO_ROOT, 'scripts', 'rewayah', 'gen-manifest.mjs'),
        script,
      );
      writeFileSync(
        path.join(root, 'services', 'mushaf', 'DigitalKhattDataService.ts'),
        "const DK = {'a.db': require('../../data/mushaf/digitalkhatt/a.db')};\n",
      );
      writeFileSync(path.join(assetDir, 'a.db'), 'first version');
      writeFileSync(
        path.join(assetDir, 'qf-mushaf-1.txt'), // @ai
        'the layout source',
      );
      writeTables('tables 1');
    });
    afterEach(() => rmSync(root, {recursive: true, force: true}));

    // What gen-mushaf-tables.mjs writes: the tables and the sha256 of each DB
    // they come from. Then, unless `lines1441` is false, what
    // gen-mushaf-tables-1441.mjs writes after it (writeTables1441), and
    // unless `linesIndoPak` is false, what gen-mushaf-tables-indopak.mjs
    // writes after it (writeTablesIndoPak).
    function writeTables(
      data: string,
      {lines1441 = true, linesIndoPak = true} = {},
    ) {
      const source = (file: string) =>
        `//   ${createHash('sha256')
          .update(readFileSync(path.join(assetDir, file)))
          .digest('hex')} ${file}`;
      writeFileSync(
        path.join(root, 'services', 'mushaf', 'mushafTables.generated.ts'),
        [source('qf-mushaf-1.txt'), source('a.db'), data, ''].join('\n'),
      );
      if (lines1441) writeTables1441('lines 1441');
      if (linesIndoPak) writeTablesIndoPak('lines IndoPak');
    }
    // What gen-mushaf-tables-1441.mjs writes: the 1441H print's lines, with
    // the sha256 of qcf-pages.json and of the data of the tables (the file
    // without its header) they are checked against.
    function writeTables1441(data: string) {
      const hashOf = (content: string | Buffer) =>
        createHash('sha256').update(content).digest('hex');
      const tables = readFileSync(
        path.join(root, 'services', 'mushaf', 'mushafTables.generated.ts'),
        'utf8',
      ).replace(/^(?:\/\/.*\n)*/, '');
      writeFileSync(
        path.join(root, 'services', 'mushaf', 'mushafTables1441.generated.ts'),
        [
          `//   ${hashOf(readFileSync(qcfPages))} qcf-pages.json`,
          `//   ${hashOf(tables)} mushafTables.generated.ts`,
          '',
          data,
          '',
        ].join('\n'),
      );
    }
    // What gen-mushaf-tables-indopak.mjs writes: IndoPak's own pages and
    // their line widths, with the sha256 of the layout DB, of the widths and
    // of the data of the tables (the file without its header) they are
    // checked against.
    function writeTablesIndoPak(data: string) {
      const hashOf = (content: string | Buffer) =>
        createHash('sha256').update(content).digest('hex');
      const tables = readFileSync(
        path.join(root, 'services', 'mushaf', 'mushafTables.generated.ts'),
        'utf8',
      ).replace(/^(?:\/\/.*\n)*/, '');
      writeFileSync(
        path.join(
          root,
          'services',
          'mushaf',
          'mushafTablesIndoPak.generated.ts',
        ),
        [
          ...[INDOPAK_LAYOUT, INDOPAK_WIDTHS, INDOPAK_MEASURED_WIDTHS].map(
            file =>
              `//   ${hashOf(
                readFileSync(path.join(root, file)),
              )} ${path.basename(file)}`,
          ),
          `//   ${hashOf(tables)} mushafTables.generated.ts`,
          '',
          data,
          '',
        ].join('\n'),
      );
    }
    const run = (...args: string[]) =>
      spawnSync(process.execPath, [script, ...args], {
        cwd: root,
        encoding: 'utf8',
      });
    const manifestKey = (name: string) =>
      new RegExp(`${name} =\\s*'([0-9a-f]{64})'`).exec(
        readFileSync(
          path.join(root, 'services', 'mushaf', 'rewayahDataManifest.ts'),
          'utf8',
        ),
      )?.[1];
    const tablesKey = () => manifestKey('MUSHAF_TABLES_SHA256');
    const tables1441Key = () => manifestKey('MUSHAF_TABLES_1441_SHA256');
    const tablesIndoPakKey = () => manifestKey('MUSHAF_TABLES_INDOPAK_SHA256');

    it('fails the check once the tables change without a new manifest', () => {
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);

      writeTables('tables 2');
      const stale = run('--check');
      expect(stale.status).toBe(1);
      expect(stale.stderr).toContain('rewayahDataManifest.ts is stale');
    });

    it.each(['qf-mushaf-1.txt', 'a.db'])(
      // @ai
      'fails every run once %s changes, until the tables are generated again',
      file => {
        expect(run().status).toBe(0);
        const key = tablesKey();

        writeFileSync(path.join(assetDir, file), 'corrected version');
        for (const stale of [run(), run('--check')]) {
          expect(stale.status).toBe(1);
          expect(stale.stderr).toContain(
            `mushafTables.generated.ts is stale: ${file} changed`,
          );
        }

        writeTables('tables 2');
        expect(run().status).toBe(0);
        expect(run('--check').status).toBe(0);
        expect(tablesKey()).not.toBe(key);
      },
    );

    it('does not count the readings index as a source of the tables', () => {
      const service = path.join(
        root,
        'services',
        'mushaf',
        'DigitalKhattDataService.ts',
      );
      const requireOf = (file: string) =>
        `'${file}': require('../../data/mushaf/digitalkhatt/${file}')`;
      // An auxiliary DB, read only through readAuxDb: bundled and in the
      // manifest, but the tables are not made from it.
      writeFileSync(path.join(assetDir, 'dk_readings.db'), 'the readings');
      writeFileSync(
        service,
        `const DK = {${requireOf('a.db')}, ${requireOf('dk_readings.db')}};\n`,
      );
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(
        readFileSync(
          path.join(root, 'services', 'mushaf', 'rewayahDataManifest.ts'),
          'utf8',
        ),
      ).toContain("'dk_readings.db'");

      // Any other new DB still has to be one the tables name.
      writeFileSync(path.join(assetDir, 'b.db'), 'another words DB');
      writeFileSync(
        service,
        `const DK = {${requireOf('a.db')}, ${requireOf('b.db')}};\n`,
      );
      const other = run('--check');
      expect(other.status).toBe(1);
      expect(other.stderr).toContain('was generated from other DBs');
    });

    it('keeps the key when a DB changes but the tables do not', () => {
      expect(run().status).toBe(0);
      const key = tablesKey();

      // A text fix in a words DB: the header names its new hash, and the
      // verse index and the page lines stay the same.
      writeFileSync(path.join(assetDir, 'a.db'), 'a text fix');
      expect(run().status).toBe(1);
      writeTables('tables 1');
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(tablesKey()).toBe(key);
    });

    it('fails every run once qcf-pages.json changes, until the 1441H lines are generated again', () => {
      expect(run().status).toBe(0);
      const key = tablesKey();
      const key1441 = tables1441Key();
      expect(key1441).toMatch(/^[0-9a-f]{64}$/);
      expect(key1441).not.toBe(key);

      writeFileSync(qcfPages, 'a corrected print');
      for (const stale of [run(), run('--check')]) {
        expect(stale.status).toBe(1);
        expect(stale.stderr).toContain(
          'mushafTables1441.generated.ts is stale: qcf-pages.json changed',
        );
      }

      writeTables1441('lines 1441, corrected');
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(tables1441Key()).not.toBe(key1441);
      // The 1421H tables keep their key, and every layout saved on them.
      expect(tablesKey()).toBe(key);
    });

    it('fails every run once the tables change, until the 1441H lines are checked against them again', () => {
      expect(run().status).toBe(0);
      const key1441 = tables1441Key();

      writeTables('tables 2', {lines1441: false});
      for (const stale of [run(), run('--check')]) {
        expect(stale.status).toBe(1);
        expect(stale.stderr).toContain(
          'mushafTables1441.generated.ts is stale: mushafTables.generated.ts changed',
        );
      }

      // The same lines of the same print: the key stays.
      writeTables1441('lines 1441');
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(tables1441Key()).toBe(key1441);
    });

    it('fails without the 1441H lines', () => {
      rmSync(
        path.join(root, 'services', 'mushaf', 'mushafTables1441.generated.ts'),
      );
      const missing = run();
      expect(missing.status).toBe(1);
      expect(missing.stderr).toContain(
        'mushafTables1441.generated.ts not found',
      );
    });

    it.each([INDOPAK_LAYOUT, INDOPAK_WIDTHS, INDOPAK_MEASURED_WIDTHS])(
      'fails every run once %s changes, until the IndoPak lines are generated again',
      file => {
        expect(run().status).toBe(0);
        const key = tablesKey();
        const key1441 = tables1441Key();
        const keyIndoPak = tablesIndoPakKey();
        expect(keyIndoPak).toMatch(/^[0-9a-f]{64}$/);
        expect(new Set([key, key1441, keyIndoPak]).size).toBe(3);

        writeFileSync(path.join(root, file), 'a corrected version');
        for (const stale of [run(), run('--check')]) {
          expect(stale.status).toBe(1);
          expect(stale.stderr).toContain(
            `mushafTablesIndoPak.generated.ts is stale: ${path.basename(
              file,
            )} changed`,
          );
        }

        writeTablesIndoPak('lines IndoPak, corrected');
        expect(run().status).toBe(0);
        expect(run('--check').status).toBe(0);
        expect(tablesIndoPakKey()).not.toBe(keyIndoPak);
        // The 1421H and 1441H tables keep their keys.
        expect(tablesKey()).toBe(key);
        expect(tables1441Key()).toBe(key1441);
      },
    );

    it('fails every run once the tables change, until the IndoPak lines are checked against them again', () => {
      expect(run().status).toBe(0);
      const keyIndoPak = tablesIndoPakKey();

      writeTables('tables 2', {linesIndoPak: false});
      for (const stale of [run(), run('--check')]) {
        expect(stale.status).toBe(1);
        expect(stale.stderr).toContain(
          'mushafTablesIndoPak.generated.ts is stale: mushafTables.generated.ts changed',
        );
      }

      // The same pages with the same widths: the key stays.
      writeTablesIndoPak('lines IndoPak');
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(tablesIndoPakKey()).toBe(keyIndoPak);
    });

    it('fails without the IndoPak lines', () => {
      rmSync(
        path.join(
          root,
          'services',
          'mushaf',
          'mushafTablesIndoPak.generated.ts',
        ),
      );
      const missing = run();
      expect(missing.status).toBe(1);
      expect(missing.stderr).toContain(
        'mushafTablesIndoPak.generated.ts not found',
      );
    });

    it.each([
      'mushafTables1441.generated.ts',
      'mushafTablesIndoPak.generated.ts',
    ])(
      'fails every run while %s names a file it is not made from',
      generated => {
        expect(run().status).toBe(0);

        // One more source line in the header, as a generator that read one
        // more file would write it.
        const file = path.join(root, 'services', 'mushaf', generated);
        writeFileSync(
          file,
          `//   ${'0'.repeat(64)} extra.json\n${readFileSync(file, 'utf8')}`,
        );
        for (const other of [run(), run('--check')]) {
          expect(other.status).toBe(1);
          expect(other.stderr).toContain(
            `${generated} was generated from other files`,
          );
        }
      },
    );

    it("writes MUSHAF_TABLES_INDOPAK_SHA256 from the module's data, and keeps it when only the header changes", () => {
      expect(run().status).toBe(0);
      // The data: the module without its header (writeTablesIndoPak).
      const key = tablesIndoPakKey();
      expect(key).toBe(
        createHash('sha256').update('\nlines IndoPak\n').digest('hex'),
      );

      // A new copy of the layout DB with the same pages: the header names
      // its new hash, and the data is the same.
      writeFileSync(path.join(root, INDOPAK_LAYOUT), 'the same pages again');
      expect(run().status).toBe(1);
      writeTablesIndoPak('lines IndoPak');
      expect(run().status).toBe(0);
      expect(run('--check').status).toBe(0);
      expect(tablesIndoPakKey()).toBe(key);
    });
  });
  // @ai-end
});

describe('MUSHAF_TABLES_SHA256', () => {
  const TABLES = path.join(
    REPO_ROOT,
    'services',
    'mushaf',
    'mushafTables.generated.ts',
  );

  // @ai-start
  it('is the hash of the generated tables without their header', () => {
    // The header ends at the first blank line; it names the source DBs.
    const source = readFileSync(TABLES, 'utf8');
    const data = source.slice(source.indexOf('\n\n') + 1);
    expect(data.startsWith('\nexport const ')).toBe(true);
    expect(MUSHAF_TABLES_SHA256).toBe(
      createHash('sha256').update(data).digest('hex'),
    );
  });
  // @ai-end

  // The full check: the tables are what the DBs give now.
  (hasNodeSqlite() ? it : it.skip)(
    'names tables generated from the snapshot projection and word DBs',
    () => {
      const result = spawnSync(
        process.execPath,
        [
          path.join(REPO_ROOT, 'scripts', 'rewayah', 'gen-mushaf-tables.mjs'),
          '--check',
        ],
        {cwd: REPO_ROOT, encoding: 'utf8'},
      );
      expect(result.stderr).not.toContain('[gen-mushaf-tables]');
      expect(result.status).toBe(0);
    },
  );
});

// @ai-start
// The key of the page lines of the 1441H print (Madani 1441) in the data
// identity. That gen-mushaf-tables-1441.mjs makes these lines of
// qcf-pages.json now is mushafTables1441.test.ts's check.
describe('MUSHAF_TABLES_1441_SHA256', () => {
  it('is the hash of the 1441H page lines without their header', () => {
    const source = readFileSync(
      path.join(
        REPO_ROOT,
        'services',
        'mushaf',
        'mushafTables1441.generated.ts',
      ),
      'utf8',
    );
    const data = source.slice(source.indexOf('\n\n') + 1);
    expect(data).toContain('\nexport const PAGE_LINES_1441');
    expect(MUSHAF_TABLES_1441_SHA256).toBe(
      createHash('sha256').update(data).digest('hex'),
    );
    expect(MUSHAF_TABLES_1441_SHA256).not.toBe(MUSHAF_TABLES_SHA256);
  });
});
// @ai-end

// @ai-start
// The hash of IndoPak's own pages and their line widths. That
// gen-mushaf-tables-indopak.mjs makes these tables of the layout DB and the
// vendored widths now is mushafTablesIndoPak.test.ts's check.
describe('MUSHAF_TABLES_INDOPAK_SHA256', () => {
  it("is the hash of IndoPak's pages and widths without their header", () => {
    const source = readFileSync(
      path.join(
        REPO_ROOT,
        'services',
        'mushaf',
        'mushafTablesIndoPak.generated.ts',
      ),
      'utf8',
    );
    const data = source.slice(source.indexOf('\n\n') + 1);
    // The widths are in the data, so a changed width changes the hash.
    expect(data).toContain('\nexport const PAGE_LINES_INDOPAK');
    expect(data).toContain('\nexport const INDOPAK_LINE_WIDTHS');
    expect(MUSHAF_TABLES_INDOPAK_SHA256).toBe(
      createHash('sha256').update(data).digest('hex'),
    );
    expect(MUSHAF_TABLES_INDOPAK_SHA256).not.toBe(MUSHAF_TABLES_SHA256);
    expect(MUSHAF_TABLES_INDOPAK_SHA256).not.toBe(MUSHAF_TABLES_1441_SHA256);
  });
});
// @ai-end
