// @ai-generated
// Reusable incremental dual-source (en + ar) AI translation CLI for Bayaan.
// Scales cleanly to 40+ languages with zero TMS dependency, using:
//   - Dual-source context: English (en) + gold-standard human Arabic (ar)
//   - Master Islamic glossary & per-locale forbidden-term rules
//   - Key disambiguation & compact maxLength metadata (i18n/context/metadata.json)
//   - Exact Node Intl.PluralRules(lang) CLDR plural suffix generation
//   - Incremental SHA-256 source hash diffing (i18n/.translation-hashes.json)
//   - Self-healing retry loop powered by scripts/i18n/qa-check.ts
//   - Hard sacred-path refusal (never touches data/**, assets/data/**, i18n/locales/ar/**)
//
// Usage:
//   npm run i18n:translate -- --lang id,ur,tr,fr,bn,ms --dry-run
//   GEMINI_API_KEY=... npm run i18n:translate -- --lang id,ms
//   ANTHROPIC_API_KEY=... npm run i18n:translate -- --lang fr --provider anthropic
//   OPENAI_API_KEY=... npm run i18n:translate -- --lang tr --provider openai

import fs from 'fs';
import path from 'path';
import {
  ContextMetadataFile,
  GlossaryFile,
  GlossaryTerm,
  LocaleTree,
  PluralGroup,
  REFERENCE_LOCALE,
  SOURCE_LOCALE,
  discoverNamespaces,
  flattenTree,
  getCldrPluralCategories,
  getRepoRoot,
  groupPluralKeys,
  isRtlLocale,
  isSacredPath,
  loadContextMetadata,
  loadGlossary,
  matchGlossaryTerms,
  readLocaleNamespaces,
  resolveKeyContext,
  sha256,
  unflattenTree,
} from './lib';
import {QaIssue, validateLocaleNamespaces} from './qa-check';

export type AiProvider = 'gemini' | 'anthropic' | 'openai';

export interface ProviderConfig {
  provider: AiProvider;
  apiKey: string;
  model: string;
}

export interface TranslationHashStore {
  schemaVersion: 1;
  locales: Record<string, Record<string, string>>;
}

export interface BatchEntry {
  baseKey: string;
  fullBaseKey: string;
  plural: boolean;
  en: Record<string, string>;
  ar: Record<string, string>;
  expectedLeafKeys: string[];
  sourceHash: string;
  context?: {
    description?: string;
    screen?: string;
    uiElement?: string;
    maxLength?: number;
    recommendedMaxLength?: number;
    doNotTranslate?: boolean;
    scholarlySensitive?: boolean;
    example?: string;
  };
}

export interface TranslationBatch {
  locale: string;
  namespace: string;
  section: string;
  batchIndex: number;
  entries: BatchEntry[];
  matchedGlossary: GlossaryTerm[];
  cldrPlurals: string[];
  rtl: boolean;
  estimatedInputTokens: number;
  estimatedOutputTokens: number;
}

export interface LocaleTranslationPlan {
  locale: string;
  languageName: string;
  rtl: boolean;
  cldrPlurals: string[];
  totalLogicalKeys: number;
  keysToTranslate: number;
  keysSkippedUnchanged: number;
  batches: TranslationBatch[];
  estimatedInputTokens: number;
  estimatedOutputTokens: number;
  estimatedCostUsd: Record<AiProvider, number>;
}

export interface TranslateRunOptions {
  rootDir?: string;
  locales: string[];
  namespaces?: string[];
  provider?: AiProvider;
  model?: string;
  dryRun?: boolean;
  force?: boolean;
  syncHashes?: boolean;
  maxBatchSize?: number;
  maxRetries?: number;
  hashStorePath?: string;
  callModel?: ModelCaller;
  env?: Record<string, string | undefined>;
}

export interface ModelPrompt {
  system: string;
  user: string;
}

export type ModelCaller = (
  prompt: ModelPrompt,
  config: ProviderConfig,
) => Promise<string>;

const DEFAULT_MAX_BATCH_SIZE = 40;
const DEFAULT_MAX_RETRIES = 2;

export const DEFAULT_MODELS: Readonly<Record<AiProvider, string>> = {
  gemini: 'gemini-2.5-pro',
  anthropic: 'claude-sonnet-4-20250514',
  openai: 'gpt-4.1',
};

/** Approximate $/1M tokens [input, output] for dry-run cost estimation. */
const PROVIDER_PRICING_PER_MILLION: Readonly<
  Record<AiProvider, {input: number; output: number}>
> = {
  gemini: {input: 1.25, output: 10.0},
  anthropic: {input: 3.0, output: 15.0},
  openai: {input: 2.0, output: 8.0},
};

const LOCALE_STYLE_GUIDES: Readonly<Record<string, string>> = {
  id: 'Natural modern Kemenag-aligned Bahasa Indonesia. CRITICAL: NEVER use "Ayah" (means Father) — always use "Ayat". Keep brand "Bayaan".',
  ur: "Polite, idiomatic modern Urdu (RTL, Nastaliq/Arabic script) matching IndoPak Quran conventions (پارہ for Juz, آیت for Ayah, سورۃ/سورہ for Surah, قاری for Reciter, بیان for Bayaan). Clarify I'rab as grammatical parsing (نحوی تجزیہ) so it is not confused with vowel marks.",
  tr: 'Natural, respectful Diyanet-aligned Turkish (Sure, Ayet, Cüz, Tecvid, Tefsir, Rivayet, Kâri, Mekkî/Medenî, Verş). Keep brand "Bayaan".',
  fr: 'Natural, respectful French using polite "vous" register, matching Francophone/Maghreb Quran conventions (Sourate, Verset, Juz, Tajwid, Tafsir, Riwaya, Warch, Récitateur). Pay close attention to French CLDR plural forms: _one, _many, and _other.',
  bn: 'Natural modern Cholitobhasha Bengali aligned with Islamic Foundation Bangladesh conventions (সূরা, আয়াত, পারা, তাজবীদ, তাফসীর, ক্বারী, কিরাআত, বায়ান).',
  ms: 'Authentic Bahasa Melayu (DBP/JAKIM standard — distinct from Indonesian: Juzuk, Zikir, Solat, Hafazan, Muat turun). CRITICAL: NEVER use "Ayah" (means Father) — always use "Ayat". Keep brand "Bayaan".',
  fa: 'Polite, scholarly modern Persian (RTL), preserving authentic Islamic terminology (سوره، آیه، جزء، تجوید، تفسیر، مصحف، قاری).',
  de: 'Natural, clear German using respectful register and standard Islamic German conventions (Sure, Vers/Ayah, Dschuz/Juz, Tadschwid, Tafsir, Rezitator).',
  ru: 'Natural Russian using standard Russian Islamic conventions (Сура, Аят, Джуз, Таджвид, Тафсир, Чтец). Strictly provide all 4 Russian CLDR plural forms: _one, _few, _many, _other.',
  es: 'Natural neutral Spanish using respectful tone (Sura, Aleya/Versículo, Yuz/Juz, Taywid, Tafsir, Recitador). Provide all 3 Spanish CLDR plural forms: _one, _many, _other.',
};

const LOCALE_CODE_RE = /^[a-zA-Z]{2,3}(?:-[a-zA-Z0-9]{2,8})*$/;

export function assertSafeTargetLocale(locale: string): void {
  if (!LOCALE_CODE_RE.test(locale)) {
    throw new Error(
      `Invalid target locale "${locale}". Expected BCP-47 language code (e.g. "id", "ur", "zh-Hans", "pt-BR").`,
    );
  }
  const normalized = locale.toLowerCase();
  if (normalized === SOURCE_LOCALE) {
    throw new Error(
      `Refusing to translate source locale "${SOURCE_LOCALE}". Edit English source files directly.`,
    );
  }
  if (
    normalized === REFERENCE_LOCALE ||
    normalized.startsWith(`${REFERENCE_LOCALE}-`)
  ) {
    throw new Error(
      `Refusing to translate "${locale}": Arabic (i18n/locales/ar/**) is human-authored gold standard and protected from AI writes.`,
    );
  }
}

export function assertSafeWritePath(targetPath: string, rootDir: string): void {
  if (isSacredPath(targetPath, rootDir)) {
    throw new Error(
      `Refusing to write to sacred path "${targetPath}". Sacred paths (data/**, assets/data/**, i18n/locales/ar/**) are strictly protected.`,
    );
  }
  const resolvedRoot = path.resolve(rootDir);
  const resolvedTarget = path.resolve(targetPath);
  if (!resolvedTarget.startsWith(`${resolvedRoot}${path.sep}`)) {
    throw new Error(
      `Refusing to write outside repository root: "${targetPath}".`,
    );
  }
}

export function resolveLanguageName(locale: string): string {
  try {
    const dn = new Intl.DisplayNames(['en'], {type: 'language'});
    return dn.of(locale) ?? locale;
  } catch {
    return locale;
  }
}

export function computeLogicalKeyHash(
  enGroup: PluralGroup,
  arGroup: PluralGroup | undefined,
  contextMeta: unknown,
): string {
  const payload = {
    plural: enGroup.plural,
    en: Object.keys(enGroup.variants)
      .sort()
      .reduce<Record<string, string>>((acc, k) => {
        acc[k] = enGroup.variants[k];
        return acc;
      }, {}),
    ar: arGroup
      ? Object.keys(arGroup.variants)
          .sort()
          .reduce<Record<string, string>>((acc, k) => {
            acc[k] = arGroup.variants[k];
            return acc;
          }, {})
      : {},
    context: contextMeta ?? null,
  };
  return sha256(JSON.stringify(payload));
}

export function loadHashStore(hashFilePath: string): TranslationHashStore {
  if (!fs.existsSync(hashFilePath)) {
    return {schemaVersion: 1, locales: {}};
  }
  try {
    const parsed = JSON.parse(
      fs.readFileSync(hashFilePath, 'utf8'),
    ) as TranslationHashStore;
    if (
      parsed &&
      parsed.schemaVersion === 1 &&
      typeof parsed.locales === 'object'
    ) {
      return parsed;
    }
  } catch {
    // Fall back to empty store if corrupted.
  }
  return {schemaVersion: 1, locales: {}};
}

export function saveHashStore(
  hashFilePath: string,
  store: TranslationHashStore,
  rootDir: string,
): void {
  assertSafeWritePath(hashFilePath, rootDir);
  const sortedLocales: Record<string, Record<string, string>> = {};
  for (const locale of Object.keys(store.locales).sort()) {
    const sortedKeys: Record<string, string> = {};
    for (const key of Object.keys(store.locales[locale]).sort()) {
      sortedKeys[key] = store.locales[locale][key];
    }
    sortedLocales[locale] = sortedKeys;
  }
  const output: TranslationHashStore = {
    schemaVersion: 1,
    locales: sortedLocales,
  };
  fs.mkdirSync(path.dirname(hashFilePath), {recursive: true});
  fs.writeFileSync(
    hashFilePath,
    `${JSON.stringify(output, null, 2)}\n`,
    'utf8',
  );
}

export function estimateTokens(text: string): number {
  return Math.max(1, Math.ceil(text.length / 3.6));
}

export function estimateBatchCostUsd(
  inputTokens: number,
  outputTokens: number,
): Record<AiProvider, number> {
  const out = {} as Record<AiProvider, number>;
  for (const provider of ['gemini', 'anthropic', 'openai'] as const) {
    const price = PROVIDER_PRICING_PER_MILLION[provider];
    const cost =
      (inputTokens / 1_000_000) * price.input +
      (outputTokens / 1_000_000) * price.output;
    out[provider] = Number(cost.toFixed(4));
  }
  return out;
}

export function detectProvider(
  explicitProvider?: AiProvider,
  explicitModel?: string,
  env: Record<string, string | undefined> = process.env,
): ProviderConfig {
  const resolveKey = (p: AiProvider): string | undefined => {
    if (p === 'gemini') {
      return env.GEMINI_API_KEY;
    }
    if (p === 'anthropic') {
      return env.ANTHROPIC_API_KEY;
    }
    return env.OPENAI_API_KEY;
  };

  if (explicitProvider) {
    const apiKey = resolveKey(explicitProvider);
    if (!apiKey) {
      const envName =
        explicitProvider === 'gemini'
          ? 'GEMINI_API_KEY'
          : explicitProvider === 'anthropic'
            ? 'ANTHROPIC_API_KEY'
            : 'OPENAI_API_KEY';
      throw new Error(
        `Provider "${explicitProvider}" selected, but ${envName} is not set.`,
      );
    }
    return {
      provider: explicitProvider,
      apiKey,
      model: explicitModel ?? DEFAULT_MODELS[explicitProvider],
    };
  }

  for (const candidate of ['gemini', 'anthropic', 'openai'] as const) {
    const apiKey = resolveKey(candidate);
    if (apiKey) {
      return {
        provider: candidate,
        apiKey,
        model: explicitModel ?? DEFAULT_MODELS[candidate],
      };
    }
  }

  throw new Error(
    'No AI provider API key found. Set GEMINI_API_KEY, ANTHROPIC_API_KEY, or OPENAI_API_KEY (or pass --dry-run).',
  );
}

export function buildTranslationPlanForLocale(params: {
  locale: string;
  namespaces: string[];
  enNamespaces: Record<string, LocaleTree>;
  arNamespaces: Record<string, LocaleTree>;
  existingTargetNamespaces: Record<string, LocaleTree>;
  glossary: GlossaryFile;
  metadata: ContextMetadataFile;
  hashStore: TranslationHashStore;
  force: boolean;
  maxBatchSize: number;
}): LocaleTranslationPlan {
  const {
    locale,
    namespaces,
    enNamespaces,
    arNamespaces,
    existingTargetNamespaces,
    glossary,
    metadata,
    hashStore,
    force,
    maxBatchSize,
  } = params;

  assertSafeTargetLocale(locale);

  const cldrPlurals = getCldrPluralCategories(locale);
  const rtl = isRtlLocale(locale);
  const languageName = resolveLanguageName(locale);
  const storedLocaleHashes = hashStore.locales[locale] ?? {};

  let totalLogicalKeys = 0;
  let keysToTranslate = 0;
  let keysSkippedUnchanged = 0;
  const batches: TranslationBatch[] = [];

  for (const ns of namespaces) {
    const enTree = enNamespaces[ns];
    if (!enTree) {
      continue;
    }
    const enFlat = flattenTree(enTree);
    const arFlat = arNamespaces[ns] ? flattenTree(arNamespaces[ns]) : {};
    const targetFlat = existingTargetNamespaces[ns]
      ? flattenTree(existingTargetNamespaces[ns])
      : {};

    const enGroups = groupPluralKeys(enFlat);
    const arGroups = groupPluralKeys(arFlat);
    const targetGroups = groupPluralKeys(targetFlat);

    // Group pending entries by top-level section within the namespace.
    const sectionMap = new Map<string, BatchEntry[]>();

    for (const [baseKey, enGroup] of enGroups) {
      totalLogicalKeys += 1;
      const fullBaseKey = `${ns}:${baseKey}`;
      const arGroup = arGroups.get(baseKey);
      const targetGroup = targetGroups.get(baseKey);

      const expectedLeafKeys = enGroup.plural
        ? cldrPlurals.map(cat => `${baseKey}_${cat}`)
        : [baseKey];

      const ctx = resolveKeyContext(metadata, fullBaseKey);
      const contextPayload =
        ctx.entry || ctx.maxLength !== undefined
          ? {
              description: ctx.entry?.description,
              screen: ctx.entry?.screen,
              uiElement: ctx.entry?.uiElement,
              maxLength: ctx.maxLength,
              recommendedMaxLength: ctx.recommendedMaxLength,
              doNotTranslate: ctx.entry?.doNotTranslate,
              scholarlySensitive: ctx.entry?.scholarlySensitive,
              example: ctx.entry?.example,
            }
          : undefined;

      const sourceHash = computeLogicalKeyHash(
        enGroup,
        arGroup,
        contextPayload,
      );

      // Check whether every required leaf key already exists and is non-empty.
      const hasAllRequiredLeaves =
        targetGroup !== undefined &&
        expectedLeafKeys.every(
          leaf =>
            typeof targetFlat[leaf] === 'string' &&
            targetFlat[leaf].trim() !== '',
        ) &&
        (!enGroup.plural ||
          Object.keys(targetGroup.variants).every(
            suffix => suffix !== '' && cldrPlurals.includes(suffix),
          ));

      const hashMatches = storedLocaleHashes[fullBaseKey] === sourceHash;

      if (!force && hasAllRequiredLeaves && hashMatches) {
        keysSkippedUnchanged += 1;
        continue;
      }

      keysToTranslate += 1;
      const section = baseKey.includes('.') ? baseKey.split('.')[0] : '_root';
      const list = sectionMap.get(section) ?? [];
      list.push({
        baseKey,
        fullBaseKey,
        plural: enGroup.plural,
        en: enGroup.variants,
        ar: arGroup?.variants ?? {},
        expectedLeafKeys,
        sourceHash,
        context: contextPayload,
      });
      sectionMap.set(section, list);
    }

    // Pack adjacent small sections within the same namespace up to maxBatchSize
    // while keeping each logical section intact whenever it fits.
    const packedGroups: Array<{sectionLabel: string; entries: BatchEntry[]}> =
      [];
    let currentSections: string[] = [];
    let currentEntries: BatchEntry[] = [];

    const flushCurrent = () => {
      if (currentEntries.length > 0) {
        packedGroups.push({
          sectionLabel: currentSections.join('+'),
          entries: currentEntries,
        });
        currentSections = [];
        currentEntries = [];
      }
    };

    for (const [section, entries] of sectionMap) {
      if (entries.length > maxBatchSize) {
        flushCurrent();
        for (let i = 0; i < entries.length; i += maxBatchSize) {
          packedGroups.push({
            sectionLabel: section,
            entries: entries.slice(i, i + maxBatchSize),
          });
        }
        continue;
      }

      if (currentEntries.length + entries.length > maxBatchSize) {
        flushCurrent();
      }
      currentSections.push(section);
      currentEntries.push(...entries);
    }
    flushCurrent();

    packedGroups.forEach((group, idx) => {
      const chunk = group.entries;
      const batchEnText = chunk.flatMap(e => Object.values(e.en)).join(' ');
      const batchArText = chunk.flatMap(e => Object.values(e.ar)).join(' ');
      const matchedGlossary = matchGlossaryTerms(
        glossary,
        batchEnText,
        batchArText,
      );

      const batch: TranslationBatch = {
        locale,
        namespace: ns,
        section: group.sectionLabel,
        batchIndex: idx + 1,
        entries: chunk,
        matchedGlossary,
        cldrPlurals,
        rtl,
        estimatedInputTokens: 0,
        estimatedOutputTokens: 0,
      };

      const prompt = buildBatchPrompt(batch, languageName);
      batch.estimatedInputTokens = estimateTokens(
        `${prompt.system}\n${prompt.user}`,
      );
      const enChars = chunk.reduce(
        (sum, e) =>
          sum +
          Object.values(e.en).reduce((s, v) => s + v.length, 0) *
            (e.plural ? Math.max(1, cldrPlurals.length / 2) : 1),
        0,
      );
      const leafKeyChars = chunk.reduce(
        (sum, e) =>
          sum +
          e.expectedLeafKeys.join('').length +
          e.expectedLeafKeys.length * 8,
        0,
      );
      batch.estimatedOutputTokens = Math.max(
        32,
        Math.ceil((enChars * 1.45 + leafKeyChars) / 3.4),
      );

      batches.push(batch);
    });
  }

  const estimatedInputTokens = batches.reduce(
    (sum, b) => sum + b.estimatedInputTokens,
    0,
  );
  const estimatedOutputTokens = batches.reduce(
    (sum, b) => sum + b.estimatedOutputTokens,
    0,
  );

  return {
    locale,
    languageName,
    rtl,
    cldrPlurals,
    totalLogicalKeys,
    keysToTranslate,
    keysSkippedUnchanged,
    batches,
    estimatedInputTokens,
    estimatedOutputTokens,
    estimatedCostUsd: estimateBatchCostUsd(
      estimatedInputTokens,
      estimatedOutputTokens,
    ),
  };
}

export function buildBatchPrompt(
  batch: TranslationBatch,
  languageName: string,
): ModelPrompt {
  const primary = batch.locale.toLowerCase().split(/[-_]/)[0];
  const styleGuide =
    LOCALE_STYLE_GUIDES[batch.locale.toLowerCase()] ??
    LOCALE_STYLE_GUIDES[primary] ??
    `Natural, respectful modern ${languageName} mobile UI copy following authentic local Islamic terminology where established.`;

  const glossaryPayload = batch.matchedGlossary.map(term => {
    const targetEntry =
      term.translations[batch.locale] ?? term.translations[primary];
    const forbidden = [
      ...(term.forbiddenTerms?.['*'] ?? []),
      ...(term.forbiddenTerms?.[batch.locale] ?? []),
      ...(primary !== batch.locale
        ? (term.forbiddenTerms?.[primary] ?? [])
        : []),
    ].map(r => `${r.pattern} (${r.reason})`);
    return {
      en: term.en,
      ar: term.ar.term,
      target: targetEntry?.term,
      plural: targetEntry?.plural,
      policy: term.policy,
      notes: targetEntry?.notes ?? term.translatorNotes,
      ...(forbidden.length > 0 ? {FORBIDDEN: forbidden} : {}),
    };
  });

  const system = [
    `You are an expert Islamic mobile UX localization specialist translating the Bayaan Quran app UI into ${languageName} (${batch.locale}).`,
    `Style & Register: ${styleGuide}`,
    `Direction: ${batch.rtl ? 'RTL (Right-to-Left)' : 'LTR (Left-to-Right)'}.`,
    `Required CLDR Plural Categories for "${
      batch.locale
    }" (Node Intl.PluralRules): [${batch.cldrPlurals.join(', ')}].`,
    '',
    'HARD INVARIANTS (failures will be automatically rejected by CI QA):',
    '1. Return ONLY a valid flat JSON object mapping each exact key in `expectedLeafKeys` to its translated string. No markdown fences, no commentary.',
    '2. Every `expectedLeafKeys` entry MUST be present and non-empty. Do NOT invent extra keys or omit any required CLDR plural suffix.',
    '3. Preserve ALL i18next placeholders (`{{var}}`) verbatim — exact variable names and double curly braces.',
    '4. Preserve ALL rich-text tags (e.g. `<brand>{{appName}}</brand>`) verbatim and balanced.',
    '5. Strictly obey every glossary entry and NEVER output any term listed under FORBIDDEN.',
    '6. Strictly obey every `maxLength` character limit on compact UI chrome (tabs, sort chips, theme picker, action buttons).',
    '7. Use BOTH the English (`en`) and human-crafted gold-standard Arabic (`ar`) references to resolve Islamic nuance and short-word ambiguity.',
    batch.rtl
      ? '8. RTL BiDi safety: NEVER emit deprecated BiDi controls (U+202A–U+202E). Keep parentheses/brackets balanced and use Unicode isolates (U+2068/U+2069) only in balanced pairs if needed.'
      : '8. Keep strings natural, concise, and free of placeholder/punctuation corruption.',
  ].join('\n');

  const userPayload = {
    targetLocale: batch.locale,
    languageName,
    namespace: batch.namespace,
    section: batch.section,
    cldrPlurals: batch.cldrPlurals,
    glossary: glossaryPayload,
    entries: batch.entries.map(e => ({
      baseKey: e.baseKey,
      plural: e.plural,
      expectedLeafKeys: e.expectedLeafKeys,
      en: e.en,
      ar: e.ar,
      ...(e.context ? {context: e.context} : {}),
    })),
  };

  return {
    system,
    user: JSON.stringify(userPayload, null, 2),
  };
}

export function buildRepairPrompt(
  batch: TranslationBatch,
  languageName: string,
  previousOutput: Record<string, string>,
  issues: QaIssue[],
): ModelPrompt {
  const basePrompt = buildBatchPrompt(batch, languageName);
  const repairUser = JSON.stringify(
    {
      instruction:
        'Fix EVERY QA error below and return the complete corrected flat JSON object for all expectedLeafKeys in this batch (JSON only, no markdown fences).',
      qaErrors: issues.map(i => ({
        key: i.key,
        code: i.code,
        message: i.message,
      })),
      previousOutput,
      originalBatch: JSON.parse(basePrompt.user),
    },
    null,
    2,
  );
  return {
    system: basePrompt.system,
    user: repairUser,
  };
}

export function parseModelJsonResponse(raw: string): Record<string, string> {
  const trimmed = raw.trim();
  const unfenced = trimmed
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/i, '')
    .trim();

  const firstBrace = unfenced.indexOf('{');
  const lastBrace = unfenced.lastIndexOf('}');
  if (firstBrace === -1 || lastBrace === -1 || lastBrace < firstBrace) {
    throw new Error(
      `Model response did not contain a JSON object: ${trimmed.slice(0, 160)}`,
    );
  }

  const parsed = JSON.parse(unfenced.slice(firstBrace, lastBrace + 1));
  if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) {
    throw new Error('Parsed model response must be a flat JSON object.');
  }

  const result: Record<string, string> = {};
  for (const [k, v] of Object.entries(parsed as Record<string, unknown>)) {
    if (typeof v === 'string') {
      result[k] = v;
    }
  }
  return result;
}

export async function callAiProvider(
  prompt: ModelPrompt,
  config: ProviderConfig,
): Promise<string> {
  if (config.provider === 'gemini') {
    const url = `https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(
      config.model,
    )}:generateContent?key=${encodeURIComponent(config.apiKey)}`;
    const response = await fetch(url, {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({
        systemInstruction: {parts: [{text: prompt.system}]},
        contents: [{role: 'user', parts: [{text: prompt.user}]}],
        generationConfig: {
          temperature: 0.2,
          responseMimeType: 'application/json',
        },
      }),
    });
    if (!response.ok) {
      throw new Error(
        `Gemini API error (${response.status}): ${await response.text()}`,
      );
    }
    const json = (await response.json()) as {
      candidates?: Array<{content?: {parts?: Array<{text?: string}>}}>;
    };
    const text = json.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!text) {
      throw new Error('Gemini API returned empty content.');
    }
    return text;
  }

  if (config.provider === 'anthropic') {
    const response = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'x-api-key': config.apiKey,
        'anthropic-version': '2023-06-01',
      },
      body: JSON.stringify({
        model: config.model,
        max_tokens: 8192,
        temperature: 0.2,
        system: prompt.system,
        messages: [{role: 'user', content: prompt.user}],
      }),
    });
    if (!response.ok) {
      throw new Error(
        `Anthropic API error (${response.status}): ${await response.text()}`,
      );
    }
    const json = (await response.json()) as {
      content?: Array<{type?: string; text?: string}>;
    };
    const text = json.content?.find(c => c.type === 'text')?.text;
    if (!text) {
      throw new Error('Anthropic API returned empty content.');
    }
    return text;
  }

  // OpenAI
  const response = await fetch('https://api.openai.com/v1/chat/completions', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${config.apiKey}`,
    },
    body: JSON.stringify({
      model: config.model,
      temperature: 0.2,
      response_format: {type: 'json_object'},
      messages: [
        {role: 'system', content: prompt.system},
        {role: 'user', content: prompt.user},
      ],
    }),
  });
  if (!response.ok) {
    throw new Error(
      `OpenAI API error (${response.status}): ${await response.text()}`,
    );
  }
  const json = (await response.json()) as {
    choices?: Array<{message?: {content?: string}}>;
  };
  const text = json.choices?.[0]?.message?.content;
  if (!text) {
    throw new Error('OpenAI API returned empty content.');
  }
  return text;
}

export function validateBatchOutput(params: {
  batch: TranslationBatch;
  candidateFlat: Record<string, string>;
  glossary: GlossaryFile;
  metadata: ContextMetadataFile;
}): QaIssue[] {
  const {batch, candidateFlat, glossary, metadata} = params;
  const enSubsetFlat: Record<string, string> = {};
  for (const entry of batch.entries) {
    for (const [suffix, val] of Object.entries(entry.en)) {
      const leafKey = suffix ? `${entry.baseKey}_${suffix}` : entry.baseKey;
      enSubsetFlat[leafKey] = val;
    }
  }

  const report = validateLocaleNamespaces({
    locale: batch.locale,
    enNamespaces: {[batch.namespace]: unflattenTree(enSubsetFlat)},
    targetNamespaces: {[batch.namespace]: unflattenTree(candidateFlat)},
    glossary,
    metadata,
    allowPartial: false,
  });

  return report.errors;
}

function orderTargetFlatToMatchSource(
  enFlat: Record<string, string>,
  mergedTargetFlat: Record<string, string>,
  cldrPlurals: string[],
): Record<string, string> {
  const ordered: Record<string, string> = {};
  const enGroups = groupPluralKeys(enFlat);

  for (const [base, enGroup] of enGroups) {
    if (enGroup.plural) {
      for (const cat of cldrPlurals) {
        const leaf = `${base}_${cat}`;
        if (leaf in mergedTargetFlat) {
          ordered[leaf] = mergedTargetFlat[leaf];
        }
      }
    } else if (base in mergedTargetFlat) {
      ordered[base] = mergedTargetFlat[base];
    }
  }

  return ordered;
}

export interface TranslateRunResult {
  dryRun: boolean;
  syncHashes: boolean;
  plans: LocaleTranslationPlan[];
  translatedKeys: Record<string, number>;
  retriedBatches: number;
  failedBatches: Array<{
    locale: string;
    namespace: string;
    section: string;
    errors: QaIssue[];
  }>;
}

export async function runTranslate(
  options: TranslateRunOptions,
): Promise<TranslateRunResult> {
  const rootDir = options.rootDir ?? getRepoRoot();
  const localesDir = path.join(rootDir, 'i18n/locales');
  const sourceDir = path.join(localesDir, SOURCE_LOCALE);
  const allNamespaces = discoverNamespaces(sourceDir);
  const selectedNamespaces =
    options.namespaces && options.namespaces.length > 0
      ? options.namespaces.filter(ns => allNamespaces.includes(ns))
      : allNamespaces;

  const glossary = loadGlossary(rootDir);
  const metadata = loadContextMetadata(rootDir);
  const enRead = readLocaleNamespaces(
    localesDir,
    SOURCE_LOCALE,
    selectedNamespaces,
  );
  const arRead = readLocaleNamespaces(
    localesDir,
    REFERENCE_LOCALE,
    selectedNamespaces,
  );

  const hashStorePath =
    options.hashStorePath ??
    path.join(rootDir, 'i18n/.translation-hashes.json');
  const hashStore = loadHashStore(hashStorePath);
  const maxBatchSize = options.maxBatchSize ?? DEFAULT_MAX_BATCH_SIZE;
  const maxRetries = options.maxRetries ?? DEFAULT_MAX_RETRIES;

  // Validate all requested target locales up-front (refuses en / ar / invalid paths).
  for (const locale of options.locales) {
    assertSafeTargetLocale(locale);
  }

  if (options.syncHashes) {
    for (const locale of options.locales) {
      const existing = readLocaleNamespaces(
        localesDir,
        locale,
        selectedNamespaces,
      );
      hashStore.locales[locale] = hashStore.locales[locale] ?? {};
      const cldrPlurals = getCldrPluralCategories(locale);

      for (const ns of selectedNamespaces) {
        const enTree = enRead.trees[ns];
        const targetTree = existing.trees[ns];
        if (!enTree || !targetTree) {
          continue;
        }
        const enGroups = groupPluralKeys(flattenTree(enTree));
        const arGroups = arRead.trees[ns]
          ? groupPluralKeys(flattenTree(arRead.trees[ns]))
          : new Map<string, PluralGroup>();
        const targetFlat = flattenTree(targetTree);

        for (const [baseKey, enGroup] of enGroups) {
          const expectedLeaves = enGroup.plural
            ? cldrPlurals.map(c => `${baseKey}_${c}`)
            : [baseKey];
          const complete = expectedLeaves.every(
            leaf =>
              typeof targetFlat[leaf] === 'string' &&
              targetFlat[leaf].trim() !== '',
          );
          if (!complete) {
            continue;
          }
          const fullBaseKey = `${ns}:${baseKey}`;
          const ctx = resolveKeyContext(metadata, fullBaseKey);
          const ctxPayload =
            ctx.entry || ctx.maxLength !== undefined
              ? {
                  description: ctx.entry?.description,
                  screen: ctx.entry?.screen,
                  uiElement: ctx.entry?.uiElement,
                  maxLength: ctx.maxLength,
                  recommendedMaxLength: ctx.recommendedMaxLength,
                  doNotTranslate: ctx.entry?.doNotTranslate,
                  scholarlySensitive: ctx.entry?.scholarlySensitive,
                  example: ctx.entry?.example,
                }
              : undefined;
          hashStore.locales[locale][fullBaseKey] = computeLogicalKeyHash(
            enGroup,
            arGroups.get(baseKey),
            ctxPayload,
          );
        }
      }
    }
    if (!options.dryRun) {
      saveHashStore(hashStorePath, hashStore, rootDir);
    }
    return {
      dryRun: Boolean(options.dryRun),
      syncHashes: true,
      plans: [],
      translatedKeys: {},
      retriedBatches: 0,
      failedBatches: [],
    };
  }

  const plans: LocaleTranslationPlan[] = [];
  for (const locale of options.locales) {
    const existing = readLocaleNamespaces(
      localesDir,
      locale,
      selectedNamespaces,
    );
    const plan = buildTranslationPlanForLocale({
      locale,
      namespaces: selectedNamespaces,
      enNamespaces: enRead.trees,
      arNamespaces: arRead.trees,
      existingTargetNamespaces: existing.trees,
      glossary,
      metadata,
      hashStore,
      force: Boolean(options.force),
      maxBatchSize,
    });
    plans.push(plan);
  }

  if (options.dryRun) {
    return {
      dryRun: true,
      syncHashes: false,
      plans,
      translatedKeys: {},
      retriedBatches: 0,
      failedBatches: [],
    };
  }

  const providerConfig = detectProvider(
    options.provider,
    options.model,
    options.env,
  );
  const caller = options.callModel ?? callAiProvider;

  const translatedKeys: Record<string, number> = {};
  let retriedBatches = 0;
  const failedBatches: TranslateRunResult['failedBatches'] = [];

  for (const plan of plans) {
    translatedKeys[plan.locale] = 0;
    if (plan.batches.length === 0) {
      continue;
    }

    const existing = readLocaleNamespaces(
      localesDir,
      plan.locale,
      selectedNamespaces,
    );
    const workingFlats: Record<string, Record<string, string>> = {};
    for (const ns of selectedNamespaces) {
      workingFlats[ns] = existing.trees[ns]
        ? flattenTree(existing.trees[ns])
        : {};
    }
    hashStore.locales[plan.locale] = hashStore.locales[plan.locale] ?? {};

    const dirtyNamespaces = new Set<string>();

    for (const batch of plan.batches) {
      let prompt = buildBatchPrompt(batch, plan.languageName);
      let candidateFlat: Record<string, string> = {};
      let qaErrors: QaIssue[] = [];

      for (let attempt = 0; attempt <= maxRetries; attempt++) {
        if (attempt > 0) {
          retriedBatches += 1;
          prompt = buildRepairPrompt(
            batch,
            plan.languageName,
            candidateFlat,
            qaErrors,
          );
        }

        const rawResponse = await caller(prompt, providerConfig);
        candidateFlat = parseModelJsonResponse(rawResponse);
        qaErrors = validateBatchOutput({
          batch,
          candidateFlat,
          glossary,
          metadata,
        });

        if (qaErrors.length === 0) {
          break;
        }
      }

      if (qaErrors.length > 0) {
        failedBatches.push({
          locale: batch.locale,
          namespace: batch.namespace,
          section: batch.section,
          errors: qaErrors,
        });
        continue;
      }

      // Merge validated batch results into working flat map & record hashes.
      const nsFlat = workingFlats[batch.namespace];
      for (const entry of batch.entries) {
        // Remove any stale extraneous plural suffixes for this base key first.
        for (const existingKey of Object.keys(nsFlat)) {
          if (
            entry.plural &&
            existingKey.startsWith(`${entry.baseKey}_`) &&
            !entry.expectedLeafKeys.includes(existingKey)
          ) {
            delete nsFlat[existingKey];
          }
        }
        for (const leafKey of entry.expectedLeafKeys) {
          nsFlat[leafKey] = candidateFlat[leafKey];
        }
        hashStore.locales[plan.locale][entry.fullBaseKey] = entry.sourceHash;
        translatedKeys[plan.locale] += 1;
      }
      dirtyNamespaces.add(batch.namespace);
    }

    // Write updated namespace files cleanly, verifying sacred-path guard on every write.
    for (const ns of dirtyNamespaces) {
      const enFlat = flattenTree(enRead.trees[ns]);
      const orderedFlat = orderTargetFlatToMatchSource(
        enFlat,
        workingFlats[ns],
        plan.cldrPlurals,
      );
      const outTree = unflattenTree(orderedFlat);
      const outPath = path.join(localesDir, plan.locale, `${ns}.json`);
      assertSafeWritePath(outPath, rootDir);
      fs.mkdirSync(path.dirname(outPath), {recursive: true});
      fs.writeFileSync(
        outPath,
        `${JSON.stringify(outTree, null, 2)}\n`,
        'utf8',
      );
    }
  }

  saveHashStore(hashStorePath, hashStore, rootDir);

  return {
    dryRun: false,
    syncHashes: false,
    plans,
    translatedKeys,
    retriedBatches,
    failedBatches,
  };
}

function parseCliArgs(argv: string[]): {
  locales: string[];
  namespaces?: string[];
  provider?: AiProvider;
  model?: string;
  dryRun: boolean;
  force: boolean;
  syncHashes: boolean;
  maxBatchSize?: number;
  maxRetries?: number;
  json: boolean;
  help: boolean;
} {
  let locales: string[] = [];
  let namespaces: string[] | undefined;
  let provider: AiProvider | undefined;
  let model: string | undefined;
  let dryRun = false;
  let force = false;
  let syncHashes = false;
  let maxBatchSize: number | undefined;
  let maxRetries: number | undefined;
  let json = false;
  let help = false;

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') {
      help = true;
    } else if (arg === '--dry-run') {
      dryRun = true;
    } else if (arg === '--force') {
      force = true;
    } else if (arg === '--sync-hashes') {
      syncHashes = true;
    } else if (arg === '--json') {
      json = true;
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
    } else if (arg === '--ns' || arg === '--namespaces') {
      const next = argv[++i];
      if (next) {
        namespaces = next
          .split(',')
          .map(s => s.trim())
          .filter(Boolean);
      }
    } else if (arg === '--provider') {
      const next = argv[++i] as AiProvider | undefined;
      if (next === 'gemini' || next === 'anthropic' || next === 'openai') {
        provider = next;
      } else {
        throw new Error(
          `Unsupported provider "${String(
            next,
          )}". Expected: gemini, anthropic, or openai.`,
        );
      }
    } else if (arg === '--model') {
      model = argv[++i];
    } else if (arg === '--batch-size') {
      const n = Number(argv[++i]);
      if (Number.isInteger(n) && n > 0) {
        maxBatchSize = n;
      }
    } else if (arg === '--max-retries') {
      const n = Number(argv[++i]);
      if (Number.isInteger(n) && n >= 0) {
        maxRetries = n;
      }
    }
  }

  return {
    locales,
    namespaces,
    provider,
    model,
    dryRun,
    force,
    syncHashes,
    maxBatchSize,
    maxRetries,
    json,
    help,
  };
}

function printPlanSummary(result: TranslateRunResult): void {
  if (result.syncHashes) {
    console.log(
      `[i18n:translate] Synced source key hashes (${
        result.dryRun
          ? 'dry-run, not written'
          : 'saved to i18n/.translation-hashes.json'
      }).`,
    );
    return;
  }

  console.log(
    `[i18n:translate] Mode: ${
      result.dryRun ? 'DRY-RUN (no API calls, no file writes)' : 'LIVE'
    }`,
  );

  let grandBatches = 0;
  let grandKeys = 0;
  let grandIn = 0;
  let grandOut = 0;

  for (const plan of result.plans) {
    grandBatches += plan.batches.length;
    grandKeys += plan.keysToTranslate;
    grandIn += plan.estimatedInputTokens;
    grandOut += plan.estimatedOutputTokens;

    console.log(
      `\nLocale: ${plan.locale} (${plan.languageName}) | ${
        plan.rtl ? 'RTL' : 'LTR'
      } | CLDR plurals: [${plan.cldrPlurals.join(', ')}]`,
    );
    console.log(
      `  Keys: ${plan.keysToTranslate} to translate, ${plan.keysSkippedUnchanged} unchanged/cached (of ${plan.totalLogicalKeys} logical keys)`,
    );
    console.log(
      `  Batches: ${
        plan.batches.length
      } | Est. tokens: ~${plan.estimatedInputTokens.toLocaleString()} in / ~${plan.estimatedOutputTokens.toLocaleString()} out`,
    );
    console.log(
      `  Est. API cost: Gemini $${plan.estimatedCostUsd.gemini.toFixed(
        4,
      )} | OpenAI $${plan.estimatedCostUsd.openai.toFixed(
        4,
      )} | Anthropic $${plan.estimatedCostUsd.anthropic.toFixed(4)}`,
    );

    if (!result.dryRun) {
      console.log(
        `  Translated: ${
          result.translatedKeys[plan.locale] ?? 0
        } logical key(s)`,
      );
    }
  }

  const grandCost = estimateBatchCostUsd(grandIn, grandOut);
  console.log(
    `\n[i18n:translate] Total: ${
      result.plans.length
    } locale(s), ${grandKeys} key(s), ${grandBatches} batch(es), ~${grandIn.toLocaleString()} in / ~${grandOut.toLocaleString()} out tokens`,
  );
  console.log(
    `[i18n:translate] Total est. cost: Gemini $${grandCost.gemini.toFixed(
      4,
    )} | OpenAI $${grandCost.openai.toFixed(
      4,
    )} | Anthropic $${grandCost.anthropic.toFixed(4)}`,
  );

  if (!result.dryRun && result.retriedBatches > 0) {
    console.log(
      `[i18n:translate] Self-healing QA retries performed: ${result.retriedBatches}`,
    );
  }

  if (result.failedBatches.length > 0) {
    console.error(
      `\n[i18n:translate] ${result.failedBatches.length} batch(es) still failed QA after retries:`,
    );
    for (const fail of result.failedBatches) {
      console.error(
        `  - ${fail.locale} ${fail.namespace}:${fail.section} (${fail.errors.length} error(s))`,
      );
      for (const err of fail.errors.slice(0, 5)) {
        console.error(`      [${err.code}] ${err.key}: ${err.message}`);
      }
    }
  }
}

async function main(): Promise<void> {
  const args = parseCliArgs(process.argv.slice(2));
  if (args.help || args.locales.length === 0) {
    console.log(
      [
        'Usage: npx tsx scripts/i18n/translate.ts --lang <codes> [options]',
        '',
        'Required:',
        '  --lang id,ur,tr,fr,bn,ms  Comma-separated target BCP-47 locale(s) (never en or ar)',
        '',
        'Options:',
        '  --dry-run                 Print batch plan and token/cost estimate without API calls',
        '  --provider <name>         gemini | anthropic | openai (auto-detected from API key env)',
        '  --model <id>              Override default provider model',
        '  --namespaces a,b          Restrict translation to specific namespaces',
        '  --force                   Re-translate all keys even if source hashes are unchanged',
        '  --sync-hashes             Record current source hashes for complete locales without API calls',
        '  --batch-size <n>          Max logical keys per section batch (default: 40)',
        '  --max-retries <n>         QA self-healing retries per batch (default: 2)',
        '  --json                    Print JSON output (with --dry-run)',
        '  -h, --help                Show this help message',
      ].join('\n'),
    );
    if (!args.help) {
      process.exit(1);
    }
    return;
  }

  const result = await runTranslate({
    locales: args.locales,
    namespaces: args.namespaces,
    provider: args.provider,
    model: args.model,
    dryRun: args.dryRun,
    force: args.force,
    syncHashes: args.syncHashes,
    maxBatchSize: args.maxBatchSize,
    maxRetries: args.maxRetries,
  });

  if (args.json) {
    console.log(JSON.stringify(result, null, 2));
  } else {
    printPlanSummary(result);
  }

  if (result.failedBatches.length > 0) {
    process.exit(1);
  }
}

if (require.main === module) {
  main().catch(error => {
    console.error(
      `[i18n:translate] Error: ${
        error instanceof Error ? error.message : String(error)
      }`,
    );
    process.exit(1);
  });
}
