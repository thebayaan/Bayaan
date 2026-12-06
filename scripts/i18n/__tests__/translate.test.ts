// @ai-generated
import fs from 'fs';
import os from 'os';
import path from 'path';
import {getRepoRoot, loadGlossary, loadContextMetadata} from '../lib';
import {runQaCheck} from '../qa-check';
import {
  assertSafeTargetLocale,
  assertSafeWritePath,
  buildBatchPrompt,
  detectProvider,
  loadHashStore,
  parseModelJsonResponse,
  runTranslate,
} from '../translate';

function createTempWorkspace(): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'bayaan-l10n-test-'));
  const repoRoot = getRepoRoot();

  // Copy real glossary & a scoped metadata subset matching the miniature locale tree.
  fs.mkdirSync(path.join(dir, 'i18n/glossary'), {recursive: true});
  fs.copyFileSync(
    path.join(repoRoot, 'i18n/glossary/bayaan-glossary.json'),
    path.join(dir, 'i18n/glossary/bayaan-glossary.json'),
  );

  const realMeta = loadContextMetadata(repoRoot);
  const miniMeta = {
    schemaVersion: 1,
    description: 'Temp test metadata',
    compactBudgets: realMeta.compactBudgets,
    keys: {
      'common:tabs.home': realMeta.keys['common:tabs.home'],
      'common:terms.ayah': realMeta.keys['common:terms.ayah'],
      'home:sort.revelation': realMeta.keys['home:sort.revelation'],
      'settings:whatsNew.title': realMeta.keys['settings:whatsNew.title'],
    },
  };
  fs.mkdirSync(path.join(dir, 'i18n/context'), {recursive: true});
  fs.writeFileSync(
    path.join(dir, 'i18n/context/metadata.json'),
    JSON.stringify(miniMeta, null, 2),
  );

  // Miniature dual-source (en + ar) locale trees.
  const enCommon = {
    tabs: {home: 'Home'},
    terms: {ayah: 'Ayah', hizb: 'Hizb'},
    counts: {
      ayahs_one: '{{count}} ayah',
      ayahs_other: '{{count}} ayahs',
    },
  };
  const arCommon = {
    tabs: {home: 'الرئيسية'},
    terms: {ayah: 'آية', hizb: 'حزب'},
    counts: {
      ayahs_zero: 'لا توجد آيات',
      ayahs_one: 'آية واحدة',
      ayahs_two: 'آيتان',
      ayahs_few: '{{count}} آيات',
      ayahs_many: '{{count}} آية',
      ayahs_other: '{{count}} آية',
    },
  };
  const enHome = {sort: {revelation: 'Rev'}};
  const arHome = {sort: {revelation: 'النزول'}};
  const enSettings = {
    whatsNew: {title: "What's new in <brand>{{appName}}</brand>"},
  };
  const arSettings = {
    whatsNew: {title: 'ما الجديد في <brand>{{appName}}</brand>'},
  };

  for (const [locale, files] of [
    ['en', {common: enCommon, home: enHome, settings: enSettings}],
    ['ar', {common: arCommon, home: arHome, settings: arSettings}],
  ] as const) {
    const locDir = path.join(dir, 'i18n/locales', locale);
    fs.mkdirSync(locDir, {recursive: true});
    for (const [ns, data] of Object.entries(files)) {
      fs.writeFileSync(
        path.join(locDir, `${ns}.json`),
        `${JSON.stringify(data, null, 2)}\n`,
      );
    }
  }

  return dir;
}

describe('translate.ts — sacred-path & locale safety guards', () => {
  it('refuses translating source (en), gold-standard Arabic (ar), or invalid locale tags', () => {
    expect(() => assertSafeTargetLocale('en')).toThrow(/source locale/i);
    expect(() => assertSafeTargetLocale('ar')).toThrow(/gold standard/i);
    expect(() => assertSafeTargetLocale('ar-SA')).toThrow(/gold standard/i);
    expect(() => assertSafeTargetLocale('../data')).toThrow(
      /Invalid target locale/i,
    );
    expect(() => assertSafeTargetLocale('id')).not.toThrow();
    expect(() => assertSafeTargetLocale('zh-Hans')).not.toThrow();
  });

  it('refuses writing to sacred paths or outside repository root', () => {
    const root = '/repo';
    expect(() => assertSafeWritePath('/repo/data/adhkar.json', root)).toThrow(
      /sacred path/i,
    );
    expect(() =>
      assertSafeWritePath('/repo/assets/data/irab-v2.db', root),
    ).toThrow(/sacred path/i);
    expect(() =>
      assertSafeWritePath('/repo/i18n/locales/ar/common.json', root),
    ).toThrow(/sacred path/i);
    expect(() => assertSafeWritePath('/etc/passwd', root)).toThrow(
      /outside repository root/i,
    );
    expect(() =>
      assertSafeWritePath('/repo/i18n/locales/id/common.json', root),
    ).not.toThrow();
  });
});

describe('translate.ts — provider detection and JSON response parsing', () => {
  it('auto-detects Gemini, Anthropic, and OpenAI keys and supports explicit override', () => {
    expect(
      detectProvider(undefined, undefined, {GEMINI_API_KEY: 'g-key'}),
    ).toEqual({
      provider: 'gemini',
      apiKey: 'g-key',
      model: 'gemini-2.5-pro',
    });
    expect(
      detectProvider('anthropic', 'claude-sonnet-4-20250514', {
        GEMINI_API_KEY: 'g-key',
        ANTHROPIC_API_KEY: 'a-key',
      }),
    ).toEqual({
      provider: 'anthropic',
      apiKey: 'a-key',
      model: 'claude-sonnet-4-20250514',
    });
    expect(
      detectProvider(undefined, undefined, {OPENAI_API_KEY: 'o-key'}),
    ).toEqual({
      provider: 'openai',
      apiKey: 'o-key',
      model: 'gpt-4.1',
    });
    expect(() => detectProvider(undefined, undefined, {})).toThrow(
      /No AI provider API key/i,
    );
  });

  it('strips accidental markdown fences when parsing model JSON responses', () => {
    expect(
      parseModelJsonResponse('```json\n{"tabs.home": "Beranda"}\n```'),
    ).toEqual({'tabs.home': 'Beranda'});
  });
});

describe('translate.ts — dry-run planning on real Bayaan locales', () => {
  it('skips all cached keys on incremental dry-run when i18n/.translation-hashes.json is synced', async () => {
    const result = await runTranslate({
      locales: ['id', 'ur', 'tr', 'fr', 'bn', 'ms', 'ru', 'fa'],
      dryRun: true,
      env: {},
    });
    expect(result.dryRun).toBe(true);
    for (const plan of result.plans) {
      expect(plan.totalLogicalKeys).toBe(1741);
      expect(plan.keysToTranslate).toBe(0);
    }
  });

  it('builds complete dual-source plans for all 6 Wave 1 locales plus arbitrary Wave 2/3 locales without API keys', async () => {
    const result = await runTranslate({
      locales: ['id', 'ur', 'tr', 'fr', 'bn', 'ms', 'ru', 'fa'],
      dryRun: true,
      force: true,
      env: {},
    });

    expect(result.dryRun).toBe(true);
    expect(result.plans).toHaveLength(8);

    const byLocale = Object.fromEntries(result.plans.map(p => [p.locale, p]));
    expect(byLocale.id.cldrPlurals).toEqual(['other']);
    expect(byLocale.ms.cldrPlurals).toEqual(['other']);
    expect(byLocale.ur.rtl).toBe(true);
    expect(byLocale.fa.rtl).toBe(true);
    expect(byLocale.id.rtl).toBe(false);
    expect(byLocale.fr.cldrPlurals).toEqual(
      expect.arrayContaining(['one', 'many', 'other']),
    );
    expect(byLocale.ru.cldrPlurals).toEqual(
      expect.arrayContaining(['one', 'few', 'many', 'other']),
    );

    for (const plan of result.plans) {
      expect(plan.totalLogicalKeys).toBe(1741);
      expect(plan.keysToTranslate).toBe(1741);
      expect(plan.batches.length).toBeGreaterThan(10);
      expect(plan.estimatedInputTokens).toBeGreaterThan(10_000);
      expect(plan.estimatedCostUsd.gemini).toBeGreaterThan(0);
    }

    // Verify dual-source (en + ar) + glossary FORBIDDEN rules + Rev context are injected into prompts.
    const idHomeBatch = byLocale.id.batches.find(
      b =>
        b.namespace === 'home' &&
        b.entries.some(e => e.baseKey === 'sort.revelation'),
    );
    expect(idHomeBatch).toBeDefined();
    if (!idHomeBatch) {
      throw new Error('Expected home batch containing sort.revelation');
    }
    const homePrompt = buildBatchPrompt(idHomeBatch, 'Indonesian');
    expect(homePrompt.user).toContain('"sort.revelation"');
    expect(homePrompt.user).toContain('النزول');
    expect(homePrompt.user).toContain('"maxLength": 8');

    const idCommonBatch = byLocale.id.batches.find(
      b =>
        b.namespace === 'common' &&
        b.entries.some(e => e.baseKey === 'terms.ayah'),
    );
    expect(idCommonBatch).toBeDefined();
    if (!idCommonBatch) {
      throw new Error('Expected common batch containing terms.ayah');
    }
    const commonPrompt = buildBatchPrompt(idCommonBatch, 'Indonesian');
    expect(commonPrompt.user).toContain('FORBIDDEN');
    expect(commonPrompt.user).toContain("means 'Father'");
    expect(loadGlossary().terms.length).toBeGreaterThanOrEqual(25);
  });
});

describe('translate.ts — incremental hash diffing & QA self-healing retry loop', () => {
  let tmpDir: string;

  beforeEach(() => {
    tmpDir = createTempWorkspace();
  });

  afterEach(() => {
    fs.rmSync(tmpDir, {recursive: true, force: true});
  });

  it('self-heals glossary traps, bad plurals, and broken rich tags via QA retries, then skips unchanged keys incrementally', async () => {
    let callCount = 0;

    const mockCaller = async (prompt: {system: string; user: string}) => {
      callCount += 1;
      const payload = JSON.parse(prompt.user);
      const isRepair = Boolean(payload.qaErrors);
      const batch = isRepair ? payload.originalBatch : payload;
      const ns: string = batch.namespace;

      if (ns === 'common') {
        if (!isRepair) {
          // Intentionally violate 2 rules: "Ayah" trap in id + extraneous _one plural suffix!
          return JSON.stringify({
            'tabs.home': 'Beranda',
            'terms.ayah': 'Ayah',
            'terms.hizb': 'Partai',
            'counts.ayahs_one': '{{count}} ayat',
            'counts.ayahs_other': '{{count}} ayat',
          });
        }
        // Verify repair prompt receives exact QA error diagnostics.
        const errCodes = payload.qaErrors.map((e: {code: string}) => e.code);
        expect(errCodes).toContain('glossary-trap');
        expect(errCodes).toContain('extra-plural-category');
        return JSON.stringify({
          'tabs.home': 'Beranda',
          'terms.ayah': 'Ayat',
          'terms.hizb': 'Hizb',
          'counts.ayahs_other': '{{count}} ayat',
        });
      }

      if (ns === 'home') {
        return JSON.stringify({'sort.revelation': 'Nuzul'});
      }

      if (ns === 'settings') {
        if (!isRepair) {
          // Intentionally drop </brand> closing tag on first attempt.
          return JSON.stringify({
            'whatsNew.title': 'Yang baru di <brand>{{appName}}',
          });
        }
        return JSON.stringify({
          'whatsNew.title': 'Yang baru di <brand>{{appName}}</brand>',
        });
      }

      return '{}';
    };

    const firstRun = await runTranslate({
      rootDir: tmpDir,
      locales: ['id'],
      provider: 'gemini',
      env: {GEMINI_API_KEY: 'test-key'},
      callModel: mockCaller,
    });

    expect(firstRun.failedBatches).toEqual([]);
    expect(firstRun.retriedBatches).toBe(2);
    expect(firstRun.translatedKeys.id).toBe(6);

    // Full QA gate on generated temp workspace must pass cleanly.
    const qaSummary = runQaCheck({rootDir: tmpDir, locales: ['id']});
    expect(qaSummary.passed).toBe(true);
    expect(qaSummary.totalErrors).toBe(0);

    // Hash store must persist all 6 logical keys.
    const hashPath = path.join(tmpDir, 'i18n/.translation-hashes.json');
    const hashes = loadHashStore(hashPath);
    expect(Object.keys(hashes.locales.id)).toHaveLength(6);

    // Second run with zero source changes must skip all keys and invoke 0 LLM calls!
    const callsBeforeSecond = callCount;
    const secondRun = await runTranslate({
      rootDir: tmpDir,
      locales: ['id'],
      provider: 'gemini',
      env: {GEMINI_API_KEY: 'test-key'},
      callModel: mockCaller,
    });
    expect(callCount).toBe(callsBeforeSecond);
    expect(secondRun.plans[0].keysToTranslate).toBe(0);
    expect(secondRun.plans[0].keysSkippedUnchanged).toBe(6);

    // Modify 1 English key -> incremental run translates ONLY that 1 changed key!
    const enHomePath = path.join(tmpDir, 'i18n/locales/en/home.json');
    fs.writeFileSync(
      enHomePath,
      `${JSON.stringify({sort: {revelation: 'Rev.'}}, null, 2)}\n`,
    );

    const callsBeforeDelta = callCount;
    const deltaRun = await runTranslate({
      rootDir: tmpDir,
      locales: ['id'],
      provider: 'gemini',
      env: {GEMINI_API_KEY: 'test-key'},
      callModel: async () => JSON.stringify({'sort.revelation': 'Wahyu'}),
    });
    expect(callCount).toBe(callsBeforeDelta); // custom inline caller used
    expect(deltaRun.plans[0].keysToTranslate).toBe(1);
    expect(deltaRun.plans[0].keysSkippedUnchanged).toBe(5);
    expect(deltaRun.translatedKeys.id).toBe(1);

    const updatedHome = JSON.parse(
      fs.readFileSync(path.join(tmpDir, 'i18n/locales/id/home.json'), 'utf8'),
    );
    expect(updatedHome.sort.revelation).toBe('Wahyu');
  });

  it('supports --sync-hashes for pre-existing human translations without calling any API', async () => {
    // Seed complete human-translated Malay files.
    const msDir = path.join(tmpDir, 'i18n/locales/ms');
    fs.mkdirSync(msDir, {recursive: true});
    fs.writeFileSync(
      path.join(msDir, 'common.json'),
      JSON.stringify({
        tabs: {home: 'Utama'},
        terms: {ayah: 'Ayat', hizb: 'Hizb'},
        counts: {ayahs_other: '{{count}} ayat'},
      }),
    );
    fs.writeFileSync(
      path.join(msDir, 'home.json'),
      JSON.stringify({sort: {revelation: 'Nuzul'}}),
    );
    fs.writeFileSync(
      path.join(msDir, 'settings.json'),
      JSON.stringify({
        whatsNew: {title: 'Baharu dalam <brand>{{appName}}</brand>'},
      }),
    );

    await runTranslate({
      rootDir: tmpDir,
      locales: ['ms'],
      syncHashes: true,
      env: {},
    });

    const dryPlan = await runTranslate({
      rootDir: tmpDir,
      locales: ['ms'],
      dryRun: true,
      env: {},
    });
    expect(dryPlan.plans[0].keysToTranslate).toBe(0);
    expect(dryPlan.plans[0].keysSkippedUnchanged).toBe(6);
  });

  it('records failedBatches and refuses writing bad output if QA errors persist after maxRetries', async () => {
    const result = await runTranslate({
      rootDir: tmpDir,
      locales: ['ms'],
      namespaces: ['common'],
      provider: 'openai',
      maxRetries: 1,
      env: {OPENAI_API_KEY: 'test-key'},
      callModel: async () =>
        JSON.stringify({
          'tabs.home': 'Utama',
          'terms.ayah': 'Ayah', // Persistent forbidden trap
          'terms.hizb': 'Hizb',
          'counts.ayahs_other': '{{count}} ayat',
        }),
    });

    expect(result.failedBatches).toHaveLength(1);
    expect(result.failedBatches[0].errors[0].code).toBe('glossary-trap');
    expect(
      fs.existsSync(path.join(tmpDir, 'i18n/locales/ms/common.json')),
    ).toBe(false);
  });
});
