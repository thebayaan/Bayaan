#!/usr/bin/env node
// Sprint 19 — full-collection stats on v1 recitations completeness.
import {MongoClient} from 'mongodb';
import {readFileSync} from 'node:fs';

const envText = readFileSync('.env.local', 'utf8');
for (const line of envText.split('\n')) {
  const m = line.match(/^([A-Z_]+)=(.*)$/);
  if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
}

const client = new MongoClient(process.env.MONGO_URL, {
  serverSelectionTimeoutMS: 10000,
});
await client.connect();
const db = client.db(
  new URL(
    process.env.MONGO_URL.replace(/^mongodb(\+srv)?:\/\//, 'https://'),
  ).pathname.replace(/^\//, ''),
);

const c = db.collection('recitations');
const total = await c.countDocuments({});
const active = await c.countDocuments({is_active: true});
const full = await c.countDocuments({is_full: true});
const partial = await c.countDocuments({is_full: false});
const fullActive = await c.countDocuments({is_active: true, is_full: true});
const partialActive = await c.countDocuments({is_active: true, is_full: false});
const partialWithRange = await c.countDocuments({
  is_full: false,
  $or: [{'ayahat_range.from': {$gt: 0}}, {'ayahat_range.to': {$gt: 0}}],
});

console.log(`Total recitations:        ${total}`);
console.log(`  is_active=true:         ${active}`);
console.log(`  is_full=true:           ${full}  (active: ${fullActive})`);
console.log(`  is_full=false:          ${partial}  (active: ${partialActive})`);
console.log(`    with nonzero range:   ${partialWithRange}`);

// Sample 5 partial recitations to see the range patterns
console.log('\n=== Sample partial recitations ===');
const partials = await c
  .find({is_active: true, is_full: false})
  .limit(8)
  .toArray();
for (const r of partials) {
  console.log(
    `${r.reciter_info?.name ?? '?'} | ${r.surah} (${r.surah_info?.index}) | ${
      r.recitation_style_info?.name ?? '?'
    } | ayahat ${r.ayahat_range?.from}-${r.ayahat_range?.to}`,
  );
}

// Reciter coverage: how many unique reciters have any partial?
const recitersWithPartial = await c.distinct('reciter', {
  is_active: true,
  is_full: false,
});
console.log(
  `\nUnique reciters with at least one partial: ${recitersWithPartial.length}`,
);

// How many of the v1 recitations correspond to reciters that exist in v2 catalog?
// Read v2 catalog
const catalog = JSON.parse(readFileSync('assets/data/catalog.json', 'utf8'));
const v2NamesLower = new Set(
  catalog.map(r => (r.name ?? '').toLowerCase().trim()),
);
console.log(`\nv2 catalog reciters: ${v2NamesLower.size}`);

const v1AllNames = await c.distinct('reciter_info.name', {is_active: true});
console.log(`v1 active recitation reciters: ${v1AllNames.length}`);

const overlap = v1AllNames.filter(n =>
  v2NamesLower.has((n ?? '').toLowerCase().trim()),
);
console.log(`Overlap (exact-name match): ${overlap.length}`);

const missingFromV2 = v1AllNames.filter(
  n => !v2NamesLower.has((n ?? '').toLowerCase().trim()),
);
console.log(
  `In v1 but not v2 (name-mismatch or dropped): ${missingFromV2.length}`,
);
if (missingFromV2.length > 0 && missingFromV2.length < 40) {
  console.log('  ', missingFromV2.join(' | '));
}

await client.close();
