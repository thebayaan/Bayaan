// @ai-generated
import fs from 'fs';
import path from 'path';
import {
  formatGlossaryCsv,
  getRepoRoot,
  loadContextMetadata,
  loadGlossary,
  LocaleTree,
} from '../lib';
import {
  checkSacredPaths,
  runQaCheck,
  validateLocaleNamespaces,
} from '../qa-check';

const glossary = loadGlossary();
const metadata = loadContextMetadata();

function makeBaseEn(extraCommon: LocaleTree = {}): Record<string, LocaleTree> {
  return {
    common: {
      tabs: {
        home: 'Home',
      },
      actions: {
        cancel: 'Cancel',
        hideSidebar: 'Hide sidebar',
      },
      terms: {
        surah: 'Surah',
        ayah: 'Ayah',
        hizb: 'Hizb',
        mushaf: 'Mushaf',
      },
      labels: {
        verseKey: '{{surah}}:{{ayah}}',
      },
      counts: {
        ayahs_one: '{{count}} ayah',
        ayahs_other: '{{count}} ayahs',
      },
      ...extraCommon,
    },
    home: {
      sort: {
        revelation: 'Rev',
      },
    },
    settings: {
      themePicker: {
        light: 'Light',
      },
      whatsNew: {
        title: "What's new in <brand>{{appName}}</brand>",
      },
    },
  };
}

describe('i18n glossary & context metadata integrity', () => {
  it('contains all 25+ core Islamic terms with Wave 1 entries', () => {
    const ids = new Set(glossary.terms.map(t => t.id));
    const required = [
      'surah',
      'ayah',
      'juz',
      'hizb',
      'ruku',
      'sajdah',
      'basmala',
      'tajweed',
      'rewayah',
      'hafs',
      'warsh',
      'qiraat',
      'mushaf',
      'hifz',
      'tilawah',
      'adhkar',
      'dua',
      'tafsir',
      'irab',
      'khatm',
      'wird',
      'qibla',
      'reciter',
      'meccan',
      'medinan',
      'murattal',
      'mojawwad',
      'molim',
      'hadr',
    ];
    for (const id of required) {
      expect(ids.has(id)).toBe(true);
    }
    for (const term of glossary.terms) {
      expect(term.ar.term.trim().length).toBeGreaterThan(0);
      for (const locale of ['id', 'ur', 'tr', 'fr', 'bn', 'ms']) {
        expect(term.translations[locale]?.term?.trim().length).toBeGreaterThan(
          0,
        );
      }
    }
  });

  it('keeps bayaan-glossary.csv strictly in sync with bayaan-glossary.json', () => {
    const csvPath = path.join(
      getRepoRoot(),
      'i18n/glossary/bayaan-glossary.csv',
    );
    const actualCsv = fs.readFileSync(csvPath, 'utf8');
    expect(actualCsv).toBe(formatGlossaryCsv(glossary));
  });

  it('passes runQaCheck across all shipped repository locales with zero errors (and zero warnings on ar)', () => {
    const summary = runQaCheck();
    expect(summary.passed).toBe(true);
    expect(summary.totalErrors).toBe(0);
    expect(summary.locales.length).toBeGreaterThanOrEqual(19);
    const arReport = summary.locales.find(l => l.locale === 'ar');
    expect(arReport).toBeDefined();
    expect(arReport?.errors).toHaveLength(0);
    expect(arReport?.warnings).toHaveLength(0);
  });
});

describe('validateLocaleNamespaces — coverage, placeholders, and rich tags', () => {
  it('flags missing keys, extra keys, and empty values', () => {
    const en = makeBaseEn();
    const target: Record<string, LocaleTree> = {
      common: {
        tabs: {home: '   '},
        actions: {cancel: 'Batal'},
        terms: {surah: 'Surah', ayah: 'Ayat', hizb: 'Hizb', mushaf: 'Mushaf'},
        labels: {verseKey: '{{surah}}:{{ayah}}'},
        counts: {ayahs_other: '{{count}} ayat'},
        extraUnused: 'Unexpected',
      },
      home: {sort: {revelation: 'Nuzul'}},
      settings: {
        themePicker: {light: 'Terang'},
        whatsNew: {title: 'Baru di <brand>{{appName}}</brand>'},
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'id',
      enNamespaces: en,
      targetNamespaces: target,
      glossary,
      metadata,
    });

    const codes = report.errors.map(e => `${e.code}:${e.key}`);
    expect(codes).toContain('empty-value:tabs.home');
    expect(codes).toContain('missing-key:actions.hideSidebar');
    expect(codes).toContain('extra-key:extraUnused');
  });

  it('catches missing, unexpected, and malformed placeholders', () => {
    const en = makeBaseEn({
      greeting: 'Salam {{name}}, verse {{number}}',
    });
    const target: Record<string, LocaleTree> = {
      common: {
        tabs: {home: 'Beranda'},
        actions: {cancel: 'Batal', hideSidebar: 'Sembunyikan bilah'},
        terms: {surah: 'Surah', ayah: 'Ayat', hizb: 'Hizb', mushaf: 'Mushaf'},
        labels: {verseKey: '{{surah}}:{ayah}'},
        counts: {ayahs_other: '{{count}} ayat {{extra}}'},
        greeting: 'Salam {{nama}}, ayat {{number',
      },
      home: {sort: {revelation: 'Nuzul'}},
      settings: {
        themePicker: {light: 'Terang'},
        whatsNew: {title: 'Baru di <brand>{{appName}}</brand>'},
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'id',
      enNamespaces: en,
      targetNamespaces: target,
      glossary,
      metadata,
    });

    expect(
      report.errors.some(
        e => e.code === 'malformed-placeholder' && e.key === 'labels.verseKey',
      ),
    ).toBe(true);
    expect(
      report.errors.some(
        e =>
          e.code === 'placeholder-mismatch' && e.key === 'counts.ayahs_other',
      ),
    ).toBe(true);
    expect(
      report.errors.some(
        e => e.code === 'malformed-placeholder' && e.key === 'greeting',
      ),
    ).toBe(true);
  });

  it('enforces exact rich-text tag parity (<brand>...</brand>)', () => {
    const en = makeBaseEn();
    const badTagTarget: Record<string, LocaleTree> = {
      common: {
        tabs: {home: 'Accueil'},
        actions: {cancel: 'Annuler', hideSidebar: 'Masquer la barre'},
        terms: {
          surah: 'Sourate',
          ayah: 'Verset',
          hizb: 'Hizb',
          mushaf: 'Mushaf',
        },
        labels: {verseKey: '{{surah}}:{{ayah}}'},
        counts: {
          ayahs_one: '{{count}} verset',
          ayahs_many: '{{count}} de versets',
          ayahs_other: '{{count}} versets',
        },
      },
      home: {sort: {revelation: 'Rév.'}},
      settings: {
        themePicker: {light: 'Clair'},
        whatsNew: {title: 'Nouveautés dans <brand>{{appName}}'},
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'fr',
      enNamespaces: en,
      targetNamespaces: badTagTarget,
      glossary,
      metadata,
    });

    expect(report.errors.some(e => e.code === 'unbalanced-rich-tag')).toBe(
      true,
    );
  });
});

describe('validateLocaleNamespaces — CLDR plural forms across 1/2/3/4/6-form languages', () => {
  const pluralEn: Record<string, LocaleTree> = {
    common: {
      counts: {
        ayahs_one: '{{count}} ayah',
        ayahs_other: '{{count}} ayahs',
      },
    },
  };

  it('1-form (id, ms, zh): passes with only _other and rejects extraneous _one', () => {
    for (const locale of ['id', 'ms', 'zh']) {
      const ok = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {counts: {ayahs_other: '{{count}} ayat'}},
        },
        glossary,
        metadata,
      });
      expect(ok.errors).toEqual([]);

      const bad = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {
            counts: {
              ayahs_one: '{{count}} ayat',
              ayahs_other: '{{count}} ayat',
            },
          },
        },
        glossary,
        metadata,
      });
      expect(bad.errors.map(e => e.code)).toContain('extra-plural-category');
    }
  });

  it('2-form (ur, tr, bn, de): requires _one and _other', () => {
    for (const locale of ['ur', 'tr', 'bn', 'de']) {
      const ok = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {
            counts: {
              ayahs_one: '{{count}} ayet',
              ayahs_other: '{{count}} ayet',
            },
          },
        },
        glossary,
        metadata,
      });
      expect(ok.errors).toEqual([]);

      const missingOne = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {counts: {ayahs_other: '{{count}} ayet'}},
        },
        glossary,
        metadata,
      });
      expect(missingOne.errors.map(e => e.code)).toContain(
        'missing-plural-category',
      );
    }
  });

  it('3-form (fr, es, bs): enforces exact CLDR forms including fr/es _many and bs _few', () => {
    const frMissingMany = validateLocaleNamespaces({
      locale: 'fr',
      enNamespaces: pluralEn,
      targetNamespaces: {
        common: {
          counts: {
            ayahs_one: '{{count}} verset',
            ayahs_other: '{{count}} versets',
          },
        },
      },
      glossary,
      metadata,
    });
    expect(frMissingMany.errors.map(e => `${e.code}:${e.key}`)).toContain(
      'missing-plural-category:counts.ayahs_many',
    );

    const frOk = validateLocaleNamespaces({
      locale: 'fr',
      enNamespaces: pluralEn,
      targetNamespaces: {
        common: {
          counts: {
            ayahs_one: '{{count}} verset',
            ayahs_many: '{{count}} de versets',
            ayahs_other: '{{count}} versets',
          },
        },
      },
      glossary,
      metadata,
    });
    expect(frOk.errors).toEqual([]);

    const bsOk = validateLocaleNamespaces({
      locale: 'bs',
      enNamespaces: pluralEn,
      targetNamespaces: {
        common: {
          counts: {
            ayahs_one: '{{count}} ajet',
            ayahs_few: '{{count}} ajeta',
            ayahs_other: '{{count}} ajeta',
          },
        },
      },
      glossary,
      metadata,
    });
    expect(bsOk.errors).toEqual([]);
  });

  it('4-form (ru, pl): requires _one, _few, _many, _other', () => {
    for (const locale of ['ru', 'pl']) {
      const ok = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {
            counts: {
              ayahs_one: '{{count}} аят',
              ayahs_few: '{{count}} аята',
              ayahs_many: '{{count}} аятов',
              ayahs_other: '{{count}} аята',
            },
          },
        },
        glossary,
        metadata,
      });
      expect(ok.errors).toEqual([]);

      const missingFew = validateLocaleNamespaces({
        locale,
        enNamespaces: pluralEn,
        targetNamespaces: {
          common: {
            counts: {
              ayahs_one: '{{count}} аят',
              ayahs_many: '{{count}} аятов',
              ayahs_other: '{{count}} аята',
            },
          },
        },
        glossary,
        metadata,
      });
      expect(missingFew.errors.map(e => e.code)).toContain(
        'missing-plural-category',
      );
    }
  });

  it('6-form (ar): requires zero, one, two, few, many, other', () => {
    const arOk = validateLocaleNamespaces({
      locale: 'ar',
      enNamespaces: pluralEn,
      targetNamespaces: {
        common: {
          counts: {
            ayahs_zero: 'لا توجد آيات',
            ayahs_one: 'آية واحدة',
            ayahs_two: 'آيتان',
            ayahs_few: '{{count}} آيات',
            ayahs_many: '{{count}} آية',
            ayahs_other: '{{count}} آية',
          },
        },
      },
      glossary,
      metadata,
    });
    expect(arOk.errors).toEqual([]);
  });
});

describe('validateLocaleNamespaces — Islamic glossary traps', () => {
  it('hard-fails "Ayah" in id and ms while ignoring {{ayah}} placeholders', () => {
    const en: Record<string, LocaleTree> = {
      common: {
        terms: {ayah: 'Ayah'},
        labels: {verseKey: '{{surah}}:{{ayah}}'},
      },
    };

    for (const locale of ['id', 'ms']) {
      const trap = validateLocaleNamespaces({
        locale,
        enNamespaces: en,
        targetNamespaces: {
          common: {
            terms: {ayah: 'Ayah'},
            labels: {verseKey: '{{surah}}:{{ayah}}'},
          },
        },
        glossary,
        metadata,
      });

      expect(trap.errors).toHaveLength(1);
      expect(trap.errors[0].code).toBe('glossary-trap');
      expect(trap.errors[0].key).toBe('terms.ayah');

      const clean = validateLocaleNamespaces({
        locale,
        enNamespaces: en,
        targetNamespaces: {
          common: {
            terms: {ayah: 'Ayat'},
            labels: {verseKey: '{{surah}}:{{ayah}}'},
          },
        },
        glossary,
        metadata,
      });
      expect(clean.errors).toEqual([]);
    }
  });

  it('hard-fails translating Hizb as party/partai/parti/দল without false-positiving on Bengali combining marks', () => {
    const en: Record<string, LocaleTree> = {
      common: {
        terms: {hizb: 'Hizb'},
      },
    };

    const idBad = validateLocaleNamespaces({
      locale: 'id',
      enNamespaces: en,
      targetNamespaces: {common: {terms: {hizb: 'Partai'}}},
      glossary,
      metadata,
    });
    expect(idBad.errors.map(e => e.code)).toContain('glossary-trap');

    const bnBad = validateLocaleNamespaces({
      locale: 'bn',
      enNamespaces: en,
      targetNamespaces: {common: {terms: {hizb: 'দল'}}},
      glossary,
      metadata,
    });
    expect(bnBad.errors.map(e => e.code)).toContain('glossary-trap');

    // Longer Bengali word containing দল + vowel matra (দলের) should NOT falsely match word-bounded দল.
    const bnNoFalsePositive = validateLocaleNamespaces({
      locale: 'bn',
      enNamespaces: en,
      targetNamespaces: {common: {terms: {hizb: 'হিযব বদলের'}}},
      glossary,
      metadata,
    });
    expect(bnNoFalsePositive.errors).toEqual([]);
  });
});

describe('validateLocaleNamespaces — compact UI length, LLM artifacts, and RTL BiDi', () => {
  it('enforces compact UI maxLength budgets and emits runaway length warnings', () => {
    const en = makeBaseEn({
      shortLabel: 'Open now',
    });
    const target: Record<string, LocaleTree> = {
      common: {
        tabs: {home: 'Halaman Utama Aplikasi'}, // > 14 chars -> error
        actions: {
          cancel: 'Batalkan semua tindakan ini', // > 18 chars -> error
          hideSidebar: 'Sembunyikan bilah sisi', // 22 chars <= 24 override -> ok
        },
        terms: {surah: 'Surah', ayah: 'Ayat', hizb: 'Hizb', mushaf: 'Mushaf'},
        labels: {verseKey: '{{surah}}:{{ayah}}'},
        counts: {ayahs_other: '{{count}} ayat'},
        shortLabel:
          'Ini adalah terjemahan yang terlalu panjang dan sangat bertele-tele untuk tombol singkat',
      },
      home: {sort: {revelation: 'Urutan Wahyu'}}, // > 8 chars -> error
      settings: {
        themePicker: {light: 'Mode Sangat Terang'}, // > 10 chars -> error
        whatsNew: {title: 'Baru di <brand>{{appName}}</brand>'},
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'id',
      enNamespaces: en,
      targetNamespaces: target,
      glossary,
      metadata,
    });

    const errKeys = report.errors
      .filter(e => e.code === 'max-length-exceeded')
      .map(e => `${e.namespace}:${e.key}`);
    expect(errKeys).toContain('common:tabs.home');
    expect(errKeys).toContain('common:actions.cancel');
    expect(errKeys).not.toContain('common:actions.hideSidebar');
    expect(errKeys).toContain('home:sort.revelation');
    expect(errKeys).toContain('settings:themePicker.light');
    expect(report.warnings.map(w => w.code)).toContain('runaway-length');
  });

  it('catches LLM artifacts and warns on untranslated multi-word English copies', () => {
    const en: Record<string, LocaleTree> = {
      common: {
        a: 'Hello world',
        b: 'Second text',
        c: 'Third text',
        d: 'Check your internet connection and try again.',
      },
    };
    const target: Record<string, LocaleTree> = {
      common: {
        a: '```json\nHalo dunia\n```',
        b: 'Translation: Teks kedua',
        c: 'TODO translate later',
        d: 'Check your internet connection and try again.',
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'id',
      enNamespaces: en,
      targetNamespaces: target,
      glossary,
      metadata,
    });

    expect(
      report.errors.filter(e => e.code === 'llm-artifact').map(e => e.key),
    ).toEqual(['a', 'b', 'c']);
    expect(
      report.warnings
        .filter(w => w.code === 'possible-untranslated')
        .map(w => w.key),
    ).toEqual(['d']);
  });

  it('enforces RTL BiDi checks (deprecated controls, isolates, parens) on RTL locales', () => {
    const en: Record<string, LocaleTree> = {
      common: {
        a: 'Read (Hafs)',
        b: 'Open Bayaan',
        c: 'Check (status)',
        d: 'Valid isolate',
      },
    };
    const target: Record<string, LocaleTree> = {
      common: {
        a: '\u202Bپڑھیں (حفص)\u202C',
        b: 'کھولیں \u2068Bayaan',
        c: 'حالت (چیک کریں',
        d: 'بیان \u2068Bayaan\u2069 درست ہے',
      },
    };

    const report = validateLocaleNamespaces({
      locale: 'ur',
      enNamespaces: en,
      targetNamespaces: target,
      glossary,
      metadata,
    });

    expect(report.rtl).toBe(true);
    const errMap = report.errors.map(e => `${e.code}:${e.key}`);
    expect(errMap).toContain('bidi-deprecated-control:a');
    expect(errMap).toContain('bidi-unbalanced-isolate:b');
    expect(errMap).toContain('rtl-unbalanced-delimiters:c');
    expect(report.errors.some(e => e.key === 'd')).toBe(false);
  });

  it('guards sacred paths from automated localization writes', () => {
    const issues = checkSacredPaths([
      'i18n/locales/ar/common.json',
      'data/adhkar.json',
      'assets/data/irab-v2.db',
      'targets/widgets/ayat.json',
      'i18n/locales/id/common.json',
    ]);
    expect(issues.map(i => i.key)).toEqual([
      'i18n/locales/ar/common.json',
      'data/adhkar.json',
      'assets/data/irab-v2.db',
      'targets/widgets/ayat.json',
    ]);
  });
});
