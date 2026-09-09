#!/usr/bin/env node
// Sprint 19 — check joinability of v1 recitations against v2 catalog audio URLs.
// Two questions:
//   1. Does v1 ever have multiple recitations for the same (reciter, rewayat, surah)?
//   2. Do the v1 file URLs match anything in the v2 catalog?
import {MongoClient} from 'mongodb';
import {readFileSync} from 'node:fs';

const envText = readFileSync('.env.local', 'utf8');
for (const line of envText.split('\n')) {
  const m = line.match(/^([A-Z_]+)=(.*)$/);
  if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
}

const client = new MongoClient(process.env.MONGO_URL);
await client.connect();
const db = client.db(
  new URL(
    process.env.MONGO_URL.replace(/^mongodb(\+srv)?:\/\//, 'https://'),
  ).pathname.replace(/^\//, ''),
);

// 1. Duplicates: same (reciter_info.name, recitation_style_info.name, surah_info.index)
const dupGroups = await db
  .collection('recitations')
  .aggregate([
    {$match: {is_active: true}},
    {
      $group: {
        _id: {
          reciter: '$reciter_info.name',
          style: '$recitation_style_info.name',
          surah: '$surah_info.index',
        },
        count: {$sum: 1},
        docs: {
          $push: {
            id: '$_id',
            is_full: '$is_full',
            range: '$ayahat_range',
            file: '$file',
          },
        },
      },
    },
    {$match: {count: {$gt: 1}}},
    {$sort: {count: -1}},
  ])
  .toArray();

console.log(
  `Groups with >1 recitation for same (reciter, style, surah): ${dupGroups.length}`,
);
console.log('Sample of 8:');
for (const g of dupGroups.slice(0, 8)) {
  console.log(
    `  ${g._id.reciter} | surah ${g._id.surah} | style "${g._id.style}" — ${g.count} entries:`,
  );
  for (const d of g.docs) {
    console.log(`    is_full=${d.is_full} range=${d.range.from}-${d.range.to}`);
  }
}

// 2. Are partials JUST partials, or are some "full" too within the same surah?
const partialsAndFullsSameSurah = dupGroups.filter(g => {
  const has_full = g.docs.some(d => d.is_full);
  const has_partial = g.docs.some(d => !d.is_full);
  return has_full && has_partial;
});
console.log(
  `\nGroups mixing is_full=true AND is_full=false: ${partialsAndFullsSameSurah.length}`,
);

// 3. By-reciter breakdown for partial entries (so we know who needs review)
const byReciter = await db
  .collection('recitations')
  .aggregate([
    {$match: {is_active: true, is_full: false}},
    {$group: {_id: '$reciter_info.name', n: {$sum: 1}}},
    {$sort: {n: -1}},
  ])
  .toArray();
console.log(`\nReciters with partials, top 20:`);
for (const r of byReciter.slice(0, 20)) {
  console.log(`  ${r._id.padEnd(40)} ${r.n}`);
}

await client.close();
