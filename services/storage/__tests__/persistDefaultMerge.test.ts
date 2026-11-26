// @ai-generated
// TECH_DEBT #221 (issue #910): no persisted store may pass a custom `merge`.
//
// The pre-hydration write replay (GitHub #457,
// services/storage/hydrationGuardedStorage.ts) writes
// `{...deferredState, ...storedState}`. That is zustand's DEFAULT merge, so
// the blob on disk matches what hydration puts in memory. A store with a
// custom `merge` (a deep merge, say) would write a blob that differs from its
// state in memory until the next ordinary write.
//
// The scan parses each source file and reports each `persist(` call whose
// options object names `merge`, or whose options are not an object literal
// that the scan can read.
import {readdirSync, readFileSync, statSync} from 'node:fs';
import {join, relative} from 'node:path';
import * as ts from 'typescript';

const ROOT = join(__dirname, '..', '..', '..');
const DIRS = ['store', 'services', 'components', 'hooks', 'app'];

const MERGE_HELP =
  'A persist() call passes a custom `merge` (TECH_DEBT #221). The ' +
  'pre-hydration write replay in services/storage/hydrationGuardedStorage.ts ' +
  "reproduces zustand's DEFAULT merge only. Either teach the adapter about the " +
  'custom merge (pass it down, or move the replay above the JSON layer), or ' +
  'make that store opt out of the replay. Then update this test.';

function sourceFiles(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    if (name === 'node_modules' || name === '__tests__') continue;
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      out.push(...sourceFiles(path));
    } else if (/\.(ts|tsx)$/.test(name) && !/\.(test|d)\.tsx?$/.test(name)) {
      out.push(path);
    }
  }
  return out;
}

interface PersistSite {
  line: number;
  /** The option names, or null when the options are not an object literal. */
  options: string[] | null;
}

function propertyName(prop: ts.ObjectLiteralElementLike): string {
  if (ts.isSpreadAssignment(prop)) return '...';
  const name = prop.name;
  if (!name) return '?';
  if (ts.isIdentifier(name) || ts.isStringLiteral(name)) return name.text;
  return '?';
}

function persistSites(text: string, path = 'x.ts'): PersistSite[] {
  if (!text.includes('persist(')) return [];
  const source = ts.createSourceFile(
    path,
    text,
    ts.ScriptTarget.Latest,
    true,
    path.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
  );
  const sites: PersistSite[] = [];
  const visit = (node: ts.Node) => {
    if (
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      node.expression.text === 'persist'
    ) {
      const opts = node.arguments[1];
      sites.push({
        line: source.getLineAndCharacterOfPosition(node.getStart()).line + 1,
        options:
          opts && ts.isObjectLiteralExpression(opts)
            ? opts.properties.map(propertyName)
            : null,
      });
    }
    ts.forEachChild(node, visit);
  };
  visit(source);
  return sites;
}

function badSite(site: PersistSite): string | null {
  if (site.options === null) return 'options are not an object literal';
  if (site.options.includes('merge')) return 'passes `merge`';
  if (site.options.includes('...')) return 'spreads its options';
  return null;
}

describe('persisted stores use the default merge (TECH_DEBT #221)', () => {
  const sites: Record<string, PersistSite[]> = {};
  for (const dir of DIRS) {
    for (const path of sourceFiles(join(ROOT, dir))) {
      const found = persistSites(readFileSync(path, 'utf8'), path);
      if (found.length) sites[relative(ROOT, path)] = found;
    }
  }

  it('finds the persisted stores', () => {
    // A scan that finds nothing proves nothing.
    expect(Object.keys(sites)).toEqual(
      expect.arrayContaining([
        'store/arabicOnlyStore.ts',
        'store/mushafSettingsStore.ts',
        'services/player/store/favoriteRecitersStore.ts',
      ]),
    );
  });

  it('no persist() call passes a custom merge', () => {
    const bad = Object.entries(sites).flatMap(([file, list]) =>
      list
        .map(site => ({site, why: badSite(site)}))
        .filter(({why}) => why !== null)
        .map(({site, why}) => `${file}:${site.line} ${why}`),
    );
    if (bad.length) throw new Error(`${MERGE_HELP}\n${bad.join('\n')}`);
  });

  // This proves that the scan sees a custom merge.
  it('reports a persist() call with a merge option', () => {
    const [site] = persistSites(
      'const s = create()(persist(fn, {name: "a", merge: (a, b) => b}));',
    );
    expect(badSite(site)).toBe('passes `merge`');
    const [plain] = persistSites(
      'const s = create()(persist(fn, {name: "a", version: 1}));',
    );
    expect(badSite(plain)).toBeNull();
  });
});
