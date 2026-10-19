#!/usr/bin/env node
// @ai-generated
/**
 * Generates Qariah's i18n strings from the Arabic review pack
 * (planning/pass-c/arabic-review/ui-strings.csv). Nobody types the Arabic by
 * hand: a reviewer changes the CSV, and this script writes the JSON.
 *
 *   node scripts/i18n-qariah-from-review.mjs                       # A–P
 *   node scripts/i18n-qariah-from-review.mjs --check               # exit 1 if stale
 *   node scripts/i18n-qariah-from-review.mjs --section=U           # U (Task 6)
 *   node scripts/i18n-qariah-from-review.mjs --section=U --check
 *   node scripts/i18n-qariah-from-review.mjs --section=U --dry-run # print only
 *
 * Sections A–P: the `qariah:` keys go to i18n/locales/en/qariah.json (column
 * "English") and i18n/locales/ar/qariah.json (column "Reviewer: correction"
 * when it is filled, else "Suggested Arabic").
 *
 * Section U: the feminine Arabic forms of upstream keys go to
 * i18n/overrides/ar.json (the overlay in i18n/qariahOverrides.ts). Rows whose
 * Arabic says "(keep)" or "(keep upstream)" keep upstream's value. A row whose
 * Arabic says "See qariah:<key>" takes the generated value of that key.
 * Section Z needs no output: those rows reuse upstream keys as they are.
 *
 * How the CSV writes things, and what the script does with them:
 *   - The first line of "Key / where it appears" is the key. The file:line
 *     references after it are from before the Sprint 47 merge.
 *   - An English value that starts with "(new) " is a proposed string; the
 *     prefix is dropped.
 *   - English placeholders are written as in the code that had them:
 *     `${name}` and `{name}` become `{{name}}`, and `{n}` becomes `{{count}}`.
 *   - A plural Arabic cell has six lines, "zero: …" to "other: …". The
 *     English then gives one and other as "{n} item / {n} items" or
 *     "{n} item(s)". Rows that fit neither shape are in ENGLISH_FIXUPS below.
 *   - An Arabic plural line of "—" means "never shown" (for example zero
 *     skipped items); it takes the "other" line instead.
 *   - An Arabic cell of "—" marks a developer-only string: no key.
 *
 * The script fails when an Arabic value lacks a placeholder that its English
 * value has (or has one that the English lacks), when a plural cell is not
 * complete, or when two rows write the same key. Output is
 * `JSON.stringify(value, null, 2)` plus a newline, in CSV row order, so a
 * second run leaves the files byte-identical. i18n/__tests__/qariah.test.ts
 * runs `--check`.
 *
 * Plain Node (>= 18), no dependencies.
 */
import {existsSync, readFileSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const REPO_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
);
const CSV_PATH = path.join(
  REPO_ROOT,
  'planning/pass-c/arabic-review/ui-strings.csv',
);
const LOCALES = path.join(REPO_ROOT, 'i18n/locales');
const OUT_EN = path.join(LOCALES, 'en/qariah.json');
const OUT_AR = path.join(LOCALES, 'ar/qariah.json');
const OUT_AR_OVERRIDES = path.join(REPO_ROOT, 'i18n/overrides/ar.json');

const ARABIC_PLURALS = ['zero', 'one', 'two', 'few', 'many', 'other'];
const PLACEHOLDER = /{{\s*([\w.]+)\s*}}/g;
const NOT_SHOWN = '—';

/**
 * English for the rows whose "English" cell is not a usable i18n string:
 * code templates with other placeholder names than the Arabic, plural rows
 * that are not "a / b" or "(s)", and cells that hold two strings. A fixup
 * gives the English only; the Arabic always comes from the CSV.
 *
 *   en:    the English value, or {one, other} for a plural row.
 *   split: one key per " / "-separated part of the cell; the Arabic cell is
 *          split the same way.
 */
const ENGLISH_FIXUPS = {
  'recent.minutesAgo': {en: {one: '{{count}}m ago', other: '{{count}}m ago'}},
  'recent.hoursAgo': {en: {one: '{{count}}h ago', other: '{{count}}h ago'}},
  'recent.daysAgo': {en: {one: '{{count}}d ago', other: '{{count}}d ago'}},
  'recent.weeksAgo': {en: {one: '{{count}}w ago', other: '{{count}}w ago'}},
  'browse.translationTitle': {en: '{{language}} translation'},
  'reciter.translationChip': {en: '{{language}} translation'},
  'reciter.recitations': {
    en: {one: '{{count}} recitation', other: '{{count}} recitations'},
  },
  'browse.recitersFound': {
    en: {
      one: '{{count}} reciter found with current filters',
      other: '{{count}} reciters found with current filters',
    },
  },
  'reflections.viewMoreA11y': {
    en: {
      one: 'View {{count}} more reflection on QuranReflect',
      other: 'View {{count}} more reflections on QuranReflect',
    },
  },
  'reflections.viewMore': {
    en: {
      one: 'View {{count}} more on QuranReflect',
      other: 'View {{count}} more on QuranReflect',
    },
  },
  'links.openFailedBody': {
    en: "Your device wasn't able to open {{destination}}. Please try again, or open it in your browser.",
  },
  // Two code fallbacks ("unknown error", "unknown") with one Arabic value.
  'data.unknownError': {en: 'Unknown error'},
  'data.importAdded': {en: '{{reciters}}, {{recitations}}, {{surahs}} added'},
  'v1.skippedNote': {
    en: {
      one: "Note: {{count}} recitation references a reciter that isn't available in the new app yet — it will be skipped.",
      other:
        "Note: {{count}} recitations reference a reciter that isn't available in the new app yet — these will be skipped.",
    },
  },
  'support.emailUsBody': {en: 'Please reach us at {{email}}'},
  // The Arabic names the app (قارئة, README decision 1) instead of a
  // placeholder, so the English names it too.
  'support.emailSubject': {
    split: [
      {key: 'support.emailSubjectSupport', en: 'Qariah support'},
      {
        key: 'support.emailSubjectFeatureRequest',
        en: 'Qariah feature request',
      },
    ],
  },
};

function fail(message) {
  console.error(`i18n-qariah-from-review: ${message}`);
  process.exit(1);
}

/** RFC 4180: quoted cells may hold commas, doubled quotes and newlines. */
function parseCsv(text) {
  const rows = [];
  let row = [];
  let cell = '';
  let quoted = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (quoted) {
      if (c === '"') {
        if (text[i + 1] === '"') {
          cell += '"';
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell += c;
      }
    } else if (c === '"') {
      quoted = true;
    } else if (c === ',') {
      row.push(cell);
      cell = '';
    } else if (c === '\n') {
      row.push(cell);
      rows.push(row);
      row = [];
      cell = '';
    } else if (c !== '\r') {
      cell += c;
    }
  }
  if (cell !== '' || row.length > 0) {
    row.push(cell);
    rows.push(row);
  }
  return rows;
}

function readRows() {
  const text = readFileSync(CSV_PATH, 'utf8').replace(/^\uFEFF/, '');
  const [header, ...data] = parseCsv(text);
  const column = name => {
    const index = header.indexOf(name);
    if (index < 0) fail(`the CSV has no "${name}" column`);
    return index;
  };
  const cols = {
    number: column('#'),
    section: column('Section'),
    key: column('Key / where it appears (file:line)'),
    english: column('English'),
    arabic: column('Suggested Arabic'),
    correction: column('Reviewer: correction'),
  };
  return data
    .filter(cells => cells[cols.number]?.trim())
    .map(cells => {
      const correction = cells[cols.correction].trim();
      return {
        number: cells[cols.number].trim(),
        section: cells[cols.section].trim().split('.')[0].trim(),
        key: cells[cols.key]
          .split('\n')[0]
          .replace(/\s*\(NEW\)\s*$/, '')
          .trim(),
        english: cells[cols.english].trim(),
        arabic: correction || cells[cols.arabic].trim(),
      };
    });
}

function placeholders(value) {
  return new Set([...value.matchAll(PLACEHOLDER)].map(match => match[1]));
}

/** `${name}` and `{name}` become `{{name}}`; `{n}` becomes `{{count}}`. */
function toI18nPlaceholders(value) {
  return value
    .replace(/\$\{(\w+)\}/g, '{{$1}}')
    .replace(/(?<!\{)\{(\w+)\}(?!\})/g, (_, name) =>
      name === 'n' ? '{{count}}' : `{{${name}}}`,
    );
}

/** The six lines of a plural Arabic cell, or null for a single value. */
function arabicPluralForms(row) {
  const lines = row.arabic.split('\n').map(line => line.trim());
  const forms = {};
  for (const line of lines) {
    const match = /^(zero|one|two|few|many|other):\s*(.*)$/.exec(line);
    if (!match) {
      if (Object.keys(forms).length > 0 || lines.length > 1) {
        fail(
          `row ${row.number} (${row.key}): unreadable plural line "${line}"`,
        );
      }
      return null;
    }
    forms[match[1]] = match[2].trim();
  }
  const missing = ARABIC_PLURALS.filter(c => !forms[c]);
  if (missing.length > 0) {
    fail(`row ${row.number} (${row.key}): no Arabic ${missing.join(', ')}`);
  }
  for (const category of ARABIC_PLURALS) {
    if (forms[category] === NOT_SHOWN) forms[category] = forms.other;
  }
  return Object.fromEntries(ARABIC_PLURALS.map(c => [c, forms[c]]));
}

/** {one, other} from "{n} item / {n} items" or "{n} item(s)". */
function englishPluralForms(row, english) {
  const parts = english.split(' / ');
  if (parts.length === 2) return {one: parts[0], other: parts[1]};
  if (english.includes('(s)')) {
    return {
      one: english.replaceAll('(s)', ''),
      other: english.replaceAll('(s)', 's'),
    };
  }
  fail(`row ${row.number} (${row.key}): plural English needs a fixup`);
  return null;
}

/** English and Arabic values for one key, checked against each other. */
function checkPlaceholders(row, key, english, arabic) {
  const plural = typeof english !== 'string';
  const englishValues = plural ? Object.values(english) : [english];
  const arabicValues = plural ? Object.values(arabic) : [arabic];
  const ignore = name => plural && name === 'count';
  const wanted = new Set(
    englishValues.flatMap(v => [...placeholders(v)]).filter(n => !ignore(n)),
  );
  for (const value of [...englishValues, ...arabicValues]) {
    if (/\$\{|(?<!\{)\{\w+\}(?!\})/.test(value)) {
      fail(`row ${row.number} (${key}): unconverted placeholder in "${value}"`);
    }
  }
  for (const value of arabicValues) {
    const found = placeholders(value);
    for (const name of wanted) {
      if (!found.has(name)) {
        fail(`row ${row.number} (${key}): Arabic "${value}" lacks {{${name}}}`);
      }
    }
    for (const name of found) {
      if (!ignore(name) && !wanted.has(name)) {
        fail(`row ${row.number} (${key}): Arabic has {{${name}}}, English not`);
      }
    }
  }
}

/** Sets `value` at a dotted path; plural values become `<leaf>_<form>`. */
function setPath(tree, key, value, rowNumber) {
  const parts = key.split('.');
  const leaf = parts.pop();
  let node = tree;
  for (const part of parts) {
    if (typeof node[part] === 'string') {
      fail(`row ${rowNumber}: "${key}" sits under the string key "${part}"`);
    }
    node[part] ??= {};
    node = node[part];
  }
  const entries =
    typeof value === 'string'
      ? [[leaf, value]]
      : Object.entries(value).map(([form, text]) => [`${leaf}_${form}`, text]);
  for (const [name, text] of entries) {
    if (name in node) fail(`row ${rowNumber}: "${key}" is written twice`);
    node[name] = text;
  }
}

/** Sections A–P → the `qariah` namespace. */
function buildQariahNamespace(rows) {
  const en = {};
  const ar = {};
  const skipped = [];
  for (const row of rows) {
    if (!/^[A-P]$/.test(row.section)) continue;
    const [ns, key] = row.key.split(':');
    if (ns !== 'qariah' || !key) {
      fail(`row ${row.number}: "${row.key}" is not a qariah: key`);
    }
    if (row.arabic === NOT_SHOWN) {
      skipped.push(`${row.key} (row ${row.number}): developer-only text`);
      continue;
    }
    const fixup = ENGLISH_FIXUPS[key];
    const english = toI18nPlaceholders(row.english.replace(/^\(new\)\s+/, ''));

    const entries = [];
    if (fixup?.split) {
      const arabicParts = row.arabic.split(' / ');
      if (arabicParts.length !== fixup.split.length) {
        fail(`row ${row.number} (${key}): the Arabic has no matching split`);
      }
      fixup.split.forEach((part, i) =>
        entries.push([part.key, part.en, arabicParts[i].trim()]),
      );
    } else {
      const arabicForms = arabicPluralForms(row);
      let englishValue = fixup?.en ?? english;
      if (arabicForms && typeof englishValue === 'string') {
        englishValue = englishPluralForms(row, englishValue);
      }
      if (!arabicForms && typeof englishValue !== 'string') {
        fail(`row ${row.number} (${key}): plural English, single Arabic`);
      }
      if (!fixup && !arabicForms && english.includes(' / ')) {
        fail(`row ${row.number} (${key}): two English strings need a fixup`);
      }
      entries.push([key, englishValue, arabicForms ?? row.arabic]);
    }

    for (const [entryKey, englishValue, arabicValue] of entries) {
      checkPlaceholders(row, entryKey, englishValue, arabicValue);
      setPath(en, entryKey, englishValue, row.number);
      setPath(ar, entryKey, arabicValue, row.number);
    }
  }
  return {en, ar, skipped};
}

function flatten(tree, prefix = '') {
  const out = {};
  for (const [key, value] of Object.entries(tree)) {
    const keyPath = prefix ? `${prefix}.${key}` : key;
    if (typeof value === 'string') out[keyPath] = value;
    else Object.assign(out, flatten(value, keyPath));
  }
  return out;
}

function readJson(file) {
  return JSON.parse(readFileSync(file, 'utf8'));
}

/** Section U → Arabic overrides of upstream keys (Task 6). */
function buildArabicOverrides(rows, qariahAr) {
  const overrides = {};
  const skipped = [];
  const qariahFlat = flatten(qariahAr);
  for (const row of rows) {
    if (row.section !== 'U') continue;
    if (/\(keep( upstream)?\)/.test(row.arabic)) {
      skipped.push(`${row.key} (row ${row.number}): keeps upstream`);
      continue;
    }
    const [ns, key] = row.key.split(':');
    if (!ns || !key || key.includes(' ')) {
      fail(`row ${row.number}: "${row.key}" is not one upstream key`);
    }
    const upstreamFile = path.join(LOCALES, 'ar', `${ns}.json`);
    if (ns === 'qariah' || !existsSync(upstreamFile)) {
      fail(`row ${row.number}: "${ns}" is not an upstream namespace`);
    }
    const upstreamAr = flatten(readJson(upstreamFile));
    const upstreamEn = flatten(
      readJson(path.join(LOCALES, 'en', `${ns}.json`)),
    );

    let arabic;
    const reference = /^See qariah:([\w.]+)/.exec(row.arabic);
    if (reference) {
      const forms = Object.fromEntries(
        ARABIC_PLURALS.map(c => [c, qariahFlat[`${reference[1]}_${c}`]]),
      );
      arabic = forms.other ? forms : qariahFlat[reference[1]];
      if (!arabic) fail(`row ${row.number}: no qariah:${reference[1]}`);
    } else {
      arabic = arabicPluralForms(row) ?? row.arabic;
    }

    const plural = typeof arabic !== 'string';
    const english = plural ? upstreamEn[`${key}_other`] : upstreamEn[key];
    const emitted = plural ? ARABIC_PLURALS.map(c => `${key}_${c}`) : [key];
    // The pack was drafted against an older upstream; a key that upstream
    // has since renamed or removed is reported, not guessed.
    const absent = emitted.filter(name => !(name in upstreamAr));
    if (english === undefined || absent.length > 0) {
      skipped.push(
        `${row.key} (row ${row.number}): NOT PLACED, upstream has no such key`,
      );
      continue;
    }
    checkPlaceholders(
      row,
      row.key,
      plural ? {one: english, other: english} : english,
      arabic,
    );
    overrides[ns] ??= {};
    setPath(overrides[ns], key, arabic, row.number);
  }
  return {overrides, skipped};
}

function serialize(value) {
  return `${JSON.stringify(value, null, 2)}\n`;
}

function main() {
  const args = process.argv.slice(2);
  const check = args.includes('--check');
  const dryRun = args.includes('--dry-run');
  const section =
    args.find(a => a.startsWith('--section='))?.slice('--section='.length) ??
    'A-P';
  if (section !== 'A-P' && section !== 'U') {
    fail(`unknown --section=${section} (use A-P or U)`);
  }

  const rows = readRows();
  const qariah = buildQariahNamespace(rows);
  const outputs = [];
  let skipped = qariah.skipped;
  if (section === 'A-P') {
    outputs.push(
      [OUT_EN, serialize(qariah.en)],
      [OUT_AR, serialize(qariah.ar)],
    );
  } else {
    const result = buildArabicOverrides(rows, qariah.ar);
    outputs.push([OUT_AR_OVERRIDES, serialize(result.overrides)]);
    skipped = result.skipped;
  }

  const relative = file => path.relative(REPO_ROOT, file);
  if (dryRun) {
    for (const [file, text] of outputs) {
      console.log(`--- ${relative(file)}\n${text}`);
    }
  } else if (check) {
    const stale = outputs.filter(
      ([file, text]) =>
        !existsSync(file) || readFileSync(file, 'utf8') !== text,
    );
    if (stale.length > 0) {
      fail(
        `stale: ${stale.map(([file]) => relative(file)).join(', ')}. ` +
          `Run: node scripts/i18n-qariah-from-review.mjs` +
          (section === 'U' ? ' --section=U' : ''),
      );
    }
  } else {
    for (const [file, text] of outputs) writeFileSync(file, text);
  }

  const counts = outputs
    .map(([file, text]) => {
      const keys = Object.keys(flatten(JSON.parse(text))).length;
      return `${relative(file)}: ${keys} keys`;
    })
    .join('; ');
  console.log(
    `${check ? 'up to date' : dryRun ? 'dry run' : 'wrote'}: ${counts}`,
  );
  for (const line of skipped) console.log(`  skipped ${line}`);
}

main();
