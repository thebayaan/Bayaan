/**
 * Audit live catalog partial-audio paths (Sprint 20, TECH_DEBT #69 / #70).
 *
 * For every `surah_metadata` entry with `is_full === false && range`, probe
 * both the legacy unsuffixed path (`{server}/{surah-padded}.mp3`) and the
 * Sprint-19 ops-console suffixed path (`{server}/{surah-padded}-{from}-{to}.mp3`).
 * Bucket into four outcomes:
 *
 *   - bothExist: file exists at both paths (e.g. re-uploaded to suffixed
 *     during a migration). Catalog will play unsuffixed (current builder)
 *     until the URL builder learns the path-convention branch.
 *   - unsuffixedOnly: legacy v1 convention. Today's expected default.
 *   - suffixedOnly: net-new ops-console partial upload. As soon as ANY row
 *     lands in this bucket, time to add the `audio_path?: 'suffixed'` flag
 *     to `SurahMetadata` + extend `services/dataService.ts:fetchAudioUrl` to
 *     branch on it. See TECH_DEBT #70.
 *   - neither: broken — file missing at both paths. Surfaces partial rows
 *     whose audio bytes weren't migrated to R2 at all. Re-upload candidates.
 *   - indeterminate: the CDN answered 429 or 5xx on every try. The file may
 *     well exist. Never report these as broken: a false CRITICAL trains the
 *     reader to skim the summary line.
 *
 * A row whose surah is not in the rewaya's `surah_list` is not probed. The app
 * never offers that surah, so the row is a stray catalog row, not a broken file.
 * The summary counts these rows as "Not offered" and lists them.
 *
 * Usage:
 *   node scripts/audit-partial-audio-paths.mjs            # human-readable summary
 *   node scripts/audit-partial-audio-paths.mjs --json     # full JSON to stdout
 *   node scripts/audit-partial-audio-paths.mjs --fast     # no pacing delay
 *
 * The exit code is 0 when no row is broken, and 1 when one row or more is
 * broken. An indeterminate or a not-offered row does not change the exit code.
 * The exit code is 2 when the catalog cannot be read (the audit did not run).
 */

const url = 'https://new.qariah-storage.xyz/catalog/catalog-v1.json';
// Exit 2 when the catalog cannot be read: that is "not checked", never "clean".
// In a cloud session this happens when the host is not on the network allowlist.
let reciters;
try {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  reciters = await res.json();
} catch (err) {
  console.error(
    `audit-partial-audio-paths: cannot read ${url}: ${err.message}`,
  );
  process.exit(2);
}

const partials = [];
// A surah_metadata row for a surah that is not in surah_list is never offered
// by the app, so its audio is never requested. On 2026-10-07 an ops-console
// upload of surah 2 also wrote a stray surah 1 row. Count such rows, but never
// call them broken.
const notOffered = [];
for (const reciter of reciters) {
  for (const rewayat of reciter.rewayat || []) {
    const offered = new Set(rewayat.surah_list || []);
    for (const sm of rewayat.surah_metadata || []) {
      if (sm.is_full === false && sm.range) {
        const row = {
          reciter: reciter.name,
          slug: reciter.slug,
          rewayatName: rewayat.name,
          rewayatId: rewayat.id,
          server: rewayat.server,
          surah: sm.surah,
          range: sm.range,
        };
        if (!offered.has(sm.surah)) {
          notOffered.push(row);
          continue;
        }
        partials.push(row);
      }
    }
  }
}

const RESULTS = {
  bothExist: [],
  unsuffixedOnly: [],
  suffixedOnly: [],
  neither: [],
  indeterminate: [],
};

// The CDN answers 429 above about 5 requests per second. The previous version
// used 20 workers with no pacing and no retry, so it read every 429 as a
// missing file: on 2026-09-24 it called 212 of 328 rows broken, and a single
// paced probe then returned 206 for the first one. Match the 1 RPS pace that
// scripts/verify-catalog-urls.ts already uses.
const FAST = process.argv.includes('--fast');
const LIMIT = FAST ? 20 : 4;
const PACE_MS = FAST ? 0 : 250;
const MAX_TRIES = 4;
const RETRY_BASE_MS = 1000;
let idx = 0;

function sleep(ms) {
  return new Promise(resolve => setTimeout(resolve, ms));
}

/** True when the status tells us nothing about whether the file exists. */
function isTransient(status) {
  return status === 0 || status === 429 || status >= 500;
}

/** HEAD the url, and retry while the CDN answers 429 or 5xx. */
async function head(url) {
  let status = 0;
  for (let attempt = 0; attempt < MAX_TRIES; attempt++) {
    if (attempt > 0) {
      await sleep(RETRY_BASE_MS * 2 ** (attempt - 1));
    }
    status = await fetch(url, {method: 'HEAD'})
      .then(r => r.status)
      .catch(() => 0);
    if (!isTransient(status)) return status;
  }
  return status;
}

async function probe(p) {
  const surahStr = p.surah.toString().padStart(3, '0');
  const unsuffixed = `${p.server}/${surahStr}.mp3`;
  const suffixed = `${p.server}/${surahStr}-${p.range.from}-${p.range.to}.mp3`;
  const u = await head(unsuffixed);
  const s = await head(suffixed);
  const row = {...p, statusUnsuffixed: u, statusSuffixed: s};
  if (u === 200 && s === 200) RESULTS.bothExist.push(row);
  else if (u === 200) RESULTS.unsuffixedOnly.push(row);
  else if (s === 200) RESULTS.suffixedOnly.push(row);
  // Neither path answered 200. Only call the row broken when both answers are
  // real. A 429 or a 5xx means the probe failed, not that the file is missing.
  else if (isTransient(u) || isTransient(s)) RESULTS.indeterminate.push(row);
  else RESULTS.neither.push(row);
}

async function worker() {
  while (idx < partials.length) {
    await probe(partials[idx++]);
    if (PACE_MS > 0) await sleep(PACE_MS);
  }
}

await Promise.all(Array.from({length: LIMIT}, worker));

const wantsJson = process.argv.includes('--json');

if (wantsJson) {
  console.log(
    JSON.stringify(
      {
        total: partials.length,
        bothExist: RESULTS.bothExist.length,
        unsuffixedOnly: RESULTS.unsuffixedOnly.length,
        suffixedOnly: RESULTS.suffixedOnly.length,
        neither: RESULTS.neither.length,
        indeterminate: RESULTS.indeterminate.length,
        notOffered: notOffered.length,
        rows: {...RESULTS, notOffered},
      },
      null,
      2,
    ),
  );
} else {
  console.log(`Audit run: ${new Date().toISOString()}`);
  console.log(`Live catalog source: ${url}`);
  console.log(`Total partial rows (is_full=false + range): ${partials.length}`);
  console.log(
    `Not offered (surah not in surah_list, not probed): ${notOffered.length}`,
  );
  console.log('');
  console.log(`  Both paths exist:                ${RESULTS.bothExist.length}`);
  console.log(
    `  Unsuffixed only (legacy):        ${RESULTS.unsuffixedOnly.length}`,
  );
  console.log(
    `  Suffixed only (Sprint-19+ ops):  ${RESULTS.suffixedOnly.length}`,
  );
  console.log(`  NEITHER (broken):                ${RESULTS.neither.length}`);
  console.log(
    `  Indeterminate (CDN 429/5xx):     ${RESULTS.indeterminate.length}`,
  );
  console.log('');
  if (RESULTS.suffixedOnly.length > 0) {
    console.log('TECH_DEBT #70 actionable: first suffixed-only rows detected.');
    console.log('Add `audio_path: "suffixed"` to those rows + extend builder.');
    console.log('');
    for (const r of RESULTS.suffixedOnly.slice(0, 20)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to})`,
      );
    }
  }
  if (RESULTS.neither.length > 0) {
    console.log('Broken rows (re-upload candidates):');
    for (const r of RESULTS.neither.slice(0, 30)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to}) [u=${r.statusUnsuffixed} s=${r.statusSuffixed}]`,
      );
    }
    console.log('');
  }
  if (RESULTS.indeterminate.length > 0) {
    console.log(
      'Indeterminate rows — the CDN rate-limited the probe. These are NOT broken.',
    );
    console.log('Run the audit again to resolve them.');
    console.log('');
    for (const r of RESULTS.indeterminate.slice(0, 10)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to}) [u=${r.statusUnsuffixed} s=${r.statusSuffixed}]`,
      );
    }
  }
  if (notOffered.length > 0) {
    console.log('');
    console.log(
      'Stray catalog rows — the app does not offer these surahs. Not broken; fix the catalog row:',
    );
    for (const r of notOffered.slice(0, 10)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to})`,
      );
    }
  }
}

// Exit 1 on a broken row so that a caller can gate on it. An indeterminate row
// is not a failure.
if (RESULTS.neither.length > 0) process.exitCode = 1;
