/**
 * Sprint 11 — Concierge user query.
 *
 * Lists every user in the active migration set (i.e., users with ≥1 favourite)
 * whose social_media_type is NOT 'quran' — i.e., they signed in via Apple,
 * Google, or Facebook directly. These users can't auto-restore in Sprint 11
 * (no provider SDKs wired in v2) and need manual concierge outreach.
 *
 * For each user prints: provider, fav count, email, name, R2 keys.
 *
 * READ-ONLY against prod MongoDB. Idempotent.
 *
 * Usage:
 *   npx tsx scripts/sprint11-concierge-query.ts
 */

import {MongoClient, ObjectId} from 'mongodb';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {resolve} from 'node:path';

function loadEnv(): Record<string, string> {
  const merged: Record<string, string> = {};
  for (const path of ['.env.db', '.env.local']) {
    try {
      const raw = readFileSync(resolve(process.cwd(), path), 'utf8');
      for (const line of raw.split('\n')) {
        if (!line || line.startsWith('#') || !line.includes('=')) continue;
        const i = line.indexOf('=');
        merged[line.slice(0, i).trim()] = line
          .slice(i + 1)
          .trim()
          .replace(/^["']|["']$/g, '');
      }
    } catch {
      /* */
    }
  }
  return merged;
}

function emailHashKey(email: string): string {
  return createHash('sha256').update(email.trim().toLowerCase()).digest('hex');
}

async function main() {
  const env = loadEnv();
  if (!env.MONGO_URL) {
    console.error('Missing MONGO_URL in .env.db / .env.local');
    process.exit(2);
  }

  const client = new MongoClient(env.MONGO_URL, {
    readPreference: 'secondaryPreferred',
  });
  await client.connect();
  const db = client.db();

  const userIds = await db.collection('favourites').distinct('user');
  const objIds = userIds
    .filter(
      (s): s is string => typeof s === 'string' && /^[a-f0-9]{24}$/i.test(s),
    )
    .map(s => new ObjectId(s));
  const passthrough = userIds.filter(
    (s): s is ObjectId => s instanceof ObjectId,
  );
  const allObjIds = [...objIds, ...passthrough];

  const nonQfUsers = await db
    .collection('users')
    .find({
      _id: {$in: allObjIds},
      social_media_type: {$nin: ['quran', null, undefined]},
    })
    .project({
      _id: 1,
      social_media_type: 1,
      email: 1,
      first_name: 1,
      last_name: 1,
      createdAt: 1,
    })
    .toArray();

  console.log(`Non-QF users in active migration set: ${nonQfUsers.length}\n`);

  const rows: Array<{
    provider: string;
    favs: number;
    email: string;
    name: string;
    legacyId: string;
    hash: string;
  }> = [];
  for (const u of nonQfUsers as any[]) {
    const idStr = u._id.toString();
    // Favourites may store user as string OR ObjectId; count both.
    const cStr = await db
      .collection('favourites')
      .countDocuments({user: idStr});
    const cObj = await db
      .collection('favourites')
      .countDocuments({user: u._id});
    const favCount = cStr + cObj;
    if (favCount === 0) continue; // shouldn't happen in active set but guard anyway

    const name =
      [u.first_name, u.last_name].filter(Boolean).join(' ') || '<no name>';
    const email = (u.email || '').toLowerCase();
    rows.push({
      provider: u.social_media_type,
      favs: favCount,
      email: email || '<no-email>',
      name,
      legacyId: idStr,
      hash: email ? emailHashKey(email) : '<no-hash>',
    });
  }

  rows.sort((a, b) => b.favs - a.favs);

  console.log(
    `provider  | favs | email                                       | name                       | legacyId                  | R2 hash key`,
  );
  console.log(
    `----------+------+---------------------------------------------+----------------------------+---------------------------+----------------------------------`,
  );
  for (const r of rows) {
    console.log(
      `${r.provider.padEnd(9)} | ${r.favs.toString().padStart(4)} | ${r.email.padEnd(43)} | ${r.name.padEnd(26)} | ${r.legacyId} | ${r.hash.slice(0, 32)}...`,
    );
  }

  console.log(
    `\nR2 by-legacy-id keys (most reliable for concierge — no email normalization variance):`,
  );
  for (const r of rows) {
    console.log(
      `  https://${env.R2_PUBLIC_HOST || 'pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev'}/migrations/v1/by-legacy-id/${r.legacyId}.json`,
    );
  }

  await client.close();
}

main().catch(err => {
  console.error('FATAL:', err);
  process.exit(1);
});
