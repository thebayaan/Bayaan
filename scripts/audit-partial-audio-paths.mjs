/**
 * Audit live catalog partial-audio paths (Sprint 20, TECH_DEBT #69 / #70).
 *
 * For every `surah_metadata` entry with `is_full === false && range`, probe
 * both the legacy unsuffixed path (`{server}/{surah-padded}.mp3`) and the
 * Sprint-19 ops-console suffixed path (`{server}/{surah-padded}-{from}-{to}.mp3`).
 * Bucket into five outcomes:
 *
 *   - bothExist: file exists at both paths (e.g. re-uploaded to suffixed
 *     during a migration). An app build before Sprint 50 plays the unsuffixed
 *     file; a later build plays the suffixed file when the catalog row has
 *     `audio_path: 'suffixed'` (TECH_DEBT #70, utils/recitationAudioUrl.ts).
 *   - unsuffixedOnly: legacy v1 convention. Today's expected default.
 *   - suffixedOnly: an ops-console partial upload with no unsuffixed copy.
 *     A Sprint 50 or later build plays it only when the catalog row has
 *     `audio_path: 'suffixed'` (the console writes it from qariah-ops-console
 *     PR #21); an older build plays nothing. See TECH_DEBT #70.
 *   - neither: broken — file missing at both paths. Surfaces partial rows
 *     whose audio bytes weren't migrated to R2 at all. Re-upload candidates.
 *   - unknown: a probe did not give a clear answer (TECH_DEBT #224). The CDN
 *     answered 429, 5xx or another status that does not show whether the file
 *     exists, or the request failed, on every try. The file may well exist.
 *     Never report these as broken, and never as clean: a false CRITICAL
 *     trains the reader to skim the summary line, and a false all-clear hides
 *     a silent recitation (2026-09-23).
 *
 * A probe is retried while the CDN answers 429 or 5xx, with a wait that
 * doubles and honours Retry-After. A row with an unknown probe is an unknown
 * row. The decision logic is in scripts/lib/partial-audio-probe.mjs.
 *
 * A row whose surah is not in the rewaya's `surah_list` is not probed. The app
 * never offers that surah, so the row is a stray catalog row, not a broken file.
 * The summary counts these rows as "Not offered" and lists them.
 *
 * Usage:
 *   node scripts/audit-partial-audio-paths.mjs            # human-readable summary
 *   node scripts/audit-partial-audio-paths.mjs --json     # full JSON to stdout
 *   node scripts/audit-partial-audio-paths.mjs --fast     # no pacing delay
 *   node scripts/audit-partial-audio-paths.mjs --deadline-minutes=N
 *
 * The audit sends HEAD requests only, 4 at one time. It writes nothing.
 *
 * Total time limit: --deadline-minutes=N (default 20; N is above 0 and may
 * have a fraction). The time counts from the start of the script. The CDN can
 * answer `Retry-After: 60` on every request, and without a limit a run then
 * takes about 8 hours. A scheduled caller must not wait for that. After the
 * deadline no request starts and no retry waits. A request in progress stops
 * at the deadline. Each row that is not finished is UNKNOWN (the text says
 * "stopped by the deadline"), so the exit code is 3.
 *
 * Exit codes:
 *   0  no row is broken, and no row is unknown: the audit is complete
 *   1  one row or more is broken (`neither`)
 *   2  the catalog cannot be read, or --deadline-minutes is not valid: the
 *      audit did not run
 *   3  no row is broken, but one row or more is unknown (this includes the
 *      rows that the deadline stopped): the audit is NOT complete. Do not
 *      read it as clean. Run it again.
 * A not-offered row does not change the exit code.
 */
/* global AbortSignal -- the Node 18+ global, for the time limit of the catalog request */
import {
  CONCURRENCY,
  PACE_MS,
  PROBE_TIMEOUT_MS,
  auditRows,
  exitCodeFor,
  parseDeadlineMinutes,
} from './lib/partial-audio-probe.mjs';

// The total time limit counts from here. A bad option stops the script at
// once with exit 2 (the audit did not run).
const startedAt = Date.now();
const parsed = parseDeadlineMinutes(process.argv.slice(2));
if ('error' in parsed) {
  console.error(`audit-partial-audio-paths: ${parsed.error}`);
  process.exit(2);
}
const deadlineMinutes = parsed.minutes;
const deadlineAt = startedAt + deadlineMinutes * 60_000;

const url = 'https://new.qariah-storage.xyz/catalog/catalog-v1.json';
// Exit 2 when the catalog cannot be read: that is "not checked", never "clean".
// In a cloud session this happens when the host is not on the network allowlist.
let reciters;
try {
  const res = await fetch(url, {signal: AbortSignal.timeout(PROBE_TIMEOUT_MS)});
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

// The CDN answers 429 above about 5 requests per second. The first version
// used 20 workers with no pacing and no retry, so it read every 429 as a
// missing file: on 2026-09-24 it called 212 of 328 rows broken, and a single
// paced probe then returned 206 for the first one. Use 4 workers and a pause
// after each row. --fast removes the pause. It does not raise the number of
// workers.
const FAST = process.argv.includes('--fast');
const RESULTS = await auditRows(partials, {
  concurrency: CONCURRENCY,
  paceMs: FAST ? 0 : PACE_MS,
  deadlineAt,
});

const wantsJson = process.argv.includes('--json');
const counts = Object.fromEntries(
  Object.entries(RESULTS).map(([bucket, rows]) => [bucket, rows.length]),
);
const complete = counts.unknown === 0;
const exitCode = exitCodeFor(counts);
// Rows that the total time limit stopped, before or during their probes.
const stoppedByDeadline = RESULTS.unknown.filter(
  r => r.stoppedByDeadline,
).length;

if (wantsJson) {
  console.log(
    JSON.stringify(
      {
        total: partials.length,
        complete,
        deadlineMinutes,
        stoppedByDeadline,
        bothExist: counts.bothExist,
        unsuffixedOnly: counts.unsuffixedOnly,
        suffixedOnly: counts.suffixedOnly,
        neither: counts.neither,
        unknown: counts.unknown,
        notOffered: notOffered.length,
        rows: {...RESULTS, notOffered},
      },
      null,
      2,
    ),
  );
} else {
  const rowLine = r =>
    `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to}) ${
      r.stoppedByDeadline
        ? '[stopped by the deadline]'
        : `[u=${r.statusUnsuffixed} s=${r.statusSuffixed}]`
    }`;
  console.log(`Audit run: ${new Date().toISOString()}`);
  console.log(`Live catalog source: ${url}`);
  console.log(`Total partial rows (is_full=false + range): ${partials.length}`);
  console.log(
    `Not offered (surah not in surah_list, not probed): ${notOffered.length}`,
  );
  console.log('');
  console.log(`  Both paths exist:                ${counts.bothExist}`);
  console.log(`  Unsuffixed only (legacy):        ${counts.unsuffixedOnly}`);
  console.log(`  Suffixed only (Sprint-19+ ops):  ${counts.suffixedOnly}`);
  console.log(`  NEITHER (broken):                ${counts.neither}`);
  console.log(`  UNKNOWN (no clear CDN answer):   ${counts.unknown}`);
  console.log('');
  if (RESULTS.suffixedOnly.length > 0) {
    console.log('Suffixed-only rows: an app build before Sprint 50 plays nothing for them.');
    console.log('Check that each row has `audio_path: "suffixed"` (TECH_DEBT #70).');
    console.log('');
    for (const r of RESULTS.suffixedOnly.slice(0, 20)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to})`,
      );
    }
  }
  if (RESULTS.neither.length > 0) {
    console.log('Broken rows (re-upload candidates):');
    for (const r of RESULTS.neither.slice(0, 30)) console.log(rowLine(r));
    console.log('');
  }
  if (RESULTS.unknown.length > 0) {
    console.log(
      'UNKNOWN rows - the CDN gave no clear answer after the retries. These are NOT broken, and they are NOT clean.',
    );
    console.log(
      'u and s are the last HTTP status of each probe (0 = network error or timeout).',
    );
    console.log('');
    for (const r of RESULTS.unknown.slice(0, 20)) console.log(rowLine(r));
    if (RESULTS.unknown.length > 20) {
      console.log(`  ... and ${RESULTS.unknown.length - 20} more (use --json)`);
    }
    console.log('');
  }
  if (stoppedByDeadline > 0) {
    console.log(
      `DEADLINE: the audit reached its time limit of ${deadlineMinutes} minute(s). ${stoppedByDeadline} row(s) were not probed or not finished. Use --deadline-minutes=N to change the limit.`,
    );
    console.log('');
  }
  if (notOffered.length > 0) {
    console.log(
      'Stray catalog rows — the app does not offer these surahs. Not broken; fix the catalog row:',
    );
    for (const r of notOffered.slice(0, 10)) {
      console.log(
        `  ${r.reciter}/${r.rewayatName}/${r.surah} (${r.range.from}-${r.range.to})`,
      );
    }
    console.log('');
  }
  console.log(
    complete
      ? 'Complete: yes. Every row got a clear answer.'
      : `Complete: NO. ${counts.unknown} row(s) are UNKNOWN. This run does not show that the catalog is clean. Run the audit again.`,
  );
}

// Exit 1 on a broken row and 3 on an unknown row, so that a caller can gate on
// the result. Exit 0 only when the audit is complete and no row is broken.
process.exitCode = exitCode;
