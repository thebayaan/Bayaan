// @ai-generated
/**
 * No page count is written as a number outside the files that own one. The
 * Madani pages are numbered 1-604 and IndoPak's 1-610 (PAGE_COUNT,
 * mushafLineLayout.ts); code that bounds a page reads PAGE_COUNT or
 * getPageCount(). A literal 603-605 or 609-611 in app code, scripts or the
 * widgets fails here unless ALLOWED lists its file, how many and why. TS and
 * JS go through the TypeScript parser (numeric literals only: comments,
 * strings and template text never count); Kotlin and Swift are read with
 * their comments and strings blanked.
 */
import {execFileSync} from 'child_process';
import * as fs from 'fs';
import * as path from 'path';
import * as ts from 'typescript';

const ROOT = path.resolve(__dirname, '../../..');
const BOUNDS = new Set([603, 604, 605, 609, 610, 611]);
const DIGITS = /(?<![\d.])(60[345]|6(09|10|11))(?![\d])/;
const CODE = /\.(tsx?|jsx?|mjs|cjs|kt|swift)$/;
const SKIP = [
  /(^|\/)(__tests__|__fixtures__|__mocks__|test|androidTest|node_modules)\//,
  /\.(test|spec)\.[cm]?[jt]sx?$/,
  /_test\.mjs$/, // scripts/recitation-bench/chatter/learners_test.mjs: times, not pages
  /\.generated\.ts$/,
  /^docs\//,
  /Tests?\//,
];

/** Files that own a page count, with how many such literals and why. */
const ALLOWED: Record<string, {count: number; why: string}> = {
  'components/MushafPageIcon.tsx': {
    count: 1,
    why: 'ICON_PAGE: the icon draws Madani page 604, a page of both editions, rendered nowhere in the app',
  },
  'components/mushaf/fontRequires.ts': {
    count: 4,
    why: 'the QPC v2 and QPC tajweed font files of pages 603 and 604 (Mushaf 1440)',
  },
  'components/mushaf/reading/mushafVerseUnitRows.ts': {
    count: 1,
    why: 'MUSHAF_TOTAL_PAGES: verse lists of the other rewayat, always on the Madani pages',
  },
  'services/mushaf/QCFDataService.ts': {
    count: 1,
    why: "QCF_TOTAL_PAGES: Mushaf 1440's own 604 pages",
  },
  'services/mushaf/QCFFontLoader.ts': {
    count: 1,
    why: "TOTAL_PAGES: Mushaf 1440's font files, one for each of its pages",
  },
  'services/mushaf/mushafLineLayout.ts': {
    count: 2,
    why: 'PAGE_COUNT, where the page counts are defined',
  },
  'scripts/build-qcf-1441-layout.mjs': {
    count: 1,
    why: "TOTAL_PAGES: the 1441H print's 604 pages",
  },
  'scripts/rewayah/gen-mushaf-tables-1441.mjs': {
    count: 1,
    why: "TOTAL_PAGES: the 1441H tables' 604 pages",
  },
  'scripts/rewayah/gen-mushaf-tables-indopak.mjs': {
    count: 1,
    why: "TOTAL_PAGES: the source's 610 pages, which it checks with page 610's 10 lines",
  },
  'scripts/indopak/build-indopak-words.mjs': {
    count: 1,
    why: "EXPECTED.pages: the source text's 610 pages",
  },
  'scripts/indopak/justifier-golden.mjs': {
    count: 2,
    why: 'WHOLE_PAGES holds page 604 as a sample page, and its lines are those of pages 1-604',
  },
  'modules/bayaan-widgets/android/src/main/java/expo/modules/bayaanwidgets/continuereading/ContinueReadingWidget.kt':
    {
      count: 1,
      why: 'MUSHAF_PAGES: the Madani count, for the continue-reading widget',
    },
  'targets/widgets/ContinueReading/ContinueReadingWidget.swift': {
    count: 1,
    why: 'mushafPages: the Madani count, for the continue-reading widget',
  },
  // The reader, its openers and the IndoPak scripts still count the Madani
  // pages; each entry goes when its file takes the count from the page
  // edition.
  'components/keyboard/ReaderKeyCommands.tsx': {
    count: 1,
    why: "TOTAL_PAGES: the key commands' last page, Madani's",
  },
  'components/mushaf/MushafSearchView.tsx': {
    count: 2,
    why: 'a page number typed in the search, checked against the Madani pages',
  },
  'components/mushaf/main.tsx': {
    count: 1,
    why: "TOTAL_PAGES: the reader's last page, Madani's",
  },
  'components/mushaf/skia/ContinuousMushafView.tsx': {
    count: 1,
    why: "TOTAL_PAGES: the vertical view's pages, Madani's",
  },
  'hooks/useMushafOpenTarget.ts': {
    count: 1,
    why: 'a page to open, checked against the Madani pages',
  },
  'scripts/indopak/compare-justifier.mjs': {
    count: 2,
    why: 'its default and last page: IndoPak on the Madani pages',
  },
  'scripts/indopak/indopak-lines.mjs': {
    count: 1,
    why: 'its default last page: IndoPak on the Madani pages',
  },
};

const HINT =
  'take the count from PAGE_COUNT (mushafLineLayout.ts) or getPageCount(), or add the file to ALLOWED with its reason';

interface Hit {
  line: number;
  text: string;
}

const SCRIPT_KINDS: Record<string, ts.ScriptKind> = {
  '.ts': ts.ScriptKind.TS,
  '.tsx': ts.ScriptKind.TSX,
  '.js': ts.ScriptKind.JS,
  '.jsx': ts.ScriptKind.JSX,
  '.mjs': ts.ScriptKind.JS,
  '.cjs': ts.ScriptKind.JS,
};

// Kotlin and Swift: block comments, multi-line strings, line comments and
// strings, whichever comes first.
const NOT_CODE =
  /\/\*[\s\S]*?\*\/|"""[\s\S]*?"""|\/\/[^\n]*|"(?:\\.|[^"\\\n])*"/g;
const blank = (text: string) => text.replace(/[^\n]/g, ' ');

/** The page-count literals of one file's source. */
export function boundsIn(source: string, ext: string): Hit[] {
  const lines = source.split('\n');
  const hits: Hit[] = [];
  const kind = SCRIPT_KINDS[ext];
  if (kind !== undefined) {
    const file = ts.createSourceFile(
      `source${ext}`,
      source,
      ts.ScriptTarget.Latest,
      false,
      kind,
    );
    const visit = (node: ts.Node) => {
      if (ts.isNumericLiteral(node) && BOUNDS.has(Number(node.text))) {
        const {line} = file.getLineAndCharacterOfPosition(node.getStart(file));
        hits.push({line: line + 1, text: lines[line].trim()});
      }
      ts.forEachChild(node, visit);
    };
    visit(file);
  } else if (ext === '.kt' || ext === '.swift') {
    source
      .replace(NOT_CODE, blank)
      .split('\n')
      .forEach((code, index) => {
        for (const match of code.matchAll(/(?<![\w.])(\d+)(?![\w.])/g)) {
          if (BOUNDS.has(Number(match[1]))) {
            hits.push({line: index + 1, text: lines[index].trim()});
          }
        }
      });
  }
  return hits;
}

/** Every file under ROOT but dot folders, node_modules and the native
 *  projects (ios, android), as paths relative to ROOT. */
function walk(dir: string, prefix = ''): string[] {
  const files: string[] = [];
  for (const entry of fs.readdirSync(dir, {withFileTypes: true})) {
    if (entry.name.startsWith('.') || entry.name === 'node_modules') continue;
    if (prefix === '' && (entry.name === 'ios' || entry.name === 'android')) {
      continue;
    }
    const rel = prefix + entry.name;
    if (entry.isDirectory()) {
      files.push(...walk(path.join(dir, entry.name), `${rel}/`));
    } else if (entry.isFile()) {
      files.push(rel);
    }
  }
  return files;
}

function trackedFiles(): string[] {
  try {
    return execFileSync(
      'git',
      ['ls-files', '-z', '--cached', '--others', '--exclude-standard'],
      {cwd: ROOT, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024},
    )
      .split('\0')
      .filter(Boolean);
  } catch {
    // No git (a source archive): every file under ROOT but dot folders,
    // node_modules, ios and android.
    return walk(ROOT);
  }
}

function scan(): Record<string, Hit[]> {
  const found: Record<string, Hit[]> = {};
  for (const file of trackedFiles()) {
    if (!CODE.test(file) || SKIP.some(skip => skip.test(file))) continue;
    const abs = path.join(ROOT, file);
    if (!fs.existsSync(abs)) continue;
    const source = fs.readFileSync(abs, 'utf8');
    if (!DIGITS.test(source)) continue;
    const hits = boundsIn(source, path.extname(file));
    if (hits.length > 0) found[file] = hits;
  }
  return found;
}

let scanned: Record<string, Hit[]> | null = null;
const found = () => (scanned ??= scan());

describe('page counts in code', () => {
  it('finds page counts in code, and not in comments, strings or other numbers', () => {
    const typescript = [
      'const a = 604;',
      'if (p <= 610) go();',
      'const k = {604: x};',
      'const u = `p${605}`;',
      '// page 604',
      "const s = '604';",
      'const t = `page 604`;',
      'const v = 0.604 + 6040 + 604800;',
      '/604/.test(s);',
    ].join('\n');
    expect(boundsIn(typescript, '.ts')).toEqual([
      {line: 1, text: 'const a = 604;'},
      {line: 2, text: 'if (p <= 610) go();'},
      {line: 3, text: 'const k = {604: x};'},
      {line: 4, text: 'const u = `p${605}`;'},
    ]);

    const kotlin = [
      'const val PAGES = 604',
      '// 604',
      'val s = "604"',
      'val x = 6040',
    ].join('\n');
    expect(boundsIn(kotlin, '.kt')).toEqual([
      {line: 1, text: 'const val PAGES = 604'},
    ]);

    const swift = ['private static let pages = 610', '/* 604 */'].join('\n');
    expect(boundsIn(swift, '.swift')).toEqual([
      {line: 1, text: 'private static let pages = 610'},
    ]);
  });

  it('has no page count outside the files that own one', () => {
    const outside = Object.entries(found())
      .filter(([file]) => !(file in ALLOWED))
      .flatMap(([file, hits]) =>
        hits.map(hit => `${file}:${hit.line}: ${hit.text}`),
      );
    expect(outside.length === 0 ? '' : `${outside.join('\n')}\n${HINT}`).toBe(
      '',
    );
  });

  it('has the listed number of page counts in each file that owns one', () => {
    const counts = Object.fromEntries(
      Object.keys(ALLOWED).map(file => [file, found()[file]?.length ?? 0]),
    );
    expect(counts).toEqual(
      Object.fromEntries(
        Object.entries(ALLOWED).map(([file, {count}]) => [file, count]),
      ),
    );
  });
});
