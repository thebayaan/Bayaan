// @ai-start
/**
 * Upload assets/data/catalog.json to the catalog bucket at
 * catalog/catalog-v1.json, so that the live-update path (branding.liveUrl)
 * has a catalog to fetch.
 *
 * WARNING (TECH_DEBT #298): this script writes ONE key. The ops console
 * writes four keys for each change: the live catalog, a history snapshot, the
 * version pointer and an audit line (hard-rule #14). This script adds no
 * history version, does not change the pointer and writes no audit line.
 * To change the live catalog, use
 *   node scripts/catalog-r2-mutate.mjs --transform=<module> --dry-run
 * and read the live catalog first with
 *   node scripts/sync-bundled-catalog.mjs --check
 *
 * The guard: before it writes, the script reads the live catalog and the
 * version pointer, and it refuses to replace a live catalog that differs
 * from the bundle. The decision is in scripts/lib/catalog-live-guard.mjs. To
 * overwrite anyway, add --force-overwrite-live. The refusal text names the
 * live version and the history version that the bundle equals.
 *
 * Usage (from the repository root, with .env.local sourced):
 *   set -a; source .env.local; set +a
 *   node scripts/upload-catalog.mjs --dry-run
 *   node scripts/upload-catalog.mjs [--force-overwrite-live]
 *
 * The write is conditional: If-Match with the ETag that the script read, or
 * If-None-Match when no live catalog exists. A write by another party after
 * the read makes the PUT fail.
 *
 * Env: CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET.
 *
 * Exit codes:
 *   0  uploaded, or a dry run, or the live catalog already equals the bundle
 *   1  refused by the guard, bad input, or an error
 */
import {S3Client, GetObjectCommand, PutObjectCommand} from '@aws-sdk/client-s3';
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {
  FORCE_FLAG,
  decideCatalogOverwrite,
  findBundleVersion,
  reciterList,
} from './lib/catalog-live-guard.mjs';

const REPO_ROOT = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
);
const BUNDLE_PATH = path.join(REPO_ROOT, 'assets', 'data', 'catalog.json');
const KEY = 'catalog/catalog-v1.json';
const VERSION_KEY = 'catalog/catalog-version.json';
const DRY_RUN_FLAG = '--dry-run';

function fail(message) {
  console.error(`upload-catalog: ${message}`);
  process.exit(1);
}

function parseOrNull(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

async function main() {
  const args = process.argv.slice(2);
  const unknown = args.filter(a => a !== FORCE_FLAG && a !== DRY_RUN_FLAG);
  // A mistyped --dry-run must not turn into a real write.
  if (unknown.length > 0) {
    fail(
      `unknown argument: ${unknown.join(' ')}. Use ${DRY_RUN_FLAG} or ${FORCE_FLAG}`,
    );
  }
  const force = args.includes(FORCE_FLAG);
  const dryRun = args.includes(DRY_RUN_FLAG);

  const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
  if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
    fail('Missing CF_* env vars');
  }

  const body = readFileSync(BUNDLE_PATH);
  const sha256 = createHash('sha256').update(body).digest('hex');
  const bundle = parseOrNull(body.toString('utf-8'));
  if (!Array.isArray(bundle)) {
    fail(`${BUNDLE_PATH} is not a JSON array of reciters`);
  }

  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  });

  // One object: its text and ETag, or null when the key does not exist.
  const getText = async key => {
    try {
      const r = await s3.send(
        new GetObjectCommand({Bucket: CF_BUCKET, Key: key}),
      );
      return {text: await r.Body.transformToString('utf-8'), etag: r.ETag};
    } catch (error) {
      if (
        error?.name === 'NoSuchKey' ||
        error?.$metadata?.httpStatusCode === 404
      ) {
        return null;
      }
      throw error;
    }
  };

  // Read before any write. A missing permission stops the run here.
  const liveObject = await getText(KEY);
  const versionObject = await getText(VERSION_KEY);
  // A live body that does not parse becomes `{}`: the guard calls it unreadable.
  const live =
    liveObject === null ? null : (parseOrNull(liveObject.text) ?? {});
  const versionDoc =
    versionObject === null ? null : parseOrNull(versionObject.text);
  const liveVersion =
    typeof versionDoc?.version === 'number' ? versionDoc.version : null;

  const input = {bundle, live, liveVersion, force};
  let decision = decideCatalogOverwrite(input);
  const needsLineage = [
    'forced',
    'live-newer',
    'live-changed',
    'lineage-unknown',
  ].includes(decision.outcome);
  if (needsLineage && liveVersion !== null) {
    // Only for the text of the message. The decision does not depend on it.
    const lineage = await findBundleVersion({
      bundle,
      latestVersion: liveVersion,
      readVersion: async version => {
        const object = await getText(`catalog/history/v${version}.json`);
        return object === null ? null : reciterList(JSON.parse(object.text));
      },
    });
    decision = decideCatalogOverwrite({...input, lineage});
  }

  const liveCount = reciterList(live)?.length;
  console.log(
    liveObject === null
      ? `live ${KEY}: absent`
      : `live ${KEY}: ETag ${liveObject.etag}, ${liveCount ?? '?'} reciters, version ${liveVersion ?? 'unknown'}`,
  );
  console.log(
    `bundle ${path.relative(REPO_ROOT, BUNDLE_PATH)}: ${bundle.length} reciters, sha256 ${sha256}`,
  );

  if (!decision.write) {
    const refused = decision.outcome !== 'identical';
    const log = refused ? console.error : console.log;
    log(`${refused ? 'REFUSED' : 'OK'}: ${decision.reason}`);
    for (const line of decision.lines) log(`  ${line}`);
    if (refused) process.exit(1);
    return;
  }

  console.log(
    `${decision.outcome === 'forced' ? 'WARNING' : 'OK'}: ${decision.reason}`,
  );
  for (const line of decision.lines) console.log(`  ${line}`);
  if (dryRun) {
    console.log('[dry-run] no writes performed.');
    return;
  }

  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: KEY,
      Body: body,
      ContentType: 'application/json',
      CacheControl: 'public, max-age=300', // 5-min cache; small file, cheap to refresh
      Metadata: {sha256},
      // A write by another party after our read makes this PUT fail.
      ...(liveObject === null
        ? {IfNoneMatch: '*'}
        : {IfMatch: liveObject.etag}),
    }),
  );

  console.log(`Uploaded ${KEY} to ${CF_BUCKET}`);
  console.log(`  size:   ${body.length} bytes`);
  console.log(`  sha256: ${sha256}`);
  console.log(
    `  url (current r2.dev): https://pub-7672860e80264854b543f2298b587464.r2.dev/${KEY}`,
  );
  console.log(
    `  url (after CDN bind): https://${process.env.CDN_DOMAIN ?? 'qariah-storage.xyz'}/${KEY}`,
  );
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch(error => fail(error?.stack ?? String(error)));
}
// @ai-end
