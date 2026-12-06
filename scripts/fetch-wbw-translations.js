#!/usr/bin/env node

/**
 * Fetches word-by-word translations from the Quran Foundation API (v4)
 * and builds SQLite databases (`data/wbw/wbw-<lang>.db`) for bundling or
 * hosting on R2.
 *
 * Verified live against `GET /api/v4/resources/word_by_word_translations` and
 * chapter probes: Quran.com v4 provides distinct WBW translations for 8 of
 * Bayaan's 20 shipped locales: `en` (bundled) + `ur, id, bn, tr, fa, hi, ta`.
 * Arabic (`ar`) is intentionally excluded (Word Study remains Arabic).
 *
 * Usage:
 *   node scripts/fetch-wbw-translations.js [--language en]
 *   node scripts/fetch-wbw-translations.js --language ur,id,bn
 *   node scripts/fetch-wbw-translations.js --all-shipped
 *   node scripts/fetch-wbw-translations.js --on-demand [--clean-json]
 *   node scripts/fetch-wbw-translations.js --language ur --chapters 1
 *   node scripts/fetch-wbw-translations.js --list
 *
 * Output:
 *   data/wbw/wbw-<lang>.db    (SQLite database)
 *   data/wbw/wbw-<lang>.json  (intermediate JSON, removed with --clean-json)
 *   data/wbw/wbw-manifest.json (written on batch builds for R2 uploads)
 */

const https = require('https');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const {execFileSync} = require('child_process');

// ── Verified Quran.com v4 WBW Language Matrix ───────────────────────
// Kept in lockstep with `services/wbw/wbwLanguages.ts` (verified by Jest).

const SHIPPED_WBW_LANGUAGES = Object.freeze({
  en: {
    quranComLang: 'en',
    resourceId: 59,
    direction: 'ltr',
    script: 'Latn',
    bundled: true,
  },
  ur: {
    quranComLang: 'ur',
    resourceId: 104,
    direction: 'rtl',
    script: 'Arab',
    bundled: false,
  },
  id: {
    quranComLang: 'id',
    resourceId: 100,
    direction: 'ltr',
    script: 'Latn',
    bundled: false,
  },
  bn: {
    quranComLang: 'bn',
    resourceId: 99,
    direction: 'ltr',
    script: 'Beng',
    bundled: false,
  },
  tr: {
    quranComLang: 'tr',
    resourceId: 555,
    direction: 'ltr',
    script: 'Latn',
    bundled: false,
  },
  fa: {
    quranComLang: 'fa',
    resourceId: 552,
    direction: 'rtl',
    script: 'Arab',
    bundled: false,
  },
  hi: {
    quranComLang: 'hi',
    resourceId: 551,
    direction: 'ltr',
    script: 'Deva',
    bundled: false,
  },
  ta: {
    quranComLang: 'ta',
    resourceId: 554,
    direction: 'ltr',
    script: 'Taml',
    bundled: false,
  },
});

const ALL_SHIPPED_WBW_CODES = Object.freeze(Object.keys(SHIPPED_WBW_LANGUAGES));
const ON_DEMAND_WBW_CODES = Object.freeze(
  ALL_SHIPPED_WBW_CODES.filter(code => !SHIPPED_WBW_LANGUAGES[code].bundled),
);

// ── Config ──────────────────────────────────────────────────────────

const API_BASE = 'https://api.quran.com/api/v4';
const TOTAL_CHAPTERS = 114;
const PER_PAGE = 50; // API max per request
const DELAY_MS = 300; // Be respectful to the API
const MAX_RETRIES = 3;
const OUTPUT_DIR = path.join(__dirname, '..', 'data', 'wbw');

// ── CLI Parsing ─────────────────────────────────────────────────────

function parseChapterRange(spec) {
  if (!spec) return {start: 1, end: TOTAL_CHAPTERS};
  const match = /^(\d{1,3})(?:-(\d{1,3}))?$/.exec(String(spec).trim());
  if (!match) {
    throw new Error(
      `Invalid --chapters value "${spec}". Expected e.g. "1" or "1-114".`,
    );
  }
  const start = Number(match[1]);
  const end = match[2] ? Number(match[2]) : start;
  if (start < 1 || end > TOTAL_CHAPTERS || start > end) {
    throw new Error(
      `Invalid --chapters range "${spec}". Must be within 1-${TOTAL_CHAPTERS}.`,
    );
  }
  return {start, end};
}

function parseArgs(argv) {
  const args = argv.slice(2);
  const hasFlag = flag => args.includes(flag);
  const getOption = flag => {
    const idx = args.indexOf(flag);
    if (idx === -1 || idx + 1 >= args.length) return null;
    return args[idx + 1];
  };

  const list = hasFlag('--list');
  const allShipped = hasFlag('--all-shipped');
  const onDemand = hasFlag('--on-demand');
  const cleanJson = hasFlag('--clean-json');
  const force = hasFlag('--force');
  const languageArg = getOption('--language');
  const chapters = parseChapterRange(getOption('--chapters'));

  let languages;
  if (allShipped) {
    languages = [...ALL_SHIPPED_WBW_CODES];
  } else if (onDemand) {
    languages = [...ON_DEMAND_WBW_CODES];
  } else if (languageArg) {
    languages = languageArg
      .split(',')
      .map(code => code.trim().toLowerCase())
      .filter(Boolean);
  } else {
    languages = ['en'];
  }

  if (!list && !force) {
    const unsupported = languages.filter(
      code =>
        !Object.prototype.hasOwnProperty.call(SHIPPED_WBW_LANGUAGES, code),
    );
    if (unsupported.length > 0) {
      throw new Error(
        `Unsupported Quran.com v4 WBW language(s): ${unsupported.join(', ')}. ` +
          `Verified shipped languages: ${ALL_SHIPPED_WBW_CODES.join(', ')}. ` +
          '(Pass --force to override.)',
      );
    }
  }

  return {
    list,
    allShipped,
    onDemand,
    cleanJson,
    force,
    languages,
    chapters,
    isBatch: allShipped || onDemand || languages.length > 1,
  };
}

// ── Helpers ─────────────────────────────────────────────────────────

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

function fetchJSONOnce(url) {
  return new Promise((resolve, reject) => {
    https
      .get(url, res => {
        let data = '';
        res.on('data', chunk => (data += chunk));
        res.on('end', () => {
          if (res.statusCode < 200 || res.statusCode >= 300) {
            reject(new Error(`HTTP ${res.statusCode} from ${url}`));
            return;
          }
          try {
            resolve(JSON.parse(data));
          } catch (e) {
            reject(new Error(`Failed to parse JSON from ${url}: ${e.message}`));
          }
        });
        res.on('error', reject);
      })
      .on('error', reject);
  });
}

async function fetchJSON(url) {
  let lastError;
  for (let attempt = 1; attempt <= MAX_RETRIES; attempt++) {
    try {
      return await fetchJSONOnce(url);
    } catch (error) {
      lastError = error;
      if (attempt < MAX_RETRIES) {
        await sleep(DELAY_MS * attempt * 2);
      }
    }
  }
  throw lastError;
}

function sha256File(filePath) {
  const hash = crypto.createHash('sha256');
  hash.update(fs.readFileSync(filePath));
  return hash.digest('hex');
}

// ── Fetch all words for a single chapter (handles pagination) ──────

async function fetchChapterWords(chapterNumber, language) {
  const meta = SHIPPED_WBW_LANGUAGES[language];
  const quranComLang = meta ? meta.quranComLang : language;
  const words = [];
  let page = 1;
  let totalPages = 1;

  while (page <= totalPages) {
    const url =
      `${API_BASE}/verses/by_chapter/${chapterNumber}` +
      `?language=${encodeURIComponent(quranComLang)}&words=true&per_page=${PER_PAGE}&page=${page}` +
      '&word_fields=text_uthmani,text_indopak';

    const json = await fetchJSON(url);
    totalPages = json.pagination.total_pages;

    for (const verse of json.verses) {
      for (const word of verse.words) {
        // Skip verse-end markers (٧, ٢, etc.)
        if (word.char_type_name !== 'word') continue;

        words.push({
          verse_key: verse.verse_key,
          position: word.position,
          text_uthmani: word.text_uthmani || '',
          text_indopak: word.text_indopak || '',
          translation: word.translation?.text || '',
          transliteration: word.transliteration?.text || '',
          audio_url: word.audio_url || '',
        });
      }
    }

    page++;
    if (page <= totalPages) await sleep(DELAY_MS);
  }

  return words;
}

// ── Build one language pack ─────────────────────────────────────────

async function buildLanguagePack(language, options) {
  const {start, end} = options.chapters;
  const totalInRange = end - start + 1;

  console.log(`\nFetching word-by-word translations (language: ${language})`);
  console.log('─'.repeat(55));

  if (!fs.existsSync(OUTPUT_DIR)) {
    fs.mkdirSync(OUTPUT_DIR, {recursive: true});
  }

  const allWords = [];
  const startTime = Date.now();

  for (let ch = start; ch <= end; ch++) {
    process.stdout.write(
      `  Chapter ${String(ch).padStart(3)}/${TOTAL_CHAPTERS} ...`,
    );
    const words = await fetchChapterWords(ch, language);
    allWords.push(...words);
    console.log(` ${words.length} words`);
    if (ch < end) await sleep(DELAY_MS);
  }

  const elapsed = ((Date.now() - startTime) / 1000).toFixed(1);
  console.log('─'.repeat(55));
  console.log(
    `  Total: ${allWords.length} words across ${totalInRange} chapter(s) in ${elapsed}s\n`,
  );

  // Save intermediate JSON
  const jsonPath = path.join(OUTPUT_DIR, `wbw-${language}.json`);
  fs.writeFileSync(jsonPath, JSON.stringify(allWords));
  console.log(`  JSON saved: ${jsonPath}`);

  // Build SQLite database using Python (built-in sqlite3)
  const dbPath = path.join(OUTPUT_DIR, `wbw-${language}.db`);
  buildSQLite(jsonPath, dbPath);

  if (options.cleanJson && fs.existsSync(jsonPath)) {
    fs.unlinkSync(jsonPath);
    console.log(`  Cleaned intermediate JSON: ${jsonPath}`);
  }

  const sizeBytes = fs.statSync(dbPath).size;
  console.log(`  SQLite saved: ${dbPath}`);
  console.log(`  Size: ${(sizeBytes / 1024 / 1024).toFixed(2)} MB\n`);

  // Print sample for verification
  const sample = allWords.filter(w => w.verse_key === `${start}:1`);
  if (sample.length > 0) {
    console.log(`  Sample (${start}:1):`);
    for (const w of sample) {
      console.log(
        `    [${w.position}] ${w.text_uthmani} → "${w.translation}" (${w.transliteration})`,
      );
    }
    console.log();
  }

  return {
    language,
    file: `wbw-${language}.db`,
    wordCount: allWords.length,
    sizeBytes,
    sha256: sha256File(dbPath),
    direction: SHIPPED_WBW_LANGUAGES[language]?.direction ?? 'ltr',
    script: SHIPPED_WBW_LANGUAGES[language]?.script ?? 'Latn',
    chapters: {start, end},
  };
}

// ── SQLite builder (calls Python with execFileSync — no shell) ──────

function buildSQLite(jsonPath, dbPath) {
  if (fs.existsSync(dbPath)) fs.unlinkSync(dbPath);

  const pythonScript = `
import json, sqlite3, sys

with open(sys.argv[1], 'r') as f:
    words = json.load(f)

conn = sqlite3.connect(sys.argv[2])
c = conn.cursor()

c.execute('''
    CREATE TABLE words (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        verse_key TEXT NOT NULL,
        position INTEGER NOT NULL,
        text_uthmani TEXT,
        text_indopak TEXT,
        translation TEXT NOT NULL,
        transliteration TEXT,
        audio_url TEXT
    )
''')

c.execute('CREATE INDEX idx_words_verse ON words (verse_key, position)')

c.executemany(
    'INSERT INTO words (verse_key, position, text_uthmani, text_indopak, translation, transliteration, audio_url) VALUES (?, ?, ?, ?, ?, ?, ?)',
    [(w['verse_key'], w['position'], w['text_uthmani'], w['text_indopak'], w['translation'], w['transliteration'], w['audio_url']) for w in words]
)

conn.commit()
conn.close()
print(f'  Created SQLite with {len(words)} rows')
`;

  execFileSync('python3', ['-c', pythonScript, jsonPath, dbPath], {
    stdio: 'inherit',
  });
}

// ── Main ────────────────────────────────────────────────────────────

async function main() {
  const options = parseArgs(process.argv);

  if (options.list) {
    console.log('\nVerified Quran.com v4 WBW Shipped Languages:');
    console.log('─'.repeat(65));
    for (const code of ALL_SHIPPED_WBW_CODES) {
      const m = SHIPPED_WBW_LANGUAGES[code];
      const delivery = m.bundled ? 'bundled (wbw-en.db)' : 'on-demand / R2';
      console.log(
        `  ${code.padEnd(4)} | quran.com=${m.quranComLang.padEnd(3)} | id=${String(m.resourceId).padEnd(4)} | dir=${m.direction.padEnd(3)} | script=${m.script.padEnd(4)} | ${delivery}`,
      );
    }
    console.log();
    return;
  }

  const manifestEntries = [];
  for (const language of options.languages) {
    const entry = await buildLanguagePack(language, options);
    manifestEntries.push(entry);
  }

  if (options.isBatch) {
    const manifestPath = path.join(OUTPUT_DIR, 'wbw-manifest.json');
    const manifest = {
      generatedAt: new Date().toISOString(),
      source: API_BASE,
      packs: manifestEntries,
    };
    fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n');
    console.log(`Manifest saved: ${manifestPath}\n`);
  }
}

module.exports = {
  SHIPPED_WBW_LANGUAGES,
  ALL_SHIPPED_WBW_CODES,
  ON_DEMAND_WBW_CODES,
  parseArgs,
  parseChapterRange,
};

if (require.main === module) {
  main().catch(err => {
    console.error('\nError:', err.message);
    process.exit(1);
  });
}
