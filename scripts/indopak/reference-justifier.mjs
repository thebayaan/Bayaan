// @ai-generated
/**
 * DigitalKhatt's reference justifier, run in Node on lines of the IndoPak
 * text: the code the justifier checks of this folder compare JustService
 * with (justifier-golden.mjs, compare-justifier.mjs).
 *
 * It loads, from a checkout of digitalkhatt.org (MIT, see
 * sources/SOURCES.md) clean at REFERENCE_COMMIT (checkReferenceCheckout:
 * justifier-golden.mjs and compare-justifier.mjs refuse any other), the files
 * ClientApp/src/app/components/hbmedina/just.service.ts and harfbuzz.ts,
 * compiled with this repo's TypeScript (the types dropped, nothing else
 * changed), with the checkout's hb.wasm and the loader of the harfbuzzjs
 * package that file comes from (0.4.5: its hb.js). What it adds around them:
 *  - their imports: harfbuzzjs's hb.js, the checkout's own MushafLayoutType,
 *    and a stand-in for lz-string (only the layout storage uses it);
 *  - `fetch` of a local file, for the loaders of hb.wasm and of the font,
 *    and a `console` that drops what the HarfBuzz loader logs;
 *  - a line to justify is that line of a one-line page, never page 1 or 2
 *    (the reference sets the basmala of those with a feature of its own);
 *    the IndoPak font has no such feature (`bism`), so 1:2 and 2:2 are
 *    justified here as on their own pages;
 *  - the width a line is given reaches justifyLine as it is: the one line
 *    `const desiredWidth = FONTSIZE / fontSizeLineWidthRatio` takes it from
 *    an object in place of the ratio (no ratio gives every whole width back
 *    exactly, and a line whose letters sum to its width exactly is set
 *    otherwise a hair below or above it).
 * The reference's own rule patterns are read out for labels only: which rule
 * each word takes (ruleOfWord).
 *
 * Plain Node (>= 18) and this repo's typescript; no other dependency.
 */
import {execFileSync} from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import {createRequire} from 'node:module';

const require = createRequire(import.meta.url);

/** The digitalkhatt.org commit the reference is read from. */
export const REFERENCE_COMMIT = '4213fab9892774f74f7164c70a70dd84a14f0215';

/**
 * Throws unless `checkout` is a digitalkhatt.org checkout at
 * REFERENCE_COMMIT with no local change: a checkout at another commit, or
 * with edits, would change the reference without a word.
 */
export function checkReferenceCheckout(checkout) {
  const git = (...args) =>
    execFileSync('git', ['-C', checkout, ...args], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  let head;
  let status;
  try {
    head = git('rev-parse', 'HEAD').trim();
    status = git('status', '--porcelain');
  } catch {
    throw new Error(
      `[reference-justifier] ${checkout} is not a git checkout of digitalkhatt.org`,
    );
  }
  if (head !== REFERENCE_COMMIT) {
    throw new Error(
      `[reference-justifier] ${checkout} is at ${head}, not at ${REFERENCE_COMMIT}`,
    );
  }
  if (status.trim() !== '') {
    throw new Error(`[reference-justifier] ${checkout} has local changes`);
  }
}

const HBMEDINA = 'ClientApp/src/app/components/hbmedina';
const QURANTEXT_SERVICE = 'ClientApp/src/app/services/qurantext.service.ts';
const HB_WASM = 'ClientApp/src/assets/hb.wasm';
const FONT_NAME = 'indopak';

function compile(source) {
  const ts = require('typescript');
  return ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      esModuleInterop: true,
    },
  }).outputText;
}

const quietConsole = {...console, log: () => undefined};

/** Runs compiled CommonJS `code` with `imports` as its only modules. */
function evaluate(code, imports, fetchImpl) {
  const module = {exports: {}};
  const requireImport = id => {
    if (id in imports) return imports[id];
    throw new Error(`[reference-justifier] unexpected import ${id}`);
  };
  // eslint-disable-next-line no-new-func
  new Function('require', 'module', 'exports', 'fetch', 'console', code)(
    requireImport,
    module,
    module.exports,
    fetchImpl,
    quietConsole,
  );
  return module.exports;
}

/** `fetch` of a local file, as far as the reference's loaders use it. */
async function fetchFile(file) {
  const bytes = fs.readFileSync(String(file));
  return {
    arrayBuffer: async () =>
      bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length),
  };
}

const DESIRED_WIDTH = 'const desiredWidth = FONTSIZE / fontSizeLineWidthRatio';

/** just.service.ts, with the width of a line given as it is (see above). */
function withWidthAsGiven(source) {
  if (source.split(DESIRED_WIDTH).length !== 2) {
    throw new Error(
      `[reference-justifier] just.service.ts has no single "${DESIRED_WIDTH}"`,
    );
  }
  return source.replace(
    DESIRED_WIDTH,
    'const desiredWidth = fontSizeLineWidthRatio.width',
  );
}

/**
 * Loads the reference justifier. `checkout`: a digitalkhatt.org checkout;
 * `harfbuzzjs`: the folder of the harfbuzzjs 0.4.5 package (its hb.js);
 * `fontFile`: the IndoPak font.
 */
export async function loadReferenceJustifier({checkout, harfbuzzjs, fontFile}) {
  const read = file => fs.readFileSync(path.join(checkout, file), 'utf8');

  const harfbuzz = evaluate(
    compile(read(`${HBMEDINA}/harfbuzz.ts`)),
    {'harfbuzzjs/hb.js': require(path.join(path.resolve(harfbuzzjs), 'hb.js'))},
    fetchFile,
  );

  const layoutType = /export enum MushafLayoutType \{[^}]*\}/.exec(
    read(QURANTEXT_SERVICE),
  );
  if (!layoutType) {
    throw new Error(
      '[reference-justifier] no MushafLayoutType in the checkout',
    );
  }
  const qurantext = evaluate(compile(layoutType[0]), {}, fetchFile);
  qurantext.QuranTextService = class {};

  const just = evaluate(
    `${compile(withWidthAsGiven(read(`${HBMEDINA}/just.service.ts`)))}
exports.__rules = {altFinaPrio1Reg, regHahFinaAscenKashida, regExprSimple};`,
    {
      '../../services/qurantext.service': qurantext,
      './harfbuzz': harfbuzz,
      'lz-string': {compress: text => text, decompress: text => text},
    },
    fetchFile,
  );

  // The reference's loader resolves before HarfBuzz is set up: wait for it.
  await harfbuzz.loadHarfbuzz(path.join(checkout, HB_WASM));
  for (let tries = 0; !harfbuzz.hb; tries++) {
    if (tries > 1000) {
      throw new Error('[reference-justifier] HarfBuzz did not load');
    }
    await new Promise(resolve => setTimeout(resolve, 5));
  }
  await harfbuzz.loadAndCacheFont(FONT_NAME, fontFile);
  const font = harfbuzz.harfbuzzFonts.get(FONT_NAME);
  const FONTSIZE = just.FONTSIZE;
  const spaceWidth = harfbuzz.getWidth(' ', font, FONTSIZE, null);
  const indoPak = qurantext.MushafLayoutType.IndoPak15Lines;
  if (indoPak === undefined) {
    throw new Error('[reference-justifier] no IndoPak15Lines layout type');
  }

  let nextPage = 2;
  const lineInfoOf = text => {
    const pageIndex = nextPage++;
    return just.analyzeLineForJust(
      {quranText: {[pageIndex]: [text]}},
      pageIndex,
      0,
    );
  };

  return {
    /** The font's own space, in font units (the reference's spaceWidth). */
    spaceWidth,
    unitsPerEm: font.unitsPerEM,
    /** Width of `text` as the reference measures a line. */
    width: text => harfbuzz.getWidth(text, font, FONTSIZE, null),
    /**
     * The reference's justification of `text` on a line `desiredWidth`
     * units wide, with its IndoPak rules (stretchLine): features by index in
     * the text, spacings in font units (the font's own space included), and
     * the factor an overfull line is narrowed by.
     */
    justify(text, desiredWidth) {
      const result = just.justifyLine(
        lineInfoOf(text),
        font,
        {width: desiredWidth},
        spaceWidth,
        indoPak,
      );
      return {
        fontFeatures: [...result.fontFeatures.entries()]
          .sort((a, b) => a[0] - b[0])
          .map(([index, features]) => [
            index,
            features.map(({name, value}) => ({name, value})),
          ]),
        simpleSpacing: result.simpleSpacing,
        ayaSpacing: result.ayaSpacing,
        xScale: result.xScale,
      };
    },
    /**
     * The rule each word of `text` takes in the reference's applySimpleJust,
     * found with its own patterns, as `kind:group` (kind 1 a wider final
     * form, 2 a kashida after a hah or before a final ascendant, 3 any rule;
     * group: the pattern group that matched), with the word's [start, end]
     * in the text; null for a word with none.
     */
    rulesOf(text) {
      const {altFinaPrio1Reg, regHahFinaAscenKashida, regExprSimple} =
        just.__rules;
      const lastGroup = match => {
        let group = 0;
        for (let i = 1; i < match.indices.length; i++) {
          if (match.indices[i]) group = i;
        }
        return group;
      };
      return lineInfoOf(text).wordInfos.map(word => {
        const span = [word.startIndex, word.endIndex];
        if (!word.baseText.length) return null;
        const last = word.subwords.length - 1;
        altFinaPrio1Reg.lastIndex = 0;
        let match = altFinaPrio1Reg.exec(word.subwords[last].baseText);
        if (match) return {rule: `1:${lastGroup(match)}`, span};
        if ('يئى'.includes(word.baseText.at(-1))) return null;
        regHahFinaAscenKashida.lastIndex = 0;
        match = regHahFinaAscenKashida.exec(word.subwords[last].baseText);
        if (match) return {rule: `2:${lastGroup(match)}`, span};
        for (let i = last; i >= 0; i--) {
          regExprSimple.lastIndex = 0;
          match = regExprSimple.exec(word.subwords[i].baseText);
          if (match) return {rule: `3:${lastGroup(match)}`, span};
        }
        return null;
      });
    },
  };
}
