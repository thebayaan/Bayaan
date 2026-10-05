#!/usr/bin/env node
/**
 * Sprint 28 — publish a MEDIA-NATIVE catalog mirror so the beta builds (and,
 * at cutover, prod) read a catalog whose asset URLs already point at the
 * Cloudflare media proxy (`media.qariah-storage.xyz`) — "fully representative
 * of the final endpoints," with no runtime seam rewrite and no legacy-host
 * fetch left anywhere in the path.
 *
 * WHY a separate namespace (`catalog/media/*`) instead of rewriting the shared
 * `catalog/catalog-v1.json`:
 *   - The shared catalog is read by BOTH prod (default-off, must stay OFF the
 *     unproven proxy during the soak) and the media-beta build. Rewriting it to
 *     media URLs would drag prod onto the proxy. So we mirror into a beta-only
 *     namespace that only the beta build's EXPO_PUBLIC_CATALOG_URL points at.
 *   - The shared catalog stays the source of truth; this is a derived mirror.
 *
 * WHAT it writes (mirror of the live shared catalog, hosts rewritten):
 *   catalog/media/catalog-v1.json          (no-cache)   — live media mirror
 *   catalog/media/history/v{N}.json        (immutable)  — versioned snapshot
 *   catalog/media/catalog-version.json     (no-cache)   — {version, url→media history}
 *
 * The version number TRACKS the shared catalog's version (read from
 * catalog/catalog-version.json) so the beta's version-poll sees the same N and
 * the media mirror never "leads" the real catalog. Idempotent: re-running with
 * an unchanged shared catalog re-emits byte-identical media blobs. Safe to run
 * daily (cron) to avoid drift during the soak.
 *
 * Does NOT touch the shared catalog, the shared audit log, or the bundled
 * assets/data/catalog.json. Pure additive mirror in the `catalog/media/`
 * prefix.
 *
 * Run from the sprint worktree with .env.local sourced:
 *   set -a; source .env.local; set +a; node scripts/publish-media-catalog.mjs
 *   ( --dry-run to preview without writing )
 */
import {S3Client, PutObjectCommand, GetObjectCommand} from '@aws-sdk/client-s3';

const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
  console.error('Missing CF_* env vars (source .env.local first)');
  process.exit(1);
}
const LEGACY_HOST =
  process.env.EXPO_PUBLIC_ASSET_LEGACY_HOST ?? 'new.qariah-storage.xyz';
const MEDIA_HOST =
  process.env.EXPO_PUBLIC_ASSET_PROXY_HOST ?? 'media.qariah-storage.xyz';
const DRY_RUN = process.argv.includes('--dry-run');

const s3 = new S3Client({
  region: 'auto',
  endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
  credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
});

async function getJSON(key) {
  const r = await s3.send(new GetObjectCommand({Bucket: CF_BUCKET, Key: key}));
  return JSON.parse(await r.Body.transformToString('utf-8'));
}
async function put(key, body, contentType, cacheControl) {
  if (DRY_RUN) {
    console.log(
      `  [dry-run] PUT ${key} (${body.length} bytes, ${cacheControl})`,
    );
    return;
  }
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: key,
      Body: body,
      ContentType: contentType,
      CacheControl: cacheControl,
    }),
  );
}

const legacyPrefix = `https://${LEGACY_HOST}/`;
const mediaPrefix = `https://${MEDIA_HOST}/`;
function toMedia(url) {
  return typeof url === 'string' && url.startsWith(legacyPrefix)
    ? mediaPrefix + url.slice(legacyPrefix.length)
    : url;
}

// ── source: the live shared catalog + its version ─────────────────────────────
const reciters = await getJSON('catalog/catalog-v1.json');
if (!Array.isArray(reciters))
  throw new Error('shared catalog is not a bare array');

const sharedVersionDoc = await getJSON('catalog/catalog-version.json').catch(
  () => ({
    version: 0,
  }),
);
const version = sharedVersionDoc.version ?? 0;

// ── rewrite asset hosts: legacy → media (image_url + rewayat.server) ──────────
let rewritten = 0;
const mediaReciters = reciters.map(r => {
  const out = {...r};
  if (toMedia(r.image_url) !== r.image_url) {
    out.image_url = toMedia(r.image_url);
    rewritten++;
  }
  if (Array.isArray(r.rewayat)) {
    out.rewayat = r.rewayat.map(rw => {
      const nextServer = toMedia(rw.server);
      if (nextServer !== rw.server) rewritten++;
      return {...rw, server: nextServer};
    });
  }
  return out;
});

const remainingLegacy = JSON.stringify(mediaReciters).includes(
  legacyPrefix.replace(/\/$/, ''),
);
console.log(`Source: ${reciters.length} reciters @ shared catalog v${version}`);
console.log(`Rewrote ${rewritten} asset URL(s) ${LEGACY_HOST} → ${MEDIA_HOST}`);
console.log(
  `Any legacy host left in media mirror? ${remainingLegacy ? 'YES ⚠️' : 'no ✓'}`,
);

// ── write the media-namespaced mirror (3 keys) ────────────────────────────────
const body = JSON.stringify(mediaReciters, null, 2);

await put(
  'catalog/media/catalog-v1.json',
  body,
  'application/json',
  'no-cache, max-age=0',
);
console.log(`PUT catalog/media/catalog-v1.json (${body.length} bytes)`);

const historyKey = `catalog/media/history/v${version}.json`;
await put(
  historyKey,
  body,
  'application/json',
  'public, max-age=31536000, immutable',
);
console.log(`PUT ${historyKey}`);

const mediaVersionDoc = {
  version,
  updated_at: sharedVersionDoc.updated_at ?? new Date().toISOString(),
  // No actor field: this doc is public. The actor goes only to the private
  // audit log in qariah-backups.
  url: `${mediaPrefix}${historyKey}`, // media host — beta reads this, no legacy fetch
  mirror_of: 'catalog/catalog-v1.json',
  note: 'Sprint 28 media-native mirror for asset-proxy beta soak. Derived; not authoritative.',
};
await put(
  'catalog/media/catalog-version.json',
  JSON.stringify(mediaVersionDoc, null, 2),
  'application/json',
  'no-cache, max-age=0',
);
console.log(
  `PUT catalog/media/catalog-version.json → v${version} (url → ${MEDIA_HOST})`,
);

console.log(
  DRY_RUN
    ? '\n[dry-run] no writes performed.'
    : `\nDone. Media-native catalog live at ${mediaPrefix}catalog/media/catalog-v1.json`,
);
