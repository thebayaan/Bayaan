#!/usr/bin/env node
// One-shot audit (Sprint 19 ad-hoc): find v1 recitation-content collection + sample its shape.
import {MongoClient} from 'mongodb';
import {readFileSync} from 'node:fs';

const envText = readFileSync('.env.local', 'utf8');
for (const line of envText.split('\n')) {
  const m = line.match(/^([A-Z_]+)=(.*)$/);
  if (m && !process.env[m[1]]) process.env[m[1]] = m[2];
}

const MONGO_URL = process.env.MONGO_URL;
if (!MONGO_URL) {
  console.error('MONGO_URL missing');
  process.exit(1);
}

const client = new MongoClient(MONGO_URL, {serverSelectionTimeoutMS: 10000});
await client.connect();
const dbName = new URL(
  MONGO_URL.replace(/^mongodb(\+srv)?:\/\//, 'https://'),
).pathname.replace(/^\//, '');
const db = client.db(dbName);
console.log(`Connected to db: ${dbName}\n`);

const colls = await db.listCollections().toArray();
console.log('=== Collections ===');
for (const c of colls) {
  const n = await db.collection(c.name).estimatedDocumentCount();
  console.log(`  ${c.name.padEnd(40)} ~${n}`);
}
console.log();

const candidates = colls
  .map(c => c.name)
  .filter(n => /recit|surah|sura|ayah|reciter|track|audio/i.test(n));

for (const cn of candidates) {
  console.log(`\n=== Sample from "${cn}" ===`);
  const sample = await db.collection(cn).find({}).limit(2).toArray();
  for (const doc of sample) {
    console.log(
      JSON.stringify(doc, null, 2).split('\n').slice(0, 80).join('\n'),
    );
    console.log('---');
  }
  const keys = new Map();
  const docs = await db.collection(cn).find({}).limit(500).toArray();
  for (const d of docs) {
    for (const k of Object.keys(d)) {
      keys.set(k, (keys.get(k) ?? 0) + 1);
    }
  }
  console.log(`\nField frequency (n=${docs.length}):`);
  const interesting = [...keys.entries()]
    .sort((a, b) => b[1] - a[1])
    .filter(([k]) =>
      /compl|partial|range|from|to|start|end|ayah|verse|full/i.test(k),
    );
  if (interesting.length === 0) {
    console.log('  (no obvious completeness/range fields)');
    console.log('  all keys:', [...keys.keys()].join(', '));
  } else {
    for (const [k, n] of interesting)
      console.log(`  ${k}: ${n}/${docs.length}`);
    console.log('  all keys:', [...keys.keys()].join(', '));
  }
}

await client.close();
