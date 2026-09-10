/**
 * Mirror audio for the 4 Sprint-14 translation reciters from api-v3 (the
 * canonical source) to Cloudflare R2 under Qariah's canonical layout
 * (`reciters/{slug}/{narration}/{NNN}.mp3`).
 *
 * Why this is its own script (separate from `migrate-v3-to-r2.ts`):
 * - The 4 reciters were added via `scripts/add-missing-reciters.mjs` in
 *   Sprint 14 round 3 — directly by api-v3 `_id` (bypassing the catalog
 *   builder). Their catalog `server` URLs were stamped at the Wasabi
 *   bucket but those URLs 403 (Wasabi access was removed during Sprint 2
 *   R2 migration; see CLAUDE.md memory note). TECH_DEBT #61.
 * - `migrate-v3-to-r2.ts` looks up reciters by name; this script knows
 *   the v3 `_id`s directly (from add-missing-reciters.mjs:46-76), so it
 *   skips the name-search step entirely.
 *
 * Audio source: api-v3 GET /api/reciters/{v3Id}/recitations returns each
 * recitation with a `.file` URL pointing at the actual S3-hosted MP3 bytes
 * (different bucket than the catalog `server` field — the .file URLs
 * work; the `server` URLs don't).
 *
 * Targets:
 *   - Maryam from Elgo Academy (675dd66a99c8e4ff24d2a64d) — Spanish, 114 surahs
 *   - Ameera Al-Mutawakil      (67b4b95699c8e4ff24261910) — English, 56 surahs
 *   - Hayrunnisa Yengilmes     (697a2d125456d068749b8705) — Hafs,    25 surahs
 *   - Elizaveta Skulskaia      (6996342d17aad13eac88896f) — Russian, 17 surahs
 * Total: ~212 MP3 files (~600-700 MB).
 *
 * Usage:
 *   npx tsx scripts/migrate-translation-reciters-to-r2.ts            # dry run (default)
 *   npx tsx scripts/migrate-translation-reciters-to-r2.ts --apply    # actually upload + rewrite catalog
 *   npx tsx scripts/migrate-translation-reciters-to-r2.ts --apply --slug ameera-al-mutawakil
 *   npx tsx scripts/migrate-translation-reciters-to-r2.ts --apply --skip-existing
 *
 * Side-effect on --apply:
 *   1. Each surah uploaded to R2 at `reciters/{slug}/{narration-slug}/{NNN}.mp3`.
 *   2. `assets/data/catalog.json` rewritten with new R2 `server` URLs.
 *   3. Follow-up (printed in the summary):
 *      - `node scripts/upload-catalog.mjs` to publish the rewritten catalog to R2.
 *      - Bump `DATA_VERSION` in `services/dataService.ts` (Sprint 14 standing rule).
 *
 * Idempotency: --skip-existing HEADs R2 first; existing uploads skip.
 * Catalog rewrites are deterministic — re-running with the catalog already
 * pointing at R2 is a no-op.
 *
 * Closes TECH_DEBT #61. Tracked in DIVERGENCE_LEDGER.md (Sprint 14 round-3 row).
 */

import * as fs from 'fs';
import * as path from 'path';
import {
  S3Client,
  PutObjectCommand,
  HeadObjectCommand,
} from '@aws-sdk/client-s3';
import {NodeHttpHandler} from '@smithy/node-http-handler';

// ─── Env ─────────────────────────────────────────────────────────────────────

interface Env {
  CF_ACCT_ID: string;
  CF_ACCESS_ID: string;
  CF_SECRET_KEY: string;
  CF_BUCKET: string;
  QARIAH_API_TOKEN: string;
}

function loadEnv(): Env {
  const envPath = path.join(__dirname, '..', '.env.local');
  const env: Record<string, string> = {};
  if (fs.existsSync(envPath)) {
    const text = fs.readFileSync(envPath, 'utf8');
    for (const raw of text.split(/\r?\n/)) {
      const line = raw.trim();
      if (!line || line.startsWith('#') || line.startsWith('--')) continue;
      const m = line.match(/^([A-Z0-9_]+)\s*[:=]\s*(.+)$/);
      if (m) env[m[1]] = m[2].trim();
    }
  }
  const get = (k: string, fallback?: string): string => {
    const v = process.env[k] ?? env[k] ?? fallback;
    if (!v) throw new Error(`Missing env var: ${k}`);
    return v;
  };
  return {
    CF_ACCT_ID: get('CF_ACCT_ID'),
    CF_ACCESS_ID: get('CF_ACCESS_ID'),
    CF_SECRET_KEY: get('CF_SECRET_KEY'),
    CF_BUCKET: get('CF_BUCKET'),
    QARIAH_API_TOKEN: get('QARIAH_API_TOKEN', 'Qariah-APP'),
  };
}

// ─── Targets (v3 IDs known from scripts/add-missing-reciters.mjs) ──────────

const R2_BASE = 'https://new.qariah-storage.xyz';

interface Target {
  slug: string;
  v3Id: string;
  /** Match against api-v3 `recitation_style.name`. */
  styleName: string;
}

const TARGETS: readonly Target[] = [
  {
    slug: 'maryam-elgo-academy',
    v3Id: '675dd66a99c8e4ff24d2a64d',
    styleName: 'Spanish Translation',
  },
  {
    slug: 'ameera-al-mutawakil',
    v3Id: '67b4b95699c8e4ff24261910',
    styleName: 'English Translation',
  },
  {
    slug: 'hayrunnisa-yengilmes',
    v3Id: '697a2d125456d068749b8705',
    styleName: "Hafs 'an 'Asim",
  },
  {
    slug: 'elizaveta-skulskaia',
    v3Id: '6996342d17aad13eac88896f',
    styleName: 'Russian Translation',
  },
];

const TARGET_SLUGS = new Set(TARGETS.map(t => t.slug));

// ─── Catalog parsing ─────────────────────────────────────────────────────

interface CatalogRewayat {
  id: string;
  reciter_id: string;
  name: string;
  style: string;
  server: string;
  surah_total: number;
  surah_list: number[];
}

interface CatalogReciter {
  id: string;
  slug: string;
  name: string;
  rewayat: CatalogRewayat[];
  [k: string]: unknown;
}

function slugifyNarration(name: string): string {
  return name
    .toLowerCase()
    .trim()
    .replace(/['']/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
}

// ─── api-v3 client ────────────────────────────────────────────────────────

const V3_BASE = 'https://api.v3.qariah.app/api';

interface V3Recitation {
  _id: string;
  file: string;
  surah: string;
  surah_info?: {index: number};
  recitation_style?: {name: string};
}

async function fetchV3Recitations(
  v3Id: string,
  token: string,
): Promise<V3Recitation[]> {
  const PAGE_SIZE = 100;
  const all: V3Recitation[] = [];
  for (let page = 1; page <= 10; page++) {
    const res = await fetch(
      `${V3_BASE}/reciters/${v3Id}/recitations?limit=${PAGE_SIZE}&page=${page}`,
      {headers: {'Api-Access-Token': token}},
    );
    if (!res.ok) {
      throw new Error(`v3 /reciters/${v3Id}/recitations HTTP ${res.status}`);
    }
    const body = (await res.json()) as {
      success?: {data?: V3Recitation[] | {items?: V3Recitation[]}};
      error?: unknown;
    };
    if (body.error) throw new Error(`v3 error: ${JSON.stringify(body.error)}`);
    const data = body.success?.data;
    const items: V3Recitation[] = Array.isArray(data)
      ? data
      : ((data as {items?: V3Recitation[]} | undefined)?.items ?? []);
    all.push(...items);
    if (items.length < PAGE_SIZE) break;
  }
  // Dedup by (styleName, surahIndex) — keep first.
  const seen = new Set<string>();
  const out: V3Recitation[] = [];
  for (const r of all) {
    const idx = r.surah_info?.index;
    if (!idx) continue;
    const key = `${r.recitation_style?.name ?? ''}::${idx}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(r);
  }
  return out;
}

// ─── R2 client ────────────────────────────────────────────────────────────

function r2Client(env: Env): S3Client {
  return new S3Client({
    region: 'auto',
    endpoint: `https://${env.CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {
      accessKeyId: env.CF_ACCESS_ID,
      secretAccessKey: env.CF_SECRET_KEY,
    },
    requestHandler: new NodeHttpHandler({
      requestTimeout: 60_000,
      connectionTimeout: 30_000,
    }),
  });
}

async function r2KeyExists(
  client: S3Client,
  bucket: string,
  key: string,
): Promise<boolean> {
  try {
    await client.send(new HeadObjectCommand({Bucket: bucket, Key: key}));
    return true;
  } catch (err) {
    const code =
      (err as {$metadata?: {httpStatusCode?: number}}).$metadata
        ?.httpStatusCode ?? 0;
    if (code === 404) return false;
    throw err;
  }
}

async function uploadBuffer(
  client: S3Client,
  bucket: string,
  key: string,
  body: Buffer,
): Promise<void> {
  await client.send(
    new PutObjectCommand({
      Bucket: bucket,
      Key: key,
      Body: body,
      ContentType: 'audio/mpeg',
    }),
  );
}

// ─── Magic-byte sniff (defensive — copy of Sprint 3 hardening) ──────────

function isMp3(buf: Buffer): boolean {
  if (buf.length < 4) return false;
  if (buf[0] === 0x49 && buf[1] === 0x44 && buf[2] === 0x33) return true; // ID3v2
  if (buf[0] === 0xff && (buf[1] & 0xe0) === 0xe0) return true; // MPEG frame sync
  return false;
}

// ─── Fetch with retry ────────────────────────────────────────────────────

async function fetchBytesWithRetry(url: string, attempts = 3): Promise<Buffer> {
  let lastErr: unknown;
  for (let i = 0; i < attempts; i++) {
    try {
      const res = await fetch(url);
      if (!res.ok) {
        throw new Error(`${res.status} ${res.statusText}`);
      }
      const ab = await res.arrayBuffer();
      return Buffer.from(ab);
    } catch (err) {
      lastErr = err;
      const wait = 1000 * Math.pow(2, i);
      await new Promise(r => setTimeout(r, wait));
    }
  }
  throw new Error(
    `fetch failed after ${attempts} attempts: ${url} — ${lastErr}`,
  );
}

// ─── CLI ─────────────────────────────────────────────────────────────────

function pad3(n: number): string {
  return String(n).padStart(3, '0');
}

async function main() {
  const args = process.argv.slice(2);
  const apply = args.includes('--apply');
  const skipExisting = args.includes('--skip-existing');
  const slugIdx = args.indexOf('--slug');
  const slugFilter = slugIdx >= 0 ? args[slugIdx + 1] : undefined;

  console.log(
    `[plan] mode=${apply ? 'APPLY' : 'DRY-RUN'} skipExisting=${skipExisting} slugFilter=${slugFilter ?? '(none)'}\n`,
  );

  const env = loadEnv();
  const client = apply ? r2Client(env) : null;

  const catalogPath = path.join(
    __dirname,
    '..',
    'assets',
    'data',
    'catalog.json',
  );
  const catalog = JSON.parse(
    fs.readFileSync(catalogPath, 'utf8'),
  ) as CatalogReciter[];

  const filteredTargets = TARGETS.filter(
    t => !slugFilter || t.slug === slugFilter,
  );

  if (!filteredTargets.length) {
    console.log('No targets match the filter.');
    return;
  }

  let uploaded = 0;
  let skipped = 0;
  let invalidFormat = 0;
  let failed = 0;
  let dryRunCount = 0;

  for (const target of filteredTargets) {
    const reciter = catalog.find(r => r.slug === target.slug);
    if (!reciter) {
      console.log(`[warn] ${target.slug} not in catalog; skipping`);
      continue;
    }
    const rewayat = reciter.rewayat.find(r => r.name === target.styleName);
    if (!rewayat) {
      console.log(
        `[warn] ${target.slug}: rewayat "${target.styleName}" not in catalog; skipping`,
      );
      continue;
    }
    const narrationSlug = slugifyNarration(rewayat.name);
    const targetServer = `${R2_BASE}/reciters/${target.slug}/${narrationSlug}`;

    console.log(
      `\n[transfer] ${reciter.name} / ${rewayat.name} → ${targetServer}`,
    );
    console.log(
      `  v3Id: ${target.v3Id}, expected surahs: ${rewayat.surah_list.filter(n => n !== null).length}`,
    );

    let recitations: V3Recitation[];
    try {
      recitations = await fetchV3Recitations(target.v3Id, env.QARIAH_API_TOKEN);
    } catch (err) {
      console.log(`  [error] api-v3 fetch failed: ${err}`);
      failed += rewayat.surah_list.filter(n => n !== null).length;
      continue;
    }

    // Filter to matching style.
    const matching = recitations.filter(
      r => r.recitation_style?.name === target.styleName,
    );
    console.log(
      `  v3 returned ${recitations.length} total, ${matching.length} matching style`,
    );

    if (!matching.length) {
      console.log(
        `  [error] no v3 recitations matched style="${target.styleName}"; check styleName`,
      );
      failed += rewayat.surah_list.filter(n => n !== null).length;
      continue;
    }

    // Plan per-surah uploads.
    const wantedSurahs = new Set(
      rewayat.surah_list.filter((n): n is number => typeof n === 'number'),
    );

    for (const rec of matching) {
      const surah = rec.surah_info?.index;
      if (!surah || !wantedSurahs.has(surah)) continue;

      const filename = `${pad3(surah)}.mp3`;
      const r2Key = `reciters/${target.slug}/${narrationSlug}/${filename}`;

      if (!apply) {
        process.stdout.write('.');
        dryRunCount++;
        continue;
      }

      try {
        if (
          skipExisting &&
          (await r2KeyExists(client!, env.CF_BUCKET, r2Key))
        ) {
          process.stdout.write('s');
          skipped++;
          continue;
        }

        const buf = await fetchBytesWithRetry(rec.file);
        if (!isMp3(buf)) {
          console.log(
            `\n  [warn] non-MP3 source for surah ${surah} (${buf.length} bytes); skipping`,
          );
          invalidFormat++;
          continue;
        }
        await uploadBuffer(client!, env.CF_BUCKET, r2Key, buf);
        process.stdout.write('+');
        uploaded++;
      } catch (err) {
        console.log(`\n  [error] surah ${surah}: ${err}`);
        failed++;
      }
    }
    console.log('');
  }

  if (!apply) {
    console.log(
      `\nDry run complete. ${dryRunCount} surahs would be transferred.`,
    );
    console.log('Re-run with --apply to actually transfer + rewrite catalog.');
    return;
  }

  // Rewrite catalog.json with R2 URLs.
  console.log('\n[catalog] rewriting server URLs for target reciters...');
  let rewrites = 0;
  for (const reciter of catalog) {
    if (!TARGET_SLUGS.has(reciter.slug)) continue;
    if (slugFilter && reciter.slug !== slugFilter) continue;
    for (const rewayat of reciter.rewayat) {
      const narrationSlug = slugifyNarration(rewayat.name);
      const newServer = `${R2_BASE}/reciters/${reciter.slug}/${narrationSlug}`;
      if (rewayat.server !== newServer) {
        rewayat.server = newServer;
        rewrites++;
      }
    }
  }
  if (rewrites > 0) {
    fs.writeFileSync(catalogPath, JSON.stringify(catalog, null, 2) + '\n');
    console.log(`[catalog] rewrote ${rewrites} server URL(s).`);
  } else {
    console.log('[catalog] no rewrites needed (already pointing at R2).');
  }

  console.log(
    `\n[summary] uploaded=${uploaded} skipped=${skipped} invalidFormat=${invalidFormat} failed=${failed} catalogRewrites=${rewrites}`,
  );
  console.log('\nNext steps (run manually):');
  console.log(
    '  1) node scripts/upload-catalog.mjs   # publish rewritten catalog.json to R2',
  );
  console.log(
    '  2) Bump DATA_VERSION in services/dataService.ts to invalidate AsyncStorage caches',
  );
  console.log(
    '  3) Verify: scripts/verify-catalog-urls.ts (HEAD-200 + magic-byte sniff)',
  );
  if (failed > 0) {
    console.log(
      `\nNOTE: ${failed} surahs failed to transfer. Re-run with --skip-existing to retry.`,
    );
    process.exit(1);
  }
}

main().catch(err => {
  console.error(err);
  process.exit(1);
});
