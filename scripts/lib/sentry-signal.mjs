// @ai
//
// scripts/lib/sentry-signal.mjs
// -----------------------------
// Pure helpers for scripts/sentry-triage.mjs and scripts/triage-lifecycle.mjs
// (no I/O, so scripts/__tests__/sentry-signal.test.mjs tests them directly).
//
// 1. signalToken() — the key that folds N Sentry groups of ONE logical signal
//    into one GitHub issue. Before 2026-11-22 a crash family folded on its
//    exception TYPE alone, so every JS `Error` shared the token `type:Error`.
//    One filed `Error` issue (#261) then hid every later JS error group (for
//    example QARIAHV2-8K "Maximum update depth exceeded"). The token now keeps
//    the type and the normalized message head.
//
// 2. currentReleases() / firingOnCurrent() — the "still firing" check: does a
//    Sentry group that the bot filed before still send events from a build
//    that users run now (a production build, or a release that Sentry first
//    saw in the last `windowDays`)?
//
// 3. shouldReopenNotPlanned() — a GitHub issue closed as NOT_PLANNED reopens
//    only when a build that first sent the signal AFTER the close sends it.
//    The builds that existed at the close keep the owner's decision.

export const GRACE_MS = 24 * 60 * 60 * 1000;

// Strip the parts of a message that change per event: hex addresses, long
// numbers, query strings and `ref=2:194`-style refs, file hashes, UUIDs.
export function normalizeHead(s, max = 80) {
  return `${s || ''}`
    .replace(
      /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/gi,
      '_',
    )
    .replace(/\b[0-9a-f]{24,}\b/gi, '_')
    .replace(/0x[0-9a-f]+/gi, '0x_')
    .replace(/\?[^\s"']*/g, '?_')
    .replace(/\b\d{4,}\b/g, '_')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase()
    .slice(0, max);
}

/**
 * @param {object} i  a Sentry issue (title, culprit, metadata.type/value)
 * @param {string[]} namedTokens  the purpose-built signal names (one token each)
 * @param {string} haystack  lower-cased title+culprit+value+type
 */
export function signalToken(i, namedTokens, haystack) {
  for (const t of namedTokens) if (haystack.includes(t)) return t;
  // Type + message head, no culprit: Sentry splits one ANR or one hang into
  // many groups by stack, and those stay one GitHub issue.
  const type = i.metadata?.type || '';
  const head = normalizeHead(i.metadata?.value || i.title);
  if (type) return `type:${type}|${head}`;
  return `msg:${head}`;
}

/**
 * The set of release names that users run now.
 * @param {{version:string,dateCreated:string}[]} releases  Sentry releases
 * @param {number[]} productionBuilds  build numbers in production (any store)
 * @param {number} nowMs
 * @param {number} windowDays
 */
export function currentReleases({
  releases = [],
  productionBuilds = [],
  nowMs = Date.now(),
  windowDays = 14,
} = {}) {
  const since = nowMs - windowDays * 24 * 60 * 60 * 1000;
  const prod = new Set(productionBuilds.filter(Boolean).map(Number));
  const out = new Set();
  for (const r of releases) {
    const vc = buildOf(r.version);
    const created = Date.parse(r.dateCreated) || 0;
    if ((vc && prod.has(vc)) || created >= since) out.add(r.version);
  }
  return out;
}

export function buildOf(release) {
  const m = String(release || '').match(/\+(\d+)\s*$/);
  return m ? Number(m[1]) : null;
}

/**
 * Events of one Sentry group on the current releases, from its `release` tag
 * values ({value, count, lastSeen}). A value counts only when it was last seen
 * inside the window, so an old event on a current build does not count.
 */
export function firingOnCurrent(
  tagValues = [],
  current,
  {nowMs = Date.now(), windowDays = 14} = {},
) {
  const since = nowMs - windowDays * 24 * 60 * 60 * 1000;
  const hits = tagValues.filter(
    v => current.has(v.value) && (Date.parse(v.lastSeen) || 0) >= since,
  );
  hits.sort((a, b) => (buildOf(b.value) || 0) - (buildOf(a.value) || 0));
  return {
    count: hits.reduce((s, v) => s + (v.count || 0), 0),
    releases: hits.map(v => v.value),
    newest: hits[0]?.value || null,
  };
}

export const STILL_FIRING_PREFIX = 'sentry-still-firing:';

/** One comment for each (GitHub issue, Sentry group, newest current release). */
export function stillFiringMarker(shortId, release) {
  return `${STILL_FIRING_PREFIX}${shortId}@${release}`;
}

/**
 * @param {number} closedAtMs
 * @param {{value:string,firstSeen:string}[]} tagValues  release tag values
 */
export function shouldReopenNotPlanned({
  closedAtMs,
  lastSeenMs,
  tagValues = [],
  graceMs = GRACE_MS,
} = {}) {
  if (!closedAtMs || !lastSeenMs) return {reopen: false, reason: 'no-recency'};
  if (lastSeenMs <= closedAtMs + graceMs)
    return {reopen: false, reason: 'not-recurred'};
  const newer = tagValues.filter(
    v => (Date.parse(v.firstSeen) || 0) > closedAtMs + graceMs,
  );
  if (!newer.length) return {reopen: false, reason: 'old-builds-only'};
  return {reopen: true, reason: 'new-build', releases: newer.map(v => v.value)};
}
