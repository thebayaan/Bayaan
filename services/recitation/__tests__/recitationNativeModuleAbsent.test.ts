// @ai Qariah: react-native.config.js keeps onnxruntime-react-native out of the
// native builds. Importing that package calls its native module, so an import
// at load time crashes every screen that loads it (Mushaf loads the recitation
// service). These tests fail when such an import comes back, for example from
// an upstream sync.
import fs from 'fs';
import path from 'path';

const ROOT = path.resolve(__dirname, '..', '..', '..');
const SKIP_DIRS = new Set([
  'node_modules',
  'ios',
  'android',
  '.git',
  '.claude',
  '.expo',
  '__tests__',
  '__mocks__',
  'dist',
  'build',
]);
const SOURCE = /\.(ts|tsx|js|jsx)$/;
// A value import or re-export at the top of a file. `import type` is fine,
// and so is a require() inside a function.
const EAGER_IMPORT =
  /^\s*(import|export)\s+(?!type\b)[^;]*?from\s+['"]onnxruntime-react-native['"]/m;
const BARE_IMPORT = /^\s*import\s+['"]onnxruntime-react-native['"]/m;

function sourceFiles(dir: string, out: string[] = []): string[] {
  for (const entry of fs.readdirSync(dir, {withFileTypes: true})) {
    if (entry.isDirectory()) {
      if (!SKIP_DIRS.has(entry.name)) {
        sourceFiles(path.join(dir, entry.name), out);
      }
    } else if (SOURCE.test(entry.name) && !entry.name.includes('.test.')) {
      out.push(path.join(dir, entry.name));
    }
  }
  return out;
}

describe('onnxruntime-react-native without its native module', () => {
  it('is not linked into either native build', () => {
    const config = require(path.join(ROOT, 'react-native.config.js'));
    expect(config.dependencies['onnxruntime-react-native'].platforms).toEqual({
      ios: null,
      android: null,
    });
  });

  it('has no source file that imports it at load time', () => {
    const files = sourceFiles(ROOT);
    expect(files.length).toBeGreaterThan(100);
    const eager = files
      .filter(file => {
        const text = fs.readFileSync(file, 'utf8');
        return EAGER_IMPORT.test(text) || BARE_IMPORT.test(text);
      })
      .map(file => path.relative(ROOT, file));
    expect(eager).toEqual([]);
  });

  it('lets the recitation engine module load', () => {
    jest.isolateModules(() => {
      jest.doMock('onnxruntime-react-native', () => {
        throw new Error('Onnxruntime native module is not linked');
      });
      // @tilawa/core ships ESM-only exports that Jest cannot resolve.
      jest.doMock(
        '@tilawa/core',
        () => ({
          createZipformerSession: jest.fn(),
          DEFAULT_STRUCTURAL: {ayahOrder: true, similarVerse: true},
          costTable: jest.fn(),
        }),
        {virtual: true},
      );
      expect(() =>
        require('@/services/recitation/recitationEngine'),
      ).not.toThrow();
    });
  });
});
