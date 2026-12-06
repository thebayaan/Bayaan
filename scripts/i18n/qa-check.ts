// @ai-generated
// Strict automated QA validator for Bayaan's localization files.
// Enforces: key coverage, placeholder parity, rich-text tag parity, CLDR plural
// completeness (Node Intl.PluralRules), Islamic glossary trap bans, compact UI
// maxLength budgets + runaway length checks, LLM/untranslated artifact checks,
// and RTL/BiDi safety.
//
// Usage:
//   npm run i18n:qa
//   npx tsx scripts/i18n/qa-check.ts --lang id,ur,tr,fr,bn,ms
//   npx tsx scripts/i18n/qa-check.ts --json --strict-warnings

import fs from 'fs';
import path from 'path';
import {
  ContextMetadataFile,
  GlossaryFile,
  LocaleTree,
  SOURCE_LOCALE,
  analyzePlaceholders,
  analyzeRichTags,
  buildWordRegex,
  discoverLocaleDirs,
  discoverNamespaces,
  flattenTree,
  getCldrPluralCategories,
  getRepoRoot,
  groupPluralKeys,
  isRtlLocale,
  isSacredPath,
  loadContextMetadata,
  loadGlossary,
  matchGlobPattern,
  readLocaleNamespaces,
  resolveKeyContext,
  stripPlaceholdersAndTagMarkup,
} from './lib';

export type QaSeverity = 'error' | 'warn';

export type QaRuleCode =
  | 'missing-locale'
  | 'missing-namespace'
  | 'invalid-json'
  | 'missing-key'
  | 'extra-key'
  | 'empty-value'
  | 'placeholder-mismatch'
  | 'malformed-placeholder'
  | 'rich-tag-mismatch'
  | 'unbalanced-rich-tag'
  | 'missing-plural-category'
  | 'extra-plural-category'
  | 'plural-bare-key'
  | 'unexpected-plural-suffix'
  | 'glossary-trap'
  | 'max-length-exceeded'
  | 'recommended-length-exceeded'
  | 'runaway-length'
  | 'llm-artifact'
  | 'possible-untranslated'
  | 'bidi-deprecated-control'
  | 'bidi-unbalanced-isolate'
  | 'rtl-unbalanced-delimiters'
  | 'metadata-stale-key'
  | 'sacred-path-modified';

export interface QaIssue {
  locale: string;
  namespace: string;
  key: string;
  severity: QaSeverity;
  code: QaRuleCode;
  message: string;
}

export interface LocaleQaReport {
  locale: string;
  rtl: boolean;
  cldrPlurals: string[];
  totalSourceLogicalKeys: number;
  translatedLogicalKeys: number;
  totalLeafKeys: number;
  errors: QaIssue[];
  warnings: QaIssue[];
}

export interface QaRunSummary {
  passed: boolean;
  sourceLocale: string;
  namespaces: string[];
  sourceIssues: QaIssue[];
  locales: LocaleQaReport[];
  sacredPathIssues: QaIssue[];
  totalErrors: number;
  totalWarnings: number;
}

export interface ValidateLocaleOptions {
  locale: string;
  enNamespaces: Record<string, LocaleTree>;
  targetNamespaces: Record<string, LocaleTree>;
  missingFiles?: string[];
  parseErrors?: Array<{namespace: string; error: string}>;
  glossary: GlossaryFile;
  metadata: ContextMetadataFile;
  allowPartial?: boolean;
}

const DEPRECATED_BIDI_RE = /[\u202A-\u202E]/;
const LLM_PREAMBLE_RE =
  /^(?:(?:translation|translated|note|output|result|here is(?: the translation)?)\s*:|(?:sure|certainly|of course),\s+here\b)/i;
const UNRESOLVED_MARKER_RE =
  /\b(?:TODO|FIXME|TBD|UNTRANSLATED|XXX_TRANSLATE)\b/;

/**
 * Proper-name / scholarly-title key patterns legitimately identical to English
 * in Latin-script locales (CarPlay, canonical rewayah chains, tafsir/translation titles).
 */
const PROPER_NAME_UNTRANSLATED_ALLOWLIST = [
  'content:rewayah.*',
  'content:rewayat.people.*',
  'content:rewayat.entries.*.displayName',
  'content:onboarding.carplay.title',
  'home:tafseerNames.*',
  'sheets:translationContent.names.*',
];

function checkIsolateBalance(text: string): boolean {
  let depth = 0;
  for (const ch of text) {
    if (ch === '\u2066' || ch === '\u2067' || ch === '\u2068') {
      depth += 1;
    } else if (ch === '\u2069') {
      depth -= 1;
      if (depth < 0) {
        return false;
      }
    }
  }
  return depth === 0;
}

function isDelimiterBalanced(
  text: string,
  open: string,
  close: string,
): boolean {
  let depth = 0;
  for (const ch of text) {
    if (ch === open) {
      depth += 1;
    } else if (ch === close) {
      depth -= 1;
      if (depth < 0) {
        return false;
      }
    }
  }
  return depth === 0;
}

function countAlphaWords(text: string): number {
  const cleaned = stripPlaceholdersAndTagMarkup(text);
  const matches = cleaned.match(/[A-Za-z]{2,}/g);
  return matches ? matches.length : 0;
}

function getApplicableForbiddenRules(glossary: GlossaryFile, locale: string) {
  const lowerLocale = locale.toLowerCase();
  const primary = lowerLocale.split(/[-_]/)[0];
  const rules: Array<{
    termId: string;
    pattern: string;
    regex: RegExp;
    whenSourceMatches?: RegExp;
    severity: QaSeverity;
    reason: string;
  }> = [];

  for (const term of glossary.terms) {
    if (!term.forbiddenTerms) {
      continue;
    }
    const keysToCheck = new Set<string>(['*', lowerLocale, primary]);
    for (const ruleKey of keysToCheck) {
      const list = term.forbiddenTerms[ruleKey];
      if (!list) {
        continue;
      }
      for (const rule of list) {
        rules.push({
          termId: term.id,
          pattern: rule.pattern,
          regex: buildWordRegex(rule.pattern, rule.isRegex),
          whenSourceMatches: rule.whenSourceMatches
            ? new RegExp(rule.whenSourceMatches, 'iu')
            : undefined,
          severity: rule.severity,
          reason: rule.reason,
        });
      }
    }
  }

  return rules;
}

function validateSourceNamespaces(
  enNamespaces: Record<string, LocaleTree>,
  metadata: ContextMetadataFile,
): QaIssue[] {
  const issues: QaIssue[] = [];
  const enCategories = getCldrPluralCategories(SOURCE_LOCALE);
  const allEnFlatKeys = new Set<string>();

  for (const [ns, tree] of Object.entries(enNamespaces)) {
    const flat = flattenTree(tree);
    const groups = groupPluralKeys(flat);

    for (const [key, value] of Object.entries(flat)) {
      allEnFlatKeys.add(`${ns}:${key}`);
      if (value.trim() === '') {
        issues.push({
          locale: SOURCE_LOCALE,
          namespace: ns,
          key,
          severity: 'error',
          code: 'empty-value',
          message: 'Source string is empty or whitespace-only.',
        });
      }
      const placeholderCheck = analyzePlaceholders(value);
      for (const err of placeholderCheck.malformed) {
        issues.push({
          locale: SOURCE_LOCALE,
          namespace: ns,
          key,
          severity: 'error',
          code: 'malformed-placeholder',
          message: `Source placeholder syntax error: ${err}`,
        });
      }
      const tagCheck = analyzeRichTags(value);
      for (const err of tagCheck.unbalanced) {
        issues.push({
          locale: SOURCE_LOCALE,
          namespace: ns,
          key,
          severity: 'error',
          code: 'unbalanced-rich-tag',
          message: `Source rich-text tag error: ${err}`,
        });
      }
    }

    for (const [base, group] of groups) {
      if (!group.plural) {
        continue;
      }
      for (const cat of enCategories) {
        if (!(cat in group.variants)) {
          issues.push({
            locale: SOURCE_LOCALE,
            namespace: ns,
            key: `${base}_${cat}`,
            severity: 'error',
            code: 'missing-plural-category',
            message: `Source plural key "${base}" is missing CLDR category "_${cat}".`,
          });
        }
      }
    }
  }

  // Ensure every documented key in i18n/context/metadata.json exists in en.
  for (const documentedKey of Object.keys(metadata.keys)) {
    if (!allEnFlatKeys.has(documentedKey)) {
      const [ns = 'metadata', key = documentedKey] = documentedKey.split(':');
      issues.push({
        locale: SOURCE_LOCALE,
        namespace: ns,
        key,
        severity: 'error',
        code: 'metadata-stale-key',
        message: `Key "${documentedKey}" in i18n/context/metadata.json does not exist in en locales.`,
      });
    }
  }

  return issues;
}

export function validateLocaleNamespaces(
  options: ValidateLocaleOptions,
): LocaleQaReport {
  const {
    locale,
    enNamespaces,
    targetNamespaces,
    missingFiles = [],
    parseErrors = [],
    glossary,
    metadata,
    allowPartial = false,
  } = options;

  const rtl = isRtlLocale(locale);
  const cldrPlurals = getCldrPluralCategories(locale);
  const cldrPluralSet = new Set(cldrPlurals);
  const forbiddenRules = getApplicableForbiddenRules(glossary, locale);

  const errors: QaIssue[] = [];
  const warnings: QaIssue[] = [];

  const record = (issue: QaIssue) => {
    if (issue.severity === 'error') {
      errors.push(issue);
    } else {
      warnings.push(issue);
    }
  };

  for (const ns of missingFiles) {
    record({
      locale,
      namespace: ns,
      key: '*',
      severity: 'error',
      code: 'missing-namespace',
      message: `Missing namespace file "${locale}/${ns}.json".`,
    });
  }

  for (const parseErr of parseErrors) {
    record({
      locale,
      namespace: parseErr.namespace,
      key: '*',
      severity: 'error',
      code: 'invalid-json',
      message: `Failed to parse "${locale}/${parseErr.namespace}.json": ${parseErr.error}`,
    });
  }

  let totalSourceLogicalKeys = 0;
  let translatedLogicalKeys = 0;
  let totalLeafKeys = 0;

  for (const [ns, enTree] of Object.entries(enNamespaces)) {
    const enFlat = flattenTree(enTree);
    const enGroups = groupPluralKeys(enFlat);
    totalSourceLogicalKeys += enGroups.size;

    const targetTree = targetNamespaces[ns];
    if (!targetTree) {
      continue;
    }

    const targetFlat = flattenTree(targetTree);
    const targetGroups = groupPluralKeys(targetFlat);
    totalLeafKeys += Object.keys(targetFlat).length;

    // 1. Extra keys not present in English source.
    for (const base of targetGroups.keys()) {
      if (!enGroups.has(base)) {
        record({
          locale,
          namespace: ns,
          key: base,
          severity: 'error',
          code: 'extra-key',
          message: `Extra key "${ns}:${base}" does not exist in source locale (${SOURCE_LOCALE}).`,
        });
      }
    }

    // 2. Check every English logical key against the target locale.
    for (const [base, enGroup] of enGroups) {
      const targetGroup = targetGroups.get(base);
      if (!targetGroup) {
        if (!allowPartial) {
          record({
            locale,
            namespace: ns,
            key: base,
            severity: 'error',
            code: 'missing-key',
            message: `Missing translation for "${ns}:${base}".`,
          });
        }
        continue;
      }

      translatedLogicalKeys += 1;

      // 2a. Plural structure validation (CLDR completeness & zero extraneous forms).
      if (enGroup.plural) {
        if ('' in targetGroup.variants) {
          record({
            locale,
            namespace: ns,
            key: base,
            severity: 'error',
            code: 'plural-bare-key',
            message: `Plural key "${ns}:${base}" has an unsuffixed entry; expected CLDR suffixes: ${cldrPlurals.join(
              ', ',
            )}.`,
          });
        }
        for (const cat of cldrPlurals) {
          if (!(cat in targetGroup.variants)) {
            record({
              locale,
              namespace: ns,
              key: `${base}_${cat}`,
              severity: 'error',
              code: 'missing-plural-category',
              message: `Missing required CLDR plural form "${base}_${cat}" for "${locale}" (required: [${cldrPlurals.join(
                ', ',
              )}]).`,
            });
          }
        }
        for (const suffix of Object.keys(targetGroup.variants)) {
          if (suffix !== '' && !cldrPluralSet.has(suffix)) {
            record({
              locale,
              namespace: ns,
              key: `${base}_${suffix}`,
              severity: 'error',
              code: 'extra-plural-category',
              message: `Extraneous plural form "${base}_${suffix}" is invalid for "${locale}" (allowed CLDR forms: [${cldrPlurals.join(
                ', ',
              )}]).`,
            });
          }
        }
      } else if (targetGroup.plural) {
        for (const suffix of Object.keys(targetGroup.variants)) {
          if (suffix !== '') {
            record({
              locale,
              namespace: ns,
              key: `${base}_${suffix}`,
              severity: 'error',
              code: 'unexpected-plural-suffix',
              message: `Key "${ns}:${base}" is not plural in "${SOURCE_LOCALE}", but "${locale}" defines "_${suffix}".`,
            });
          }
        }
      }

      // 2b. Placeholder parity across group (matching i18next / locales.test.ts rules).
      const enValues = Object.values(enGroup.variants);
      const enAllVars = new Set<string>();
      for (const v of enValues) {
        for (const name of analyzePlaceholders(v).valid) {
          enAllVars.add(name);
        }
      }

      const targetNonCountVars = new Set<string>();
      let targetHasCount = false;

      // 2c. Per-variant leaf checks.
      for (const [suffix, targetVal] of Object.entries(targetGroup.variants)) {
        const leafKey = suffix ? `${base}_${suffix}` : base;
        const fullKey = `${ns}:${leafKey}`;
        const enReferenceVal =
          enGroup.variants[suffix] ??
          enGroup.variants.other ??
          enGroup.variants[''] ??
          enValues[0] ??
          '';

        // Empty string check.
        if (targetVal.trim() === '') {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'empty-value',
            message: `Empty translation for "${fullKey}".`,
          });
          continue;
        }

        // Placeholder syntax & per-variant unknown var check.
        const ph = analyzePlaceholders(targetVal, enAllVars);
        for (const malformed of ph.malformed) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'malformed-placeholder',
            message: `Malformed placeholder in "${fullKey}": ${malformed}.`,
          });
        }

        for (const v of ph.valid) {
          if (v === 'count') {
            targetHasCount = true;
          } else {
            targetNonCountVars.add(v);
          }
          if (!enAllVars.has(v)) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'placeholder-mismatch',
              message: `Unexpected placeholder "{{${v}}}" in "${fullKey}" (source placeholders: [${[
                ...enAllVars,
              ]
                .sort()
                .join(', ')}]).`,
            });
          }
        }

        if (!enGroup.plural) {
          const expectedSorted = [...enAllVars].sort();
          const missingVars = expectedSorted.filter(v => !ph.valid.includes(v));
          if (missingVars.length > 0) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'placeholder-mismatch',
              message: `Missing placeholder(s) [${missingVars
                .map(v => `{{${v}}}`)
                .join(', ')}] in "${fullKey}".`,
            });
          }
        }

        // Rich-text tag parity (<brand>...</brand>, etc.).
        const enTags = analyzeRichTags(enReferenceVal);
        const targetTags = analyzeRichTags(targetVal);
        for (const err of targetTags.unbalanced) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'unbalanced-rich-tag',
            message: `Unbalanced rich-text tag in "${fullKey}": ${err}.`,
          });
        }
        if (enTags.tags.join(',') !== targetTags.tags.join(',')) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'rich-tag-mismatch',
            message: `Rich-text tags mismatch in "${fullKey}": expected [${
              enTags.tags.join(', ') || 'none'
            }], got [${targetTags.tags.join(', ') || 'none'}].`,
          });
        }

        // Glossary forbidden-term trap check (placeholders & tag names stripped first).
        const cleanedTarget = stripPlaceholdersAndTagMarkup(targetVal);
        for (const rule of forbiddenRules) {
          if (
            rule.whenSourceMatches &&
            !rule.whenSourceMatches.test(enReferenceVal)
          ) {
            continue;
          }
          if (rule.regex.test(cleanedTarget)) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: rule.severity,
              code: 'glossary-trap',
              message: `Glossary rule [${rule.termId}] triggered on "${fullKey}" (matched "${rule.pattern}"): ${rule.reason}`,
            });
          }
        }

        // Compact UI maxLength budget + runaway length check.
        const ctx = resolveKeyContext(metadata, fullKey);
        const baseCtx = suffix
          ? resolveKeyContext(metadata, `${ns}:${base}`)
          : undefined;
        const effectiveMaxLength = ctx.maxLength ?? baseCtx?.maxLength;
        const effectiveRecommended =
          ctx.recommendedMaxLength ?? baseCtx?.recommendedMaxLength;
        const doNotTranslate =
          ctx.entry?.doNotTranslate ?? baseCtx?.entry?.doNotTranslate ?? false;

        if (
          effectiveMaxLength !== undefined &&
          targetVal.length > effectiveMaxLength
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'max-length-exceeded',
            message: `Compact UI overflow on "${fullKey}": ${targetVal.length} chars exceeds maxLength ${effectiveMaxLength} ("${targetVal}").`,
          });
        } else if (
          effectiveRecommended !== undefined &&
          targetVal.length > effectiveRecommended
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'warn',
            code: 'recommended-length-exceeded',
            message: `Length advisory on "${fullKey}": ${targetVal.length} chars exceeds recommended ${effectiveRecommended} chars ("${targetVal}").`,
          });
        }

        if (enReferenceVal.length > 0 && !doNotTranslate) {
          const runawayLimit = Math.max(
            2.4 * enReferenceVal.length,
            enReferenceVal.length + 24,
          );
          if (targetVal.length > runawayLimit) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'warn',
              code: 'runaway-length',
              message: `Runaway translation length on "${fullKey}": ${
                targetVal.length
              } chars vs en ${
                enReferenceVal.length
              } chars (threshold ${Math.round(runawayLimit)}).`,
            });
          }
        }

        // LLM / corruption artifact detection.
        if (targetVal.includes('```') && !enReferenceVal.includes('```')) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'llm-artifact',
            message: `Markdown code fence detected in "${fullKey}".`,
          });
        }
        if (
          LLM_PREAMBLE_RE.test(targetVal.trim()) &&
          !LLM_PREAMBLE_RE.test(enReferenceVal.trim())
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'llm-artifact',
            message: `LLM preamble artifact detected in "${fullKey}": "${targetVal.slice(
              0,
              60,
            )}".`,
          });
        }
        if (
          UNRESOLVED_MARKER_RE.test(targetVal) &&
          !UNRESOLVED_MARKER_RE.test(enReferenceVal)
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'llm-artifact',
            message: `Unresolved translation marker (TODO/FIXME/TBD/UNTRANSLATED) detected in "${fullKey}".`,
          });
        }
        const trimmedTarget = targetVal.trim();
        const trimmedEn = enReferenceVal.trim();
        if (
          trimmedTarget.startsWith('{"') &&
          trimmedTarget.endsWith('"}') &&
          !(trimmedEn.startsWith('{"') && trimmedEn.endsWith('"}'))
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'error',
            code: 'llm-artifact',
            message: `Stray JSON object wrapper detected in "${fullKey}".`,
          });
        }

        // Untranslated multi-word English sentence detector.
        const isProperNameKey = PROPER_NAME_UNTRANSLATED_ALLOWLIST.some(pat =>
          matchGlobPattern(pat, fullKey),
        );
        if (
          !doNotTranslate &&
          !isProperNameKey &&
          trimmedTarget === trimmedEn &&
          countAlphaWords(trimmedEn) >= 3
        ) {
          record({
            locale,
            namespace: ns,
            key: leafKey,
            severity: 'warn',
            code: 'possible-untranslated',
            message: `Possible untranslated English string on "${fullKey}": "${trimmedTarget}".`,
          });
        }

        // RTL / BiDi sanity checks.
        if (rtl) {
          if (DEPRECATED_BIDI_RE.test(targetVal)) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'bidi-deprecated-control',
              message: `Deprecated BiDi control char (U+202A–U+202E) in "${fullKey}"; use Unicode isolates (U+2068/U+2069) instead.`,
            });
          }
          if (!checkIsolateBalance(targetVal)) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'bidi-unbalanced-isolate',
              message: `Unbalanced Unicode BiDi isolate controls (U+2066–U+2068 / U+2069) in "${fullKey}".`,
            });
          }
          if (
            isDelimiterBalanced(enReferenceVal, '(', ')') &&
            !isDelimiterBalanced(targetVal, '(', ')')
          ) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'rtl-unbalanced-delimiters',
              message: `Unbalanced parentheses "()" in RTL string "${fullKey}".`,
            });
          }
          if (
            isDelimiterBalanced(enReferenceVal, '[', ']') &&
            !isDelimiterBalanced(targetVal, '[', ']')
          ) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'rtl-unbalanced-delimiters',
              message: `Unbalanced brackets "[]" in RTL string "${fullKey}".`,
            });
          }
          if (!isDelimiterBalanced(targetVal, '«', '»')) {
            record({
              locale,
              namespace: ns,
              key: leafKey,
              severity: 'error',
              code: 'rtl-unbalanced-delimiters',
              message: `Unbalanced guillemets "«»" in RTL string "${fullKey}".`,
            });
          }
        }
      }

      // Group-level plural placeholder parity checks.
      if (enGroup.plural) {
        const expectedNonCount = [...enAllVars]
          .filter(v => v !== 'count')
          .sort();
        const missingNonCount = expectedNonCount.filter(
          v => !targetNonCountVars.has(v),
        );
        if (missingNonCount.length > 0) {
          record({
            locale,
            namespace: ns,
            key: base,
            severity: 'error',
            code: 'placeholder-mismatch',
            message: `Plural group "${ns}:${base}" is missing placeholder(s) [${missingNonCount
              .map(v => `{{${v}}}`)
              .join(', ')}].`,
          });
        }
        if (enAllVars.has('count') && !targetHasCount) {
          record({
            locale,
            namespace: ns,
            key: base,
            severity: 'error',
            code: 'placeholder-mismatch',
            message: `Plural group "${ns}:${base}" never interpolates "{{count}}" in any plural form.`,
          });
        }
      }
    }
  }

  return {
    locale,
    rtl,
    cldrPlurals,
    totalSourceLogicalKeys,
    translatedLogicalKeys,
    totalLeafKeys,
    errors,
    warnings,
  };
}

export function checkSacredPaths(
  paths: string[],
  rootDir = getRepoRoot(),
): QaIssue[] {
  const issues: QaIssue[] = [];
  for (const filePath of paths) {
    if (isSacredPath(filePath, rootDir)) {
      issues.push({
        locale: '*',
        namespace: 'sacred-guard',
        key: filePath,
        severity: 'error',
        code: 'sacred-path-modified',
        message: `Sacred path "${filePath}" must never be modified by automated localization workflows.`,
      });
    }
  }
  return issues;
}

export interface QaCliOptions {
  rootDir?: string;
  locales?: string[];
  allowPartial?: boolean;
  strictWarnings?: boolean;
  sacredPathsToCheck?: string[];
}

export function runQaCheck(options: QaCliOptions = {}): QaRunSummary {
  const rootDir = options.rootDir ?? getRepoRoot();
  const localesDir = path.join(rootDir, 'i18n/locales');
  const sourceDir = path.join(localesDir, SOURCE_LOCALE);
  const namespaces = discoverNamespaces(sourceDir);
  const glossary = loadGlossary(rootDir);
  const metadata = loadContextMetadata(rootDir);

  const enRead = readLocaleNamespaces(localesDir, SOURCE_LOCALE, namespaces);
  const sourceIssues: QaIssue[] = [];
  for (const err of enRead.parseErrors) {
    sourceIssues.push({
      locale: SOURCE_LOCALE,
      namespace: err.namespace,
      key: '*',
      severity: 'error',
      code: 'invalid-json',
      message: `Source JSON parse error in "${err.namespace}.json": ${err.error}`,
    });
  }
  sourceIssues.push(...validateSourceNamespaces(enRead.trees, metadata));

  const discovered = discoverLocaleDirs(localesDir).filter(
    loc => loc !== SOURCE_LOCALE,
  );
  const targetLocales =
    options.locales && options.locales.length > 0
      ? options.locales.filter(loc => loc !== SOURCE_LOCALE)
      : discovered;

  const localeReports: LocaleQaReport[] = [];

  for (const locale of targetLocales) {
    const localeDir = path.join(localesDir, locale);
    if (!fs.existsSync(localeDir)) {
      localeReports.push({
        locale,
        rtl: isRtlLocale(locale),
        cldrPlurals: getCldrPluralCategories(locale),
        totalSourceLogicalKeys: 0,
        translatedLogicalKeys: 0,
        totalLeafKeys: 0,
        errors: [
          {
            locale,
            namespace: '*',
            key: '*',
            severity: 'error',
            code: 'missing-locale',
            message: `Locale directory "i18n/locales/${locale}" does not exist.`,
          },
        ],
        warnings: [],
      });
      continue;
    }

    const readResult = readLocaleNamespaces(localesDir, locale, namespaces);
    const report = validateLocaleNamespaces({
      locale,
      enNamespaces: enRead.trees,
      targetNamespaces: readResult.trees,
      missingFiles: readResult.missingFiles,
      parseErrors: readResult.parseErrors,
      glossary,
      metadata,
      allowPartial: options.allowPartial,
    });
    localeReports.push(report);
  }

  const sacredPathIssues = options.sacredPathsToCheck
    ? checkSacredPaths(options.sacredPathsToCheck, rootDir)
    : [];

  const totalErrors =
    sourceIssues.filter(i => i.severity === 'error').length +
    sacredPathIssues.length +
    localeReports.reduce((sum, r) => sum + r.errors.length, 0);

  const totalWarnings =
    sourceIssues.filter(i => i.severity === 'warn').length +
    localeReports.reduce((sum, r) => sum + r.warnings.length, 0);

  const passed =
    totalErrors === 0 && (!options.strictWarnings || totalWarnings === 0);

  return {
    passed,
    sourceLocale: SOURCE_LOCALE,
    namespaces,
    sourceIssues,
    locales: localeReports,
    sacredPathIssues,
    totalErrors,
    totalWarnings,
  };
}

function parseCliArgs(argv: string[]): {
  locales?: string[];
  json: boolean;
  allowPartial: boolean;
  strictWarnings: boolean;
  sacredPathsToCheck?: string[];
  help: boolean;
} {
  let locales: string[] | undefined;
  let json = false;
  let allowPartial = false;
  let strictWarnings = false;
  let sacredPathsToCheck: string[] | undefined;
  let help = false;

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') {
      help = true;
    } else if (arg === '--json') {
      json = true;
    } else if (arg === '--allow-partial') {
      allowPartial = true;
    } else if (arg === '--strict-warnings') {
      strictWarnings = true;
    } else if (arg === '--lang' || arg === '--langs') {
      const next = argv[++i];
      if (next) {
        locales = next
          .split(',')
          .map(s => s.trim())
          .filter(Boolean);
      }
    } else if (arg.startsWith('--lang=')) {
      locales = arg
        .slice('--lang='.length)
        .split(',')
        .map(s => s.trim())
        .filter(Boolean);
    } else if (arg === '--check-sacred-paths') {
      const next = argv[++i];
      if (next) {
        sacredPathsToCheck = next
          .split(',')
          .map(s => s.trim())
          .filter(Boolean);
      }
    }
  }

  return {
    locales,
    json,
    allowPartial,
    strictWarnings,
    sacredPathsToCheck,
    help,
  };
}

function printHumanSummary(summary: QaRunSummary): void {
  console.log(
    `[i18n:qa] Source: ${summary.sourceLocale} (${
      summary.namespaces.length
    } namespaces: ${summary.namespaces.join(', ')})`,
  );

  if (summary.sourceIssues.length > 0) {
    console.log(`\nSource (${summary.sourceLocale}) issues:`);
    for (const issue of summary.sourceIssues) {
      console.log(
        `  [${issue.severity.toUpperCase()}] ${issue.code} ${issue.namespace}:${
          issue.key
        } — ${issue.message}`,
      );
    }
  }

  if (summary.sacredPathIssues.length > 0) {
    console.log('\nSacred-path guard violations:');
    for (const issue of summary.sacredPathIssues) {
      console.log(`  [ERROR] ${issue.code} ${issue.key} — ${issue.message}`);
    }
  }

  for (const report of summary.locales) {
    const coveragePct =
      report.totalSourceLogicalKeys > 0
        ? (
            (report.translatedLogicalKeys / report.totalSourceLogicalKeys) *
            100
          ).toFixed(1)
        : '0.0';
    const status = report.errors.length === 0 ? 'PASS' : 'FAIL';
    console.log(
      `\n[${status}] ${report.locale} (${
        report.rtl ? 'RTL' : 'LTR'
      }, plurals=[${report.cldrPlurals.join(',')}], coverage=${
        report.translatedLogicalKeys
      }/${report.totalSourceLogicalKeys} (${coveragePct}%), leaves=${
        report.totalLeafKeys
      }, errors=${report.errors.length}, warnings=${report.warnings.length})`,
    );
    for (const err of report.errors) {
      console.log(
        `  [ERROR] ${err.code} ${err.namespace}:${err.key} — ${err.message}`,
      );
    }
    for (const warn of report.warnings) {
      console.log(
        `  [WARN]  ${warn.code} ${warn.namespace}:${warn.key} — ${warn.message}`,
      );
    }
  }

  console.log(
    `\n[i18n:qa] Result: ${summary.passed ? 'PASSED' : 'FAILED'} (${
      summary.totalErrors
    } error(s), ${summary.totalWarnings} warning(s))`,
  );
}

function main(): void {
  const args = parseCliArgs(process.argv.slice(2));
  if (args.help) {
    console.log(
      [
        'Usage: npx tsx scripts/i18n/qa-check.ts [options]',
        '',
        'Options:',
        '  --lang id,ur,tr          Validate specific comma-separated locale(s) (default: all present in i18n/locales/)',
        '  --allow-partial          Skip missing-key errors (for in-progress locales)',
        '  --strict-warnings        Fail with non-zero exit code on warnings',
        '  --check-sacred-paths a,b Fail if any listed repo-relative path is sacred (data/**, assets/data/**, i18n/locales/ar/**)',
        '  --json                   Output full machine-readable JSON report',
        '  -h, --help               Show this help message',
      ].join('\n'),
    );
    return;
  }

  const summary = runQaCheck({
    locales: args.locales,
    allowPartial: args.allowPartial,
    strictWarnings: args.strictWarnings,
    sacredPathsToCheck: args.sacredPathsToCheck,
  });

  if (args.json) {
    console.log(JSON.stringify(summary, null, 2));
  } else {
    printHumanSummary(summary);
  }

  if (!summary.passed) {
    process.exit(1);
  }
}

if (require.main === module) {
  main();
}
