// @ai-generated
// Shared utilities, schemas, glossary/context loaders, and CLDR helpers for
// Bayaan's zero-Crowdin localization tooling (qa-check.ts and translate.ts).

import crypto from 'crypto';
import fs from 'fs';
import path from 'path';

export type LocaleTree = {[key: string]: string | LocaleTree};

export const SOURCE_LOCALE = 'en';
export const REFERENCE_LOCALE = 'ar';
export const PLURAL_SUFFIX_RE = /_(zero|one|two|few|many|other)$/;
export const PLACEHOLDER_RE = /{{\s*([\w.]+)\s*(?:,[^}]*)?}}/g;

/** Known RTL ISO 639-1/639-3 primary language subtags. */
export const RTL_LOCALES = new Set([
  'ar',
  'ur',
  'fa',
  'ps',
  'ku',
  'ckb',
  'ug',
  'dv',
  'he',
  'yi',
  'sd',
]);

/** Paths that AI localization tooling must NEVER write to or modify. */
export const SACRED_PATH_PREFIXES = [
  'data/',
  'assets/data/',
  'i18n/locales/ar/',
  'targets/widgets/ayat.json',
  'targets/widgets/surahs.json',
];

export type GlossaryPolicy =
  | 'preserve_arabic'
  | 'localize_islamic'
  | 'context_dependent'
  | 'preserve_brand';

export interface ForbiddenTermRule {
  pattern: string;
  isRegex?: boolean;
  whenSourceMatches?: string;
  severity: 'error' | 'warn';
  reason: string;
}

export interface GlossaryLocaleEntry {
  term: string;
  plural?: string;
  aliases?: string[];
  notes?: string;
}

export interface GlossaryTerm {
  id: string;
  category: string;
  en: string;
  enVariants?: string[];
  pos: string;
  definitionEn: string;
  policy: GlossaryPolicy;
  ar: GlossaryLocaleEntry;
  translations: Record<string, GlossaryLocaleEntry>;
  forbiddenTerms?: Record<string, ForbiddenTermRule[]>;
  translatorNotes: string;
}

export interface GlossaryFile {
  schemaVersion: number;
  version: string;
  sourceLanguage: string;
  referenceLanguage: string;
  description: string;
  supportedWave1Locales: string[];
  terms: GlossaryTerm[];
}

export interface CompactBudgetRule {
  pattern: string;
  maxLength: number;
  uiElement: string;
  note?: string;
}

export interface KeyContextEntry {
  description: string;
  screen?: string;
  uiElement?: string;
  maxLength?: number;
  recommendedMaxLength?: number;
  doNotTranslate?: boolean;
  scholarlySensitive?: boolean;
  example?: string;
}

export interface ContextMetadataFile {
  schemaVersion: number;
  description: string;
  compactBudgets: CompactBudgetRule[];
  keys: Record<string, KeyContextEntry>;
}

export interface PluralGroup {
  plural: boolean;
  variants: Record<string, string>;
}

export function getRepoRoot(): string {
  return path.resolve(__dirname, '../..');
}

export function isSacredPath(
  targetPath: string,
  rootDir = getRepoRoot(),
): boolean {
  const normalized = path.isAbsolute(targetPath)
    ? path.relative(rootDir, targetPath).split(path.sep).join('/')
    : targetPath.split(path.sep).join('/').replace(/^\.\//, '');

  if (normalized === 'i18n/locales/ar') {
    return true;
  }

  return SACRED_PATH_PREFIXES.some(
    prefix => normalized === prefix || normalized.startsWith(prefix),
  );
}

export function isRtlLocale(locale: string): boolean {
  const primary = locale.toLowerCase().split(/[-_]/)[0];
  if (RTL_LOCALES.has(primary)) {
    return true;
  }
  try {
    const loc = new Intl.Locale(locale) as Intl.Locale & {
      getTextInfo?: () => {direction?: string};
      textInfo?: {direction?: string};
    };
    const info =
      typeof loc.getTextInfo === 'function' ? loc.getTextInfo() : loc.textInfo;
    return info?.direction === 'rtl';
  } catch {
    return false;
  }
}

export function getCldrPluralCategories(locale: string): string[] {
  const rules = new Intl.PluralRules(locale);
  return [...rules.resolvedOptions().pluralCategories];
}

export function flattenTree(
  tree: LocaleTree,
  prefix = '',
): Record<string, string> {
  const out: Record<string, string> = {};
  for (const [key, value] of Object.entries(tree)) {
    const fullPath = prefix ? `${prefix}.${key}` : key;
    if (typeof value === 'string') {
      out[fullPath] = value;
    } else if (value && typeof value === 'object' && !Array.isArray(value)) {
      Object.assign(out, flattenTree(value, fullPath));
    }
  }
  return out;
}

export function unflattenTree(flat: Record<string, string>): LocaleTree {
  const root: LocaleTree = {};
  for (const [dottedKey, value] of Object.entries(flat)) {
    const parts = dottedKey.split('.');
    let cursor: LocaleTree = root;
    for (let i = 0; i < parts.length - 1; i++) {
      const part = parts[i];
      const existing = cursor[part];
      if (!existing || typeof existing === 'string') {
        cursor[part] = {};
      }
      cursor = cursor[part] as LocaleTree;
    }
    cursor[parts[parts.length - 1]] = value;
  }
  return root;
}

export function groupPluralKeys(
  flat: Record<string, string>,
): Map<string, PluralGroup> {
  const groups = new Map<string, PluralGroup>();
  for (const [key, value] of Object.entries(flat)) {
    const match = PLURAL_SUFFIX_RE.exec(key);
    const isPlural = match !== null;
    const base = isPlural ? key.replace(PLURAL_SUFFIX_RE, '') : key;
    const suffix = match ? match[1] : '';
    const existing = groups.get(base) ?? {plural: isPlural, variants: {}};
    existing.plural = existing.plural || isPlural;
    existing.variants[suffix] = value;
    groups.set(base, existing);
  }
  return groups;
}

export interface PlaceholderAnalysis {
  valid: string[];
  malformed: string[];
}

export function analyzePlaceholders(
  text: string,
  expectedVars?: ReadonlySet<string>,
): PlaceholderAnalysis {
  const validSet = new Set<string>();
  const malformed: string[] = [];

  for (const match of text.matchAll(PLACEHOLDER_RE)) {
    validSet.add(match[1]);
  }

  // Remove valid {{...}} placeholders, then inspect what remains for broken braces.
  const withoutValid = text.replace(PLACEHOLDER_RE, '');

  if (withoutValid.includes('{{') || withoutValid.includes('}}')) {
    malformed.push('unbalanced or malformed double braces ({{ / }})');
  }

  // Detect single-brace variable regressions like {count} when source expects {{count}}.
  if (expectedVars && expectedVars.size > 0) {
    for (const singleMatch of withoutValid.matchAll(/{\s*([\w.]+)\s*}/g)) {
      const name = singleMatch[1];
      if (expectedVars.has(name)) {
        malformed.push(
          `single-brace placeholder "{${name}}" (expected "{{${name}}}")`,
        );
      }
    }
  }

  return {
    valid: [...validSet].sort(),
    malformed,
  };
}

export interface RichTagAnalysis {
  tags: string[];
  unbalanced: string[];
}

const RICH_TAG_TOKEN_RE = /<(\/?)([a-zA-Z][\w-]*)(\s*\/?)>/g;

export function analyzeRichTags(text: string): RichTagAnalysis {
  const stack: string[] = [];
  const tags: string[] = [];
  const unbalanced: string[] = [];

  for (const match of text.matchAll(RICH_TAG_TOKEN_RE)) {
    const isClosing = match[1] === '/';
    const tagName = match[2];
    const isSelfClosing = match[3].includes('/');

    if (isSelfClosing) {
      tags.push(`<${tagName}/>`);
      continue;
    }
    if (!isClosing) {
      stack.push(tagName);
      tags.push(`<${tagName}>`);
    } else {
      const last = stack.pop();
      if (last !== tagName) {
        unbalanced.push(
          last
            ? `mismatched closing tag </${tagName}> (expected </${last}>)`
            : `unexpected closing tag </${tagName}>`,
        );
      }
    }
  }

  for (const unclosed of stack) {
    unbalanced.push(`unclosed tag <${unclosed}>`);
  }

  return {
    tags: tags.sort(),
    unbalanced,
  };
}

/**
 * Strips i18next {{...}} placeholders and rich-text XML tag wrappers (keeping
 * inner text) before checking glossary bans, so e.g. `{{ayah}}` never triggers
 * the Indonesian/Malay "Ayah" ban.
 */
export function stripPlaceholdersAndTagMarkup(text: string): string {
  return text.replace(PLACEHOLDER_RE, ' ').replace(RICH_TAG_TOKEN_RE, ' ');
}

export function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

export function buildWordRegex(pattern: string, isRegex = false): RegExp {
  const inner = isRegex ? `(?:${pattern})` : escapeRegex(pattern);
  // Unicode-aware word boundaries including combining marks (\p{M}) for
  // Bengali/Devanagari matras, Arabic tashkeel, and accented Latin scripts.
  return new RegExp(
    `(?<![\\p{L}\\p{M}\\p{N}_])${inner}(?![\\p{L}\\p{M}\\p{N}_])`,
    'iu',
  );
}

export function matchGlobPattern(pattern: string, target: string): boolean {
  const regexStr =
    '^' +
    pattern
      .split('*')
      .map(part => escapeRegex(part))
      .join('.*') +
    '$';
  return new RegExp(regexStr).test(target);
}

export function resolveKeyContext(
  metadata: ContextMetadataFile,
  fullKey: string,
): {
  entry?: KeyContextEntry;
  maxLength?: number;
  recommendedMaxLength?: number;
  maxLengthSource?: string;
} {
  const entry = metadata.keys[fullKey];
  if (entry?.maxLength !== undefined) {
    return {
      entry,
      maxLength: entry.maxLength,
      recommendedMaxLength: entry.recommendedMaxLength,
      maxLengthSource: fullKey,
    };
  }

  for (const budget of metadata.compactBudgets) {
    if (matchGlobPattern(budget.pattern, fullKey)) {
      return {
        entry,
        maxLength: budget.maxLength,
        recommendedMaxLength: entry?.recommendedMaxLength,
        maxLengthSource: budget.pattern,
      };
    }
  }

  return {
    entry,
    recommendedMaxLength: entry?.recommendedMaxLength,
  };
}

export function loadGlossary(rootDir = getRepoRoot()): GlossaryFile {
  const filePath = path.join(rootDir, 'i18n/glossary/bayaan-glossary.json');
  return JSON.parse(fs.readFileSync(filePath, 'utf8')) as GlossaryFile;
}

export function loadContextMetadata(
  rootDir = getRepoRoot(),
): ContextMetadataFile {
  const filePath = path.join(rootDir, 'i18n/context/metadata.json');
  return JSON.parse(fs.readFileSync(filePath, 'utf8')) as ContextMetadataFile;
}

export function formatGlossaryCsv(glossary: GlossaryFile): string {
  const headers = [
    'term_id',
    'category',
    'en',
    'pos',
    'definition_en',
    'policy',
    'ar',
    'id',
    'ur',
    'tr',
    'fr',
    'bn',
    'ms',
    'forbidden_terms',
    'translator_notes',
  ];
  const csvEscape = (value: unknown): string => {
    const str = String(value ?? '');
    if (/[",\r\n]/.test(str)) {
      return `"${str.replace(/"/g, '""')}"`;
    }
    return str;
  };
  const lines = [headers.join(',')];
  for (const term of glossary.terms) {
    const forbidden = Object.entries(term.forbiddenTerms ?? {})
      .flatMap(([lang, rules]) => rules.map(rule => `${lang}:${rule.pattern}`))
      .join('; ');
    const row = [
      term.id,
      term.category,
      term.en,
      term.pos,
      term.definitionEn,
      term.policy,
      term.ar.term,
      term.translations.id?.term ?? '',
      term.translations.ur?.term ?? '',
      term.translations.tr?.term ?? '',
      term.translations.fr?.term ?? '',
      term.translations.bn?.term ?? '',
      term.translations.ms?.term ?? '',
      forbidden,
      term.translatorNotes,
    ];
    lines.push(row.map(csvEscape).join(','));
  }
  return `${lines.join('\n')}\n`;
}

export function discoverLocaleDirs(localesDir: string): string[] {
  if (!fs.existsSync(localesDir)) {
    return [];
  }
  return fs
    .readdirSync(localesDir, {withFileTypes: true})
    .filter(entry => entry.isDirectory() && !entry.name.startsWith('.'))
    .map(entry => entry.name)
    .sort();
}

export function discoverNamespaces(sourceLocaleDir: string): string[] {
  return fs
    .readdirSync(sourceLocaleDir)
    .filter(file => file.endsWith('.json'))
    .map(file => file.replace(/\.json$/, ''))
    .sort();
}

export function readLocaleNamespaces(
  localesDir: string,
  locale: string,
  namespaces: string[],
): {
  trees: Record<string, LocaleTree>;
  missingFiles: string[];
  parseErrors: Array<{namespace: string; error: string}>;
} {
  const trees: Record<string, LocaleTree> = {};
  const missingFiles: string[] = [];
  const parseErrors: Array<{namespace: string; error: string}> = [];

  for (const ns of namespaces) {
    const filePath = path.join(localesDir, locale, `${ns}.json`);
    if (!fs.existsSync(filePath)) {
      missingFiles.push(ns);
      continue;
    }
    try {
      const parsed = JSON.parse(fs.readFileSync(filePath, 'utf8'));
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
        parseErrors.push({
          namespace: ns,
          error: 'Namespace root must be a JSON object',
        });
        continue;
      }
      trees[ns] = parsed as LocaleTree;
    } catch (error) {
      parseErrors.push({
        namespace: ns,
        error: error instanceof Error ? error.message : String(error),
      });
    }
  }

  return {trees, missingFiles, parseErrors};
}

export function matchGlossaryTerms(
  glossary: GlossaryFile,
  sourceText: string,
  arText?: string,
): GlossaryTerm[] {
  const matched: GlossaryTerm[] = [];
  const combinedEn = sourceText;
  const combinedAr = arText ?? '';

  for (const term of glossary.terms) {
    const enTokens = term.enVariants?.length ? term.enVariants : [term.en];
    const enHit = enTokens.some(token =>
      buildWordRegex(token).test(combinedEn),
    );
    const arTokens = [
      term.ar.term,
      ...(term.ar.plural ? [term.ar.plural] : []),
      ...(term.ar.aliases ?? []),
    ];
    const arHit =
      combinedAr.length > 0 &&
      arTokens.some(token => token.length > 0 && combinedAr.includes(token));

    if (enHit || arHit) {
      matched.push(term);
    }
  }

  return matched;
}

export function sha256(value: string): string {
  return crypto.createHash('sha256').update(value, 'utf8').digest('hex');
}
