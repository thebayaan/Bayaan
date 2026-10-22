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
 *   4. audit/audit-log.ndjson        one appended line, in the PRIVATE backups bucket
 *                                    (appendAuditEntry: it re-checks the ETag before the
 *                                    PUT and starts again when it changed; TECH_DEBT #302)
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
 *   (reciters) => ({reciters, allowedFields, allowedRewayahFields?, summary})
 * `allowedFields` lists the only reciter fields that it may change. The
 * script refuses to write when the reciter count, order or ids change, or
 * when any other field differs. A transform that changes nothing writes
 * nothing.
 *
 * `allowedRewayahFields` is optional (TECH_DEBT #326). It applies when
 * `allowedFields` has `rewayat`. Without it, the script accepts any change
 * inside `rewayat`. With it, a rewayah may change only the fields in the list
 * (for example ['surah_metadata']). The rewayah count, order and ids must not
 * change, and any other changed field inside a rewayah is a problem (for
 * example a changed `surah_list`).
 *
 * Env: CF_ACCT_ID, CF_ACCESS_ID, CF_SECRET_KEY, CF_BUCKET (S3 API, public
 * bucket) and CLOUDFLARE_API_TOKEN (Cloudflare REST API, for the private
 * audit bucket, which the S3 key cannot reach). CATALOG_AUDIT_BUCKET and
 * CATALOG_AUDIT_KEY override the audit location.
 *
 * Exit codes:
 *   0  done (or a dry run, or a transform that changed nothing)
 *   1  refused, bad input, or an error before step 4. An error in steps 1 to
 *      3 can leave the catalog part written: read the four keys before you run
 *      the script again.
 *   2  steps 1 to 3 finished and the catalog is at the new version, but the
 *      audit line (step 4) is missing or uncertain. The message names the
 *      catalog version, the audit bucket and key, and the line. When it says
 *      that the line MAY already be in the log, read the log and check before
 *      you append the line by hand.
 */
/* global AbortSignal -- the Node 18+ global, for the time limit of each REST call */
import {S3Client, GetObjectCommand, PutObjectCommand} from '@aws-sdk/client-s3';
import {mkdirSync, writeFileSync} from 'node:fs';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const CATALOG_KEY = 'catalog/catalog-v1.json';
const VERSION_KEY = 'catalog/catalog-version.json';
const AUDIT_BUCKET = process.env.CATALOG_AUDIT_BUCKET ?? 'qariah-backups';
const AUDIT_KEY = process.env.CATALOG_AUDIT_KEY ?? 'audit/audit-log.ndjson';

function fail(message, exitCode = 1) {
  console.error(`catalog-r2-mutate: ${message}`);
  process.exit(exitCode);
}

function arg(name) {
  const hit = process.argv.find(a => a.startsWith(`--${name}=`));
  return hit ? hit.slice(name.length + 3) : undefined;
}

const isObject = value =>
  value !== null && typeof value === 'object' && !Array.isArray(value);

/**
 * Problems inside `rewayat` when a transform may change only the
 * `allowedFields` of each rewayah (TECH_DEBT #326). The rewayah count, order
 * and ids must stay the same. `reciterId` names the reciter in each message.
 */
function rewayahProblems(reciterId, before, after, allowedFields) {
  if (JSON.stringify(before) === JSON.stringify(after)) return [];
  if (!Array.isArray(before) || !Array.isArray(after)) {
    return [`${reciterId}: field "rewayat" changed`];
  }
  if (before.length !== after.length) {
    return [`${reciterId}: rewayat count ${before.length} → ${after.length}`];
  }
  const problems = [];
  before.forEach((x, i) => {
    const y = after[i];
    if (!isObject(x) || !isObject(y)) {
      if (JSON.stringify(x) !== JSON.stringify(y)) {
        problems.push(`${reciterId}: rewayah ${i} changed`);
      }
      return;
    }
    if (x.id !== y.id) {
      problems.push(`${reciterId}: rewayah ${i}: id ${x.id} → ${y.id}`);
      return;
    }
    for (const k of new Set([...Object.keys(x), ...Object.keys(y)])) {
      if (allowedFields.includes(k)) continue;
      if (JSON.stringify(x[k]) !== JSON.stringify(y[k])) {
        problems.push(`${reciterId}: rewayah ${x.id}: field "${k}" changed`);
      }
    }
  });
  return problems;
}

/**
 * Problems when `after` differs from `before` in anything but `allowed`
 * fields of the same reciters, in the same order.
 *
 * `allowedRewayahFields` is optional (TECH_DEBT #326). When it is a list and
 * `allowed` has `rewayat`, each rewayah may change only the fields in the
 * list, and any other change inside a rewayah is a problem. When it is
 * undefined, any change inside `rewayat` is allowed, as before.
 */
export function fieldProblems(
  before,
  after,
  allowed,
  allowedRewayahFields = undefined,
) {
  if (!Array.isArray(after)) return ['the transform returned no reciter list'];
  if (
    allowedRewayahFields !== undefined &&
    !(
      Array.isArray(allowedRewayahFields) &&
      allowedRewayahFields.every(k => typeof k === 'string')
    )
  ) {
    return ['allowedRewayahFields is not a list of field names'];
  }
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
      if (allowed.includes(k)) {
        if (k === 'rewayat' && allowedRewayahFields !== undefined) {
          problems.push(
            ...rewayahProblems(
              a.id,
              a.rewayat,
              b.rewayat,
              allowedRewayahFields,
            ),
          );
        }
        continue;
      }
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

/** Each REST call of the audit append stops after this time. */
export const AUDIT_FETCH_TIMEOUT_MS = 30_000;

/**
 * The error of `appendAuditEntry`. `maybeWritten` is true when the PUT was
 * sent and its result is unknown (a network error, a timeout or an HTTP 5xx):
 * the line MAY already be in the log. It is false when the line was not
 * written.
 */
export class AuditAppendError extends Error {
  constructor(message, {maybeWritten = false, cause} = {}) {
    super(message, {cause});
    this.name = 'AuditAppendError';
    this.maybeWritten = maybeWritten;
  }
}

function describeError(error, timeoutMs) {
  if (error?.name === 'TimeoutError') return `timed out after ${timeoutMs} ms`;
  return error?.message ?? String(error);
}

/**
 * Append one line to the audit object, with as small a window for a lost
 * update as this API allows (TECH_DEBT #302).
 *
 * Each try:
 *   1. GET the log and keep its ETag and body.
 *   2. GET it again and compare the ETag. A different ETag means that another
 *      writer changed the log: wait 200-800 ms and start again from step 1.
 *   3. PUT the old body plus the new line, with a condition: `If-Match: <ETag>`
 *      when the log exists, `If-None-Match: *` when it does not.
 *      HTTP 412 is handled like a changed ETag in step 2.
 * After `maxTries` tries the function throws an `AuditAppendError`.
 *
 * Probe 2026-10-20: the REST object PUT ignores If-Match and If-None-Match
 * (both returned 200 and overwrote). The real protection here is the pre-PUT
 * re-check in step 2; the full fix needs an S3 key for the private bucket
 * (conditional PutObject) - TECH_DEBT #302. The headers stay: they cost
 * nothing and start to work if Cloudflare honours them later. A writer that
 * changes the log between step 2 and the PUT still wins the race (a window of
 * milliseconds).
 *
 * Errors: every error is an `AuditAppendError`. `maybeWritten` is true only
 * when the PUT was sent and its result is unknown (a network error, a timeout
 * or an HTTP 5xx). The function does not retry then, because a retry could
 * add the line twice.
 *
 * @param {object} options
 * @param {typeof fetch} [options.fetchImpl] fetch function (a fake in tests)
 * @param {string} options.url REST URL of the audit object
 * @param {string} options.token Cloudflare API token
 * @param {string} options.entryLine the line to add; a missing newline is added
 * @param {number} [options.maxTries] tries before the function gives up
 * @param {(ms: number) => Promise<void>} [options.sleep] wait function
 * @param {number} [options.timeoutMs] time limit of each REST call
 * @returns {Promise<{attempts: number}>} the number of tries that it used
 */
export async function appendAuditEntry({
  fetchImpl = fetch,
  url,
  token,
  entryLine,
  maxTries = 3,
  sleep = defaultSleep,
  timeoutMs = AUDIT_FETCH_TIMEOUT_MS,
}) {
  const auth = {Authorization: `Bearer ${token}`};
  const line = entryLine.endsWith('\n') ? entryLine : `${entryLine}\n`;
  const send = init =>
    fetchImpl(url, {...init, signal: AbortSignal.timeout(timeoutMs)});

  // One read of the log. `etag` is null when the log does not exist yet.
  const read = async () => {
    try {
      const res = await send({headers: auth});
      if (res.status === 404) return {etag: null, text: ''};
      if (!res.ok) {
        throw new AuditAppendError(`audit log read failed: HTTP ${res.status}`);
      }
      const etag = res.headers.get('etag');
      if (!etag) {
        throw new AuditAppendError(
          'audit log read returned no ETag header; cannot make a conditional write (TECH_DEBT #302)',
        );
      }
      return {etag, text: await res.text()};
    } catch (error) {
      if (error instanceof AuditAppendError) throw error;
      throw new AuditAppendError(
        `audit log read failed: ${describeError(error, timeoutMs)}`,
        {cause: error},
      );
    }
  };

  for (let attempt = 1; attempt <= maxTries; attempt++) {
    const first = await read();
    const second = await read();
    let changed = first.etag !== second.etag;

    if (!changed) {
      // The old body ends with a newline; a log that does not is repaired
      // here, so that the new line does not join the last old line.
      const sep = first.text !== '' && !first.text.endsWith('\n') ? '\n' : '';
      let putRes;
      try {
        putRes = await send({
          method: 'PUT',
          headers: {
            ...auth,
            'Content-Type': 'application/x-ndjson',
            ...(first.etag === null
              ? {'If-None-Match': '*'}
              : {'If-Match': first.etag}),
          },
          body: `${first.text}${sep}${line}`,
        });
      } catch (error) {
        throw new AuditAppendError(
          `audit log write did not finish: ${describeError(error, timeoutMs)}. ` +
            'The line MAY already be in the log',
          {maybeWritten: true, cause: error},
        );
      }
      if (putRes.ok) return {attempts: attempt};
      if (putRes.status !== 412) {
        const maybeWritten = putRes.status >= 500;
        throw new AuditAppendError(
          `audit log write failed: HTTP ${putRes.status}` +
            (maybeWritten ? '. The line MAY already be in the log' : ''),
          {maybeWritten},
        );
      }
      changed = true; // 412: another writer changed the log after our GET
    }

    if (changed && attempt < maxTries) {
      await sleep(200 + Math.floor(Math.random() * 601));
    }
  }
  throw new AuditAppendError(
    `audit log append lost the race ${maxTries} times (another writer changed the log; TECH_DEBT #302)`,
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
  const auditRes = await fetch(auditUrl, {
    headers: auditHeaders,
    signal: AbortSignal.timeout(AUDIT_FETCH_TIMEOUT_MS),
  });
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
  const allowedRewayah = result.allowedRewayahFields;
  const problems = fieldProblems(before, after, allowed, allowedRewayah);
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
  if (allowedRewayah !== undefined && allowed.includes('rewayat')) {
    console.log(
      `rewayah fields allowed: ${allowedRewayah.join(', ') || '(none)'}`,
    );
  }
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

  // 4. Audit line in the private bucket: an append that re-checks the ETag
  // before the PUT and starts again when another writer changed the log.
  // A failure here exits with code 2 (see the exit codes at the top).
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
    const where = `${AUDIT_BUCKET}/${AUDIT_KEY}`;
    const next =
      error?.maybeWritten === true
        ? `The line MAY already be in ${where}: read the log and check before you append the line by hand`
        : `The line is not in ${where}: append it by hand`;
    fail(
      `${error?.message ?? error}. Steps 1 to 3 (the catalog writes) finished ` +
        `and the catalog is now v${newVersion}, but the audit line is missing or ` +
        `uncertain. ${next}. Line: ${JSON.stringify(entry)}`,
      2,
    );
  }
  console.log(`appended ${AUDIT_BUCKET}/${AUDIT_KEY}`);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch(error => fail(error?.stack ?? String(error)));
}
// @ai-end
