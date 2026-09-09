#!/usr/bin/env node
/**
 * Sprint 19 — apply v1 recitations backfill to assets/data/catalog.json.
 *
 * Reads $TMPDIR/sprint-19-backfill/preview.json (produced by the audit script)
 * and writes `surah_metadata: SurahMetadata[]` onto each matched Rewayat in
 * the local catalog. Idempotent — running twice yields the same output.
 *
 * Run order: audit → review → apply → upload (scripts/upload-catalog.mjs).
 */
import {readFileSync, writeFileSync} from 'node:fs';
import * as os from 'node:os';
import * as path from 'node:path';

// Temp files honour TMPDIR via os.tmpdir(); a hardcoded /tmp is world-writable
// and is denied under the agent sandbox.
const OUT = path.join(os.tmpdir(), 'sprint-19-backfill');
const preview = JSON.parse(
  readFileSync(path.join(OUT, 'preview.json'), 'utf8'),
);
const catalog = JSON.parse(readFileSync('assets/data/catalog.json', 'utf8'));

// Index preview by rewayat_id for O(1) lookup.
const previewByRewayatId = new Map(preview.map((p) => [p.rewayat_id, p]));

let touchedReciters = 0;
let touchedRewayat = 0;
let totalSurahMetadata = 0;
let totalPartial = 0;

for (const reciter of catalog) {
  let reciterTouched = false;
  for (const rewayat of reciter.rewayat ?? []) {
    const p = previewByRewayatId.get(rewayat.id);
    if (!p) continue;
    rewayat.surah_metadata = p.surah_metadata.slice().sort((a, b) => a.surah - b.surah);
    touchedRewayat++;
    reciterTouched = true;
    totalSurahMetadata += rewayat.surah_metadata.length;
    totalPartial += rewayat.surah_metadata.filter((m) => !m.is_full).length;
  }
  if (reciterTouched) touchedReciters++;
}

writeFileSync('assets/data/catalog.json', JSON.stringify(catalog, null, 2) + '\n');
console.log(`Reciters touched:     ${touchedReciters}`);
console.log(`Rewayat touched:      ${touchedRewayat}`);
console.log(`surah_metadata rows:  ${totalSurahMetadata}`);
console.log(`  is_full=false:      ${totalPartial}`);
console.log(`\nWrote assets/data/catalog.json`);
