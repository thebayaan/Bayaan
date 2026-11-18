// @ai
//
// scripts/signals/lib/sigv4.mjs
// -----------------------------
// A small AWS Signature Version 4 signer and one JSON put to the private
// signals bucket (the S3 API on Cloudflare R2), with node:crypto and fetch only.
//
// Why not scripts/signals/lib/bucket.mjs: that module needs the AWS SDK, so a
// job must run `npm ci` first (about 3 minutes). scripts/pipeline-status.mjs
// runs after each Daily card comment, so its workflow installs nothing.
//
//   await putSignalsJson('pipeline/status.json', obj, process.env);
//   const keys = await listSignalsKeys('push/subscriptions/', process.env);
//   const obj = await getSignalsJson(key, process.env);   // null when absent
//   await deleteSignalsKey(key, process.env);
// The name, the account and the key come from SIGNALS_R2_* only (bucket.mjs,
// BUCKET_ENV); no doc or log holds them.
// The repo's eslint config declares no Node globals; Buffer is a Node builtin.
/* global Buffer */

import {createHash, createHmac} from 'node:crypto';
import {missingBucketEnv} from './bucket.mjs';

const sha256hex = data => createHash('sha256').update(data).digest('hex');
const hmac = (key, data) => createHmac('sha256', key).update(data).digest();

/** S3 URI encoding of a key: each byte except A-Z a-z 0-9 - _ . ~ and `/`. */
export function encodeKey(key) {
  return String(key)
    .split('/')
    .map(seg =>
      encodeURIComponent(seg).replace(
        /[!'()*]/g,
        c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
      ),
    )
    .join('/');
}

/**
 * The Authorization header of one request (no query string).
 * @param {object} o
 * @param {string} o.method
 * @param {string} o.path  the encoded path, with a leading `/`
 * @param {string} [o.query]  the canonical query string (canonicalQuery), '' for none
 * @param {Record<string,string>} o.headers  every header to sign, host and x-amz-date included
 * @param {string} o.payloadHash  hex SHA-256 of the body
 * @param {string} o.accessKeyId
 * @param {string} o.secretAccessKey
 * @param {string} o.region
 * @param {string} [o.service]
 * @returns {{authorization: string, signature: string, signedHeaders: string}}
 */
export function signV4({
  method,
  path,
  headers,
  payloadHash,
  accessKeyId,
  secretAccessKey,
  region,
  service = 's3',
  query = '',
}) {
  const lower = Object.fromEntries(
    Object.entries(headers).map(([k, v]) => [
      k.toLowerCase(),
      String(v).trim().replace(/\s+/g, ' '),
    ]),
  );
  const names = Object.keys(lower).sort();
  const signedHeaders = names.join(';');
  const amzDate = lower['x-amz-date'];
  const day = amzDate.slice(0, 8);
  const canonical = [
    method,
    path,
    query,
    names.map(n => `${n}:${lower[n]}\n`).join(''),
    signedHeaders,
    payloadHash,
  ].join('\n');
  const scope = `${day}/${region}/${service}/aws4_request`;
  const toSign = [
    'AWS4-HMAC-SHA256',
    amzDate,
    scope,
    sha256hex(canonical),
  ].join('\n');
  const key = hmac(
    hmac(hmac(hmac(`AWS4${secretAccessKey}`, day), region), service),
    'aws4_request',
  );
  const signature = createHmac('sha256', key).update(toSign).digest('hex');
  return {
    authorization: `AWS4-HMAC-SHA256 Credential=${accessKeyId}/${scope}, SignedHeaders=${signedHeaders}, Signature=${signature}`,
    signature,
    signedHeaders,
  };
}

const amzDateOf = d =>
  d
    .toISOString()
    .replace(/[-:]/g, '')
    .replace(/\.\d{3}/, '');

/** RFC 3986 encoding of one query name or value (`/` too). */
const encodeQueryPart = v =>
  encodeURIComponent(String(v)).replace(
    /[!'()*]/g,
    c => `%${c.charCodeAt(0).toString(16).toUpperCase()}`,
  );

/** The canonical query string: each pair encoded, sorted by name. */
export function canonicalQuery(params = {}) {
  return Object.entries(params)
    .filter(([, v]) => v !== undefined && v !== null)
    .map(([k, v]) => [encodeQueryPart(k), encodeQueryPart(v)])
    .sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))
    .map(([k, v]) => `${k}=${v}`)
    .join('&');
}

const EMPTY_HASH = sha256hex('');

/**
 * One signed request to the signals bucket. `key` is an object key, or ''
 * for the bucket itself (a list). Returns the fetch response; the caller
 * checks the status. Throws when a SIGNALS_R2_* key is missing.
 */
export async function signalsRequest(
  method,
  {key = '', query = {}, body, contentType} = {},
  env = process.env,
  {fetchImpl = fetch, now = new Date()} = {},
) {
  const missing = missingBucketEnv(env);
  if (missing.length)
    throw new Error(`a SIGNALS_R2_* key is missing (${missing.join(', ')})`);
  const host = `${env.SIGNALS_R2_ACCOUNT_ID}.r2.cloudflarestorage.com`;
  const path = `/${encodeKey(env.SIGNALS_R2_BUCKET)}${
    key ? `/${encodeKey(key)}` : ''
  }`;
  const qs = canonicalQuery(query);
  const payloadHash = body === undefined ? EMPTY_HASH : sha256hex(body);
  const headers = {
    ...(contentType ? {'content-type': contentType} : {}),
    host,
    'x-amz-content-sha256': payloadHash,
    'x-amz-date': amzDateOf(now),
  };
  const {authorization} = signV4({
    method,
    path,
    query: qs,
    headers,
    payloadHash,
    accessKeyId: env.SIGNALS_R2_ACCESS_KEY_ID,
    secretAccessKey: env.SIGNALS_R2_SECRET_ACCESS_KEY,
    region: 'auto',
  });
  const send = {...headers};
  delete send.host; // fetch sets it
  return fetchImpl(`https://${host}${path}${qs ? `?${qs}` : ''}`, {
    method,
    headers: {...send, authorization},
    ...(body === undefined ? {} : {body}),
  });
}

const xmlText = s =>
  s
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'")
    .replace(/&amp;/g, '&');

/**
 * Every key under a prefix (ListObjectsV2, 1000 keys a page, at most 100
 * pages). Throws on a non-2xx answer; the message holds the status only.
 */
export async function listSignalsKeys(prefix, env = process.env, o = {}) {
  const keys = [];
  let token;
  for (let page = 0; page < 100; page++) {
    const res = await signalsRequest(
      'GET',
      {query: {'list-type': '2', prefix, 'continuation-token': token}},
      env,
      o,
    );
    if (!res.ok) throw new Error(`the bucket answered ${res.status} to a list`);
    const xml = await res.text();
    for (const m of xml.matchAll(/<Key>([\s\S]*?)<\/Key>/g))
      keys.push(xmlText(m[1]));
    if (!/<IsTruncated>true<\/IsTruncated>/.test(xml)) return keys;
    const next = xml.match(
      /<NextContinuationToken>([\s\S]*?)<\/NextContinuationToken>/,
    );
    if (!next) return keys;
    token = xmlText(next[1]);
  }
  throw new Error('the bucket list did not end after 100 pages');
}

/** One JSON object, or null when the key is absent. Throws on another error. */
export async function getSignalsJson(key, env = process.env, o = {}) {
  const res = await signalsRequest('GET', {key}, env, o);
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`the bucket answered ${res.status} to a get`);
  return JSON.parse(await res.text());
}

/** Delete one key. An absent key is not an error (S3 answers 204). */
export async function deleteSignalsKey(key, env = process.env, o = {}) {
  const res = await signalsRequest('DELETE', {key}, env, o);
  if (!res.ok && res.status !== 404)
    throw new Error(`the bucket answered ${res.status} to a delete`);
  return {status: res.status};
}

/**
 * PUT one JSON object in the signals bucket. Throws on a non-2xx answer;
 * the message holds the status only, never the host or the key.
 */
export async function putSignalsJson(
  key,
  obj,
  env = process.env,
  {fetchImpl = fetch, now = new Date()} = {},
) {
  const body = JSON.stringify(obj);
  const res = await signalsRequest(
    'PUT',
    {key, body, contentType: 'application/json'},
    env,
    {fetchImpl, now},
  );
  if (!res.ok) throw new Error(`the bucket answered ${res.status} to a put`);
  return {status: res.status, bytes: Buffer.byteLength(body)};
}
