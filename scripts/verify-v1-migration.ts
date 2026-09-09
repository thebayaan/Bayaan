/**
 * Sprint 11 (S11.1) — Verifier for the R2 v1 migration set.
 *
 * Reads the manifest from R2, lists migrations/v1/*.json keys, fetches N random
 * samples, validates each against QariahUserStateV1Schema, and reports stats.
 *
 * Usage:
 *   npx tsx scripts/verify-v1-migration.ts [--samples N]
 *     # Default samples=20. Exits 0 on full pass, non-zero on any failure.
 */

import {readFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {
  S3Client,
  ListObjectsV2Command,
  GetObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';
import {QariahUserStateV1Schema} from '../services/userState/schema';

const args = process.argv.slice(2);
const SAMPLES = (() => {
  const i = args.indexOf('--samples');
  if (i === -1) return 20;
  const n = Number(args[i + 1]);
  return Number.isFinite(n) && n > 0 ? n : 20;
})();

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

const env = loadEnv();
const need = (k: string) => {
  if (!env[k]) {
    console.error(`Missing env var: ${k}`);
    process.exit(2);
  }
  return env[k];
};

const r2 = new S3Client({
  region: 'auto',
  endpoint: `https://${need('CF_ACCT_ID')}.r2.cloudflarestorage.com`,
  credentials: {
    accessKeyId: need('CF_ACCESS_ID'),
    secretAccessKey: need('CF_SECRET_KEY'),
  },
  requestHandler: new NodeHttpHandler({
    requestTimeout: 30_000,
    connectionTimeout: 15_000,
  }),
});

const BUCKET = env.CF_MIGRATION_BUCKET || 'qariah-user-migration';

async function getJson<T>(key: string): Promise<T> {
  const resp = await r2.send(new GetObjectCommand({Bucket: BUCKET, Key: key}));
  const body = await resp.Body!.transformToString();
  return JSON.parse(body) as T;
}

async function listAllUserKeys(): Promise<string[]> {
  const keys: string[] = [];
  let continuationToken: string | undefined;
  do {
    const resp = await r2.send(
      new ListObjectsV2Command({
        Bucket: BUCKET,
        Prefix: 'migrations/v1/',
        ContinuationToken: continuationToken,
      }),
    );
    for (const obj of resp.Contents ?? []) {
      if (
        obj.Key &&
        obj.Key.endsWith('.json') &&
        !obj.Key.endsWith('_manifest.json')
      ) {
        keys.push(obj.Key);
      }
    }
    continuationToken = resp.IsTruncated
      ? resp.NextContinuationToken
      : undefined;
  } while (continuationToken);
  return keys;
}

async function main() {
  console.log('Listing R2 keys...');
  const t0 = Date.now();
  const userKeys = await listAllUserKeys();
  console.log(`  found ${userKeys.length} user JSONs in ${Date.now() - t0}ms`);

  console.log('Fetching manifest...');
  let manifest: any;
  try {
    manifest = await getJson('migrations/v1/_manifest.json');
    console.log(`  manifest.extractedAt: ${manifest.extractedAt}`);
    console.log(
      `  manifest.stats.usersUploaded: ${manifest.stats.usersUploaded}`,
    );
  } catch (err: any) {
    console.error(
      `  ✗ manifest missing or unreadable: ${err.name}: ${err.message}`,
    );
    process.exit(3);
  }

  console.log(
    `\nValidating ${Math.min(SAMPLES, userKeys.length)} random samples against zod schema...`,
  );

  const shuffled = [...userKeys].sort(() => Math.random() - 0.5);
  const sample = shuffled.slice(0, SAMPLES);

  const stats = {
    pass: 0,
    fail: 0,
    totalFavoritesAcrossSamples: 0,
    samplesWithSlugMisses: 0,
    samplesWithRecitationSurahMisses: 0,
  };
  const failures: Array<{key: string; reason: string}> = [];

  for (const key of sample) {
    try {
      const doc = await getJson(key);
      const parsed = QariahUserStateV1Schema.safeParse(doc);
      if (!parsed.success) {
        stats.fail++;
        failures.push({
          key,
          reason: parsed.error.issues
            .slice(0, 2)
            .map(i => `${i.path.join('.')}: ${i.message}`)
            .join('; '),
        });
        continue;
      }
      const d = parsed.data;
      stats.pass++;
      stats.totalFavoritesAcrossSamples +=
        d.favorites.reciters.length +
        d.favorites.surahs.length +
        d.favorites.recitations.length;
      if (
        d.favorites.reciters.some(r => !r.slug) ||
        d.favorites.recitations.some(r => !r.reciterSlug)
      ) {
        stats.samplesWithSlugMisses++;
      }
      if (d.favorites.recitations.some(r => r.surahNumber === null)) {
        stats.samplesWithRecitationSurahMisses++;
      }
    } catch (err: any) {
      stats.fail++;
      failures.push({key, reason: `fetch/parse: ${err.name}: ${err.message}`});
    }
  }

  console.log('\n── VERIFICATION RESULTS ──');
  console.log(JSON.stringify(stats, null, 2));
  if (failures.length) {
    console.log('\nFAILURES:');
    for (const f of failures.slice(0, 10))
      console.log(`  ${f.key.slice(-20)}: ${f.reason}`);
  }

  console.log(
    `\n${stats.fail === 0 ? '✓' : '✗'} ${stats.pass}/${stats.pass + stats.fail} samples passed schema validation`,
  );
  process.exit(stats.fail === 0 ? 0 : 4);
}

main().catch(err => {
  console.error('FATAL:', err);
  process.exit(1);
});
