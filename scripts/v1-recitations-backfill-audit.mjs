#!/usr/bin/env node
/**
 * Sprint 19 — backfill audit for v1 recitations is_full + ayahat_range metadata.
 *
 * Reads v1 Mongo `recitations` + v2 `assets/data/catalog.json`.
 * Joins on reciter_info.name + recitation_style_info.name + surah_info.index.
 * Resolves duplicate cells (same reciter+style+surah, multiple v1 rows): prefer is_full=true,
 * tie-break on `updated_at` DESC.
 *
 * Outputs to $TMPDIR/sprint-19-backfill/:
 *   - preview.json      — final per-(reciter, rewayat) surah_metadata payload
 *   - dup-review.csv    — the 78 multi-entry cells with our chosen winner + losers
 *   - misses.csv        — v1 rows that didn't match a v2 catalog cell
 *   - stats.txt         — summary
 *
 * Read-only — no Mongo writes, no catalog mutation.
 */
import {MongoClient} from 'mongodb';
import {readFileSync, writeFileSync, mkdirSync} from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

const envText = readFileSync('.env.local', 'utf8');
for (const line of envText.split('\n')) {
  const m = line.match(/^([A-Z_]+)=(.*)$/);
  if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
}

// Temp files honour TMPDIR via os.tmpdir(); a hardcoded /tmp is world-writable
// and is denied under the agent sandbox.
const OUT = path.join(os.tmpdir(), 'sprint-19-backfill');
mkdirSync(OUT, {recursive: true});

const norm = s =>
  (s ?? '').toString().toLowerCase().trim().replace(/\s+/g, ' ');
// Style normalization — strip non-letters, strip vowels, dedupe doubles.
// Robust to v1/v2 transliteration drift ("Hafs 'an 'Asim" / "Hafs A'n Assem" both → "hfsnsm").
const normStyle = s =>
  (s ?? '')
    .toString()
    .toLowerCase()
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .replace(/[^a-z]/g, '')
    .replace(/[aeiou]/g, '')
    .replace(/([a-z])\1+/g, '$1');

const client = new MongoClient(process.env.MONGO_URL);
await client.connect();
const db = client.db(
  new URL(
    process.env.MONGO_URL.replace(/^mongodb(\+srv)?:\/\//, 'https://'),
  ).pathname.replace(/^\//, ''),
);

// Load v1 recitationstyles FK -> name map.
const styles = await db
  .collection('recitationstyles')
  .find({})
  .project({name: 1})
  .toArray();
const styleFkToName = new Map(styles.map(s => [s._id.toString(), s.name]));

// Load v2 catalog and build lookup index by (reciter_name, rewayat_name, surah).
const catalog = JSON.parse(readFileSync('assets/data/catalog.json', 'utf8'));
const v2Index = new Map();
for (const r of catalog) {
  const rewayatByStyle = new Map();
  for (const rw of r.rewayat ?? []) {
    rewayatByStyle.set(normStyle(rw.name), rw);
  }
  v2Index.set(norm(r.name), {reciter: r, rewayatByStyle});
}

// Load all v1 recitations.
const v1 = await db
  .collection('recitations')
  .find({is_active: true})
  .project({
    reciter_info: 1,
    recitation_style: 1,
    surah_info: 1,
    is_full: 1,
    ayahat_range: 1,
    file: 1,
    updated_at: 1,
  })
  .toArray();

// Resolve canonical style name via FK on each row.
for (const d of v1) {
  d._styleName = styleFkToName.get(d.recitation_style?.toString()) ?? '';
}

// Group by (reciter, style, surah).
const groups = new Map();
const KEY = (rec, sty, sur) => `${norm(rec)}::${normStyle(sty)}::${sur}`;
for (const d of v1) {
  const k = KEY(d.reciter_info?.name, d._styleName, d.surah_info?.index);
  if (!groups.has(k)) groups.set(k, []);
  groups.get(k).push(d);
}

// For each group, pick a winner. Prefer is_full=true; else newest updated_at.
const winners = new Map();
const dupRows = [];
for (const [k, docs] of groups) {
  if (docs.length === 0) continue;
  let winner;
  if (docs.length === 1) {
    winner = docs[0];
  } else {
    const fulls = docs.filter(d => d.is_full);
    const pool = fulls.length > 0 ? fulls : docs;
    pool.sort(
      (a, b) => new Date(b.updated_at ?? 0) - new Date(a.updated_at ?? 0),
    );
    winner = pool[0];
    for (const d of docs) {
      dupRows.push({
        reciter: d.reciter_info?.name ?? '',
        style: d._styleName,
        surah: d.surah_info?.index,
        is_full: d.is_full,
        from: d.ayahat_range?.from ?? '',
        to: d.ayahat_range?.to ?? '',
        winner: d._id.toString() === winner._id.toString() ? 'YES' : '',
        file: d.file ?? '',
        updated_at: d.updated_at ?? '',
      });
    }
  }
  winners.set(k, winner);
}

// Join winners against v2 catalog.
const payload = new Map(); // norm(reciter)::norm(rewayat) -> array of {surah, is_full, from?, to?}
const misses = [];
const matches = [];
for (const [k, d] of winners) {
  const recName = d.reciter_info?.name ?? '';
  const styName = d._styleName;
  const surah = d.surah_info?.index;
  const reciterEntry = v2Index.get(norm(recName));
  if (!reciterEntry) {
    misses.push({
      reason: 'reciter not in v2',
      reciter: recName,
      style: styName,
      surah,
      is_full: d.is_full,
    });
    continue;
  }
  let rewayat = reciterEntry.rewayatByStyle.get(normStyle(styName));
  if (!rewayat) {
    misses.push({
      reason: 'rewayat not in v2',
      reciter: recName,
      style: styName,
      surah,
      is_full: d.is_full,
    });
    continue;
  }
  // surah must be in v2 surah_list for the join to be meaningful.
  if (!(rewayat.surah_list ?? []).includes(surah)) {
    misses.push({
      reason: 'surah not in v2 surah_list',
      reciter: recName,
      style: rewayat.name,
      surah,
      is_full: d.is_full,
    });
    continue;
  }
  const key = `${norm(recName)}::${rewayat.id}`;
  if (!payload.has(key))
    payload.set(key, {
      reciter: recName,
      rewayat_id: rewayat.id,
      rewayat_name: rewayat.name,
      surah_metadata: [],
    });
  const entry = {surah, is_full: !!d.is_full};
  if (!d.is_full)
    entry.range = {
      from: d.ayahat_range?.from ?? 0,
      to: d.ayahat_range?.to ?? 0,
    };
  payload.get(key).surah_metadata.push(entry);
  matches.push({
    reciter: recName,
    rewayat: rewayat.name,
    surah,
    is_full: d.is_full,
  });
}

// Stats.
const partialsMatched = matches.filter(m => !m.is_full).length;
const fullsMatched = matches.filter(m => m.is_full).length;
const stats = [
  `v1 recitations (is_active): ${v1.length}`,
  `Unique (reciter, style, surah) cells: ${groups.size}`,
  `Duplicate cells: ${dupRows.length === 0 ? 0 : new Set(dupRows.map(r => `${r.reciter}|${r.style}|${r.surah}`)).size}`,
  `  with conflicting rows (dup-review.csv lines): ${dupRows.length}`,
  `Matches into v2 catalog: ${matches.length}`,
  `  is_full=true: ${fullsMatched}`,
  `  is_full=false: ${partialsMatched}`,
  `Misses: ${misses.length}`,
  `  by reason:`,
];
const missReasons = new Map();
for (const m of misses)
  missReasons.set(m.reason, (missReasons.get(m.reason) ?? 0) + 1);
for (const [r, n] of missReasons) stats.push(`    ${r}: ${n}`);
stats.push(`Reciters x rewayat keys with metadata: ${payload.size}`);

console.log(stats.join('\n'));
writeFileSync(`${OUT}/stats.txt`, stats.join('\n'));

// preview.json — payload grouped by reciter for ops console review.
const previewArr = [...payload.values()].map(p => ({
  ...p,
  surah_metadata: p.surah_metadata.sort((a, b) => a.surah - b.surah),
}));
writeFileSync(`${OUT}/preview.json`, JSON.stringify(previewArr, null, 2));

// dup-review.csv
const dupHeader = 'reciter,style,surah,is_full,from,to,winner,file,updated_at';
const dupCsv = [
  dupHeader,
  ...dupRows.map(r =>
    [
      r.reciter,
      r.style,
      r.surah,
      r.is_full,
      r.from,
      r.to,
      r.winner,
      r.file,
      r.updated_at,
    ]
      .map(v => `"${(v ?? '').toString().replace(/"/g, '""')}"`)
      .join(','),
  ),
].join('\n');
writeFileSync(`${OUT}/dup-review.csv`, dupCsv);

// misses.csv
const missHeader = 'reason,reciter,style,surah,is_full';
const missCsv = [
  missHeader,
  ...misses.map(m =>
    [m.reason, m.reciter, m.style, m.surah, m.is_full]
      .map(v => `"${(v ?? '').toString().replace(/"/g, '""')}"`)
      .join(','),
  ),
].join('\n');
writeFileSync(`${OUT}/misses.csv`, missCsv);

console.log(`\nOutputs in ${OUT}/`);
await client.close();
