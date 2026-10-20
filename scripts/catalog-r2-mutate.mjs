#!/usr/bin/env node
// @ai-start
/**
 * One mutation of the LIVE R2 catalog, written through the same four keys
 * and in the same order as `mutateCatalog()` in qariah-ops-console
 * (`functions/_lib/catalog.ts`, `functions/_lib/audit.ts`):
 *
 *   1. catalog/catalog-v1.json       conditional PUT (If-Match: the ETag read)
 *   2. catalog/history/v{N+1}.json   immutable snapshot
 *   3. catalog/catalog-version.json  {version, updated_at, url}; public, so no actor
 *   4. audit/audit-log.ndjson        one appended line, in the PRIVATE backups bucket;
 *                                    conditional (If-Match / If-None-Match), read again
 *                                    and retried on HTTP 412 (appendAuditEntry, TECH_DEBT #302)
 *
 * It always starts from the live catalog, never from assets/data/catalog.json
 * (TECH_DEBT #298: a stale bundle would roll production back). The public
 * host of the history URL comes from the current catalog-version.json, so
 * this file names no storage host.
 *
 * Hard-rule #14: before a real write, confirm that `qariah-main` HEAD is the
 * base of your branch, or that no Active or Closing sprint in
 * planning/ACTIVE_SPRINTS.md claims the R2 catalog.
 *
 * Usage (from the repository root, with .env.local sourced):
 *   set -a; source .env.local; set +a
 *   node scripts/catalog-r2-mutate.mjs --transform=<module> --dry-run [--out=<dir>]
 *   node scripts/catalog-r2-mutate.mjs --transform=<module> --write [--actor=<who>] [--detail=<text>]
 *
 * Exactly one of --dry-run and --write is required. A dry run reads the live
 * catalog, the version pointer and the audit log, applies the transform, and
 * writes nothing to R2 (--out keeps local before/after copies).
 *
 * The transform module default-exports
 *   (reciters) => ({reciters, allowedFields, summary})
 * `allowedFields` lists the only reciter fields that it may change. The
 * script refuses to write when the reciter count, order or ids change, or
 * when any other field differs. A transform that changes nothing writes
 * nothing.
 *
 * Env: CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET (S3 API, public
 * bucket) and CLOUDFLARE_API_TOKEN (Cloudflare REST API, for the private
 * audit bucket, which the S3 key cannot reach). CATALOG_AUDIT_BUCKET and
 * CATALOG_AUDIT_KEY override the audit location.
 */
import {S3Client, GetObjectCommand, PutObjectCommand} from '@aws-sdk/client-s3';
import {mkdirSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const CATALOG_KEY = 'catalog/catalog-v1.json';
const VERSION_KEY = 'catalog/catalog-version.json';
const AUDIT_BUCKET = process.env.CATALOG_AUDIT_BUCKET ?? 'qariah-backups';
const AUDIT_KEY = process.env.CATALOG_AUDIT_KEY ?? 'audit/audit-log.ndjson';

function fail(message) {
  console.error(`catalog-r2-mutate: ${message}`);
  process.exit(1);
}

function arg(name) {
  const hit = process.argv.find(a => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : undefined;
}

/**
 * Problems when `after` differs from `before` in anything but `allowed`
 * fields of the same reciters, in the same order.
 */
export function fieldProblems(before, after, allowed) {
  if (!Array.isArray(after)) return ['the transform returned no reciter list'];
  if (before.length !== after.length) {
    return [`reciter count ${before.length} → ${after.length}`];
  }
  const problems = [];
  for (let i = 0; i < before.length; i++) {
    const a = before[i];
    const b = after[i];
    if (a.id !== b.id) {
      problems.push(`row ${i}: id ${a.id} → ${b.id}`);
      continue;
    }
    for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) {
      if (allowed.includes(k)) continue;
      if (JSON.stringify(a[k]) !== JSON.stringify(b[k])) {
        problems.push(`${a.id}: field "${k}" changed`);
      }
    }
  }
  return problems;
}

/** How many reciters gained or changed each allowed field. */
export function fieldChanges(before, after, allowed) {
  const counts = Object.fromEntries(allowed.map(k => [k, 0]));
  before.forEach((a, i) => {
    for (const k of allowed) {
      if (JSON.stringify(a[k]) !== JSON.stringify(after[i][k])) counts[k]++;
    }
  });
  return counts;
}

/** The REST URL of an object in an R2 bucket (each key segment encoded). */
function restObjectUrl(account, bucket, key) {
  const encoded = key.split('/').map(encodeURIComponent).join('/');
  return `https://api.cloudflare.com/client/v4/accounts/${account}/r2/buckets/${bucket}/objects/${encoded}`;
}

const defaultSleep = ms => new Promise(resolve => setTimeout(resolve, ms));

/**
 * Append one line to the audit object without a lost update (TECH_DEBT #302).
 *
 * Each try reads the object and keeps its ETag. It then writes the old body
 * plus the new line with a condition:
 *   - the object exists:  `If-Match: <the ETag that the GET returned>`
 *   - the object is new:  `If-None-Match: *`
 * HTTP 412 means that another writer changed the object after the GET. The
 * function then waits a random 200-800 ms and starts again from the GET, so
 * the other writer's line stays in the log. After `maxTries` tries it throws.
 * An HTTP status that is not 412 stops the function at once.
 *
 * Assumption (the Cloudflare REST object API does not document it): the PUT
 * honours `If-Match` and `If-None-Match` as the S3 API of R2 does. A PUT that
 * ignores the headers is no worse than the old unconditional PUT.
 *
 * @param {object} options
 * @param {typeof fetch} [options.fetchImpl] fetch function (a fake in tests)
 * @param {string} options.url REST URL of the audit object
 * @param {string} options.token Cloudflare API token
 * @param {string} options.entryLine the line to add; a missing newline is added
 * @param {number} [options.maxTries] tries before the function gives up
 * @param {(ms: number) => Promise<void>} [options.sleep] wait function
 * @returns {Promise<{attempts: number}>} the number of tries that it used
 */
export async function appendAuditEntry({
  fetchImpl = fetch,
  url,
  token,
  entryLine,
  maxTries = 3,
  sleep = defaultSleep,
}) {
  const auth = {Authorization: `Bearer ${token}`};
  const line = entryLine.endsWith('\n') ? entryLine : `${entryLine}\n`;
  for (let attempt = 1; attempt <= maxTries; attempt++) {
    const getRes = await fetchImpl(url, {headers: auth});
    let prev = '';
    let condition;
    if (getRes.status === 404) {
      condition = {'If-None-Match': '*'};
    } else if (getRes.ok) {
      const etag = getRes.headers.get('etag');
      if (!etag) {
        throw new Error(
          'audit log read returned no ETag header; cannot make a conditional write (TECH_DEBT #302)',
        );
      }
      prev = await getRes.text();
      condition = {'If-Match': etag};
    } else {
      throw new Error(`audit log read failed: HTTP ${getRes.status}`);
    }

    const putRes = await fetchImpl(url, {
      method: 'PUT',
      headers: {
        ...auth,
        'Content-Type': 'application/x-ndjson',
        ...condition,
      },
      body: `${prev}${line}`,
    });
    if (putRes.ok) return {attempts: attempt};
    if (putRes.status !== 412) {
      throw new Error(`audit log write failed: HTTP ${putRes.status}`);
    }
    // 412: another writer changed the log after our GET. Read it again.
    if (attempt < maxTries) await sleep(200 + Math.floor(Math.random() * 601));
  }
  throw new Error(
    `audit log append lost the race ${maxTries} times (HTTP 412, another writer; TECH_DEBT #302)`,
  );
}

async function main() {
  const dryRun = process.argv.includes('--dry-run');
  const write = process.argv.includes('--write');
  const transformPath = arg('transform');
  const outDir = arg('out');
  const actor = arg('actor') ?? 'catalog-r2-mutate (script)';
  const detail = arg('detail');
  if (dryRun === write) fail('pass exactly one of --dry-run and --write');
  if (!transformPath) fail('pass --transform=<module>');

  const {CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET} = process.env;
  const {CLOUDFLARE_API_TOKEN} = process.env;
  if (!CF_ACCT_ID || !CF_ACCESS_ID || !CF_SECRET_KEY || !CF_BUCKET) {
    fail('missing CF_* env vars (source .env.local first)');
  }
  if (!CLOUDFLARE_API_TOKEN) {
    fail('missing CLOUDFLARE_API_TOKEN (the audit log needs it)');
  }

  const s3 = new S3Client({
    region: 'auto',
    endpoint: `https://${CF_ACCT_ID}.r2.cloudflarestorage.com`,
    credentials: {accessKeyId: CF_ACCESS_ID, secretAccessKey: CF_SECRET_KEY},
  });
  const getText = async key => {
    const r = await s3.send(
      new GetObjectCommand({Bucket: CF_BUCKET, Key: key}),
    );
    return {text: await r.Body.transformToString('utf-8'), etag: r.ETag};
  };

  // Read everything first: a missing permission stops the run before a write.
  const live = await getText(CATALOG_KEY);
  const parsed = JSON.parse(live.text);
  const before = Array.isArray(parsed) ? parsed : parsed?.reciters;
  if (!Array.isArray(before)) {
    fail('the live catalog is not an array or {reciters: [...]}');
  }
  const versionDoc = JSON.parse((await getText(VERSION_KEY)).text);
  const prevVersion =
    typeof versionDoc.version === 'number' ? versionDoc.version : 0;
  const newVersion = prevVersion + 1;
  const historyKey = `catalog/history/v${newVersion}.json`;
  let publicOrigin;
  try {
    publicOrigin = new URL(versionDoc.url).origin;
  } catch {
    fail(
      'catalog-version.json has no valid url; cannot derive the public host',
    );
  }

  const auditUrl = restObjectUrl(CF_ACCT_ID, AUDIT_BUCKET, AUDIT_KEY);
  const auditHeaders = {Authorization: `Bearer ${CLOUDFLARE_API_TOKEN}`};
  const auditRes = await fetch(auditUrl, {headers: auditHeaders});
  if (!auditRes.ok && auditRes.status !== 404) {
    fail(`audit log read failed: HTTP ${auditRes.status} (${AUDIT_BUCKET})`);
  }
  const prevAudit = auditRes.ok ? await auditRes.text() : '';
  const auditLines = prevAudit.split('\n').filter(l => l.trim()).length;

  const mod = await import(pathToFileURL(path.resolve(transformPath)).href);
  // A deep copy (the catalog is plain JSON), so `before` stays as read.
  const result = await mod.default(JSON.parse(JSON.stringify(before)));
  const allowed = result.allowedFields ?? [];
  const after = result.reciters;
  const problems = fieldProblems(before, after, allowed);
  if (problems.length > 0) {
    console.error('Refused: the transform changed more than its fields:');
    for (const p of problems.slice(0, 20)) console.error(`  - ${p}`);
    process.exit(1);
  }
  const changes = fieldChanges(before, after, allowed);
  const changed = after.filter(
    (r, i) => JSON.stringify(r) !== JSON.stringify(before[i]),
  ).length;
  const body = JSON.stringify(after, null, 2);

  console.log(
    `live ${CATALOG_KEY}: ETag ${live.etag}, ${before.length} reciters`,
  );
  console.log(`version v${prevVersion} → v${newVersion} (${historyKey})`);
  console.log(
    `audit ${AUDIT_BUCKET}/${AUDIT_KEY}: readable, ${auditLines} lines`,
  );
  console.log(
    `changes: ${changed} reciters; ${Object.entries(changes)
      .map(([k, n]) => `${k} ${n}`)
      .join(', ')}`,
  );
  console.log(`summary: ${result.summary ?? '(none)'}`);

  if (outDir) {
    mkdirSync(outDir, {recursive: true});
    writeFileSync(
      path.join(outDir, `catalog-v${prevVersion}-before.json`),
      `${JSON.stringify(before, null, 2)}\n`,
    );
    writeFileSync(
      path.join(outDir, `catalog-v${newVersion}-after.json`),
      `${body}\n`,
    );
    console.log(`wrote before/after copies to ${outDir}`);
  }

  if (changed === 0) {
    console.log('Nothing to write: the transform changed no reciter.');
    return;
  }
  if (dryRun) {
    console.log('[dry-run] no writes performed.');
    return;
  }

  // 1. Live catalog, conditional on the ETag we read (a lost race → 412, stop).
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: CATALOG_KEY,
      Body: body,
      ContentType: 'application/json',
      IfMatch: live.etag,
    }),
  );
  console.log(`PUT ${CATALOG_KEY}`);

  // 2. Immutable history snapshot.
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: historyKey,
      Body: body,
      ContentType: 'application/json',
      CacheControl: 'public, max-age=31536000, immutable',
      // Immutable: never replace a snapshot that an earlier, interrupted
      // writer left behind (security review, Sprint 47).
      IfNoneMatch: '*',
    }),
  );
  console.log(`PUT ${historyKey}`);

  // 3. Version pointer. Public: no actor field.
  const nextVersionDoc = {
    version: newVersion,
    updated_at: new Date().toISOString(),
    url: `${publicOrigin}/${historyKey}`,
  };
  await s3.send(
    new PutObjectCommand({
      Bucket: CF_BUCKET,
      Key: VERSION_KEY,
      Body: JSON.stringify(nextVersionDoc, null, 2),
      ContentType: 'application/json',
      CacheControl: 'no-cache, max-age=0',
    }),
  );
  console.log(`PUT ${VERSION_KEY} → v${newVersion}`);

  // 4. Audit line in the private bucket: a conditional append that reads the
  // log again and retries when another writer changed it (TECH_DEBT #302).
  const entry = {
    ts: new Date().toISOString(),
    actor,
    action: 'reciter.update',
    target: 'catalog',
    detail: detail ?? result.summary,
    version_before: prevVersion,
    version_after: newVersion,
  };
  const entryLine = `${JSON.stringify(entry)}\n`;
  try {
    const {attempts} = await appendAuditEntry({
      url: auditUrl,
      token: CLOUDFLARE_API_TOKEN,
      entryLine,
    });
    if (attempts > 1) {
      console.log(`audit append needed ${attempts} tries (another writer)`);
    }
  } catch (error) {
    fail(
      `${error?.message ?? error}. The catalog is already v${newVersion}; ` +
        `append this line by hand: ${JSON.stringify(entry)}`,
    );
  }
  console.log(`appended ${AUDIT_BUCKET}/${AUDIT_KEY}`);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch(error => fail(error?.stack ?? String(error)));
}
// @ai-end
