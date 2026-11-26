// @ai
//
// scripts/lib/weekly-clean.mjs — the "clean" checks of weekly production (Graph v2, D5 A)
// that need more than the approval lines of the Daily card. scripts/weekly-prod.mjs (status,
// plan) and scripts/owner-reply.mjs (promotion next, start and verify, so the publish guard
// runs them on each production command) both call cleanChecks. The I/O comes in as functions,
// so the tests use fakes.
//
// Every check fails closed (review of D5, 2026-11-26): a read that fails, a missing field, an
// empty label list, or fewer days of data than `cleanDays` is a failed check.
//
// The policy and the rollout record come from origin/qariah-main after a fetch, never from a
// working tree: a session must not turn the standing approval on, or loosen it, by an edit of a
// file in its checkout. A failed fetch is a failed read.

import {execFileSync} from 'node:child_process';
import {parseEvents} from './promotion-approval.mjs';

export const POLICY_REL = 'docs/operations/auto-sprint-policy.json';
export const ROLLOUT_REL = 'docs/operations/active-rollout.json';

const fetched = new Set();
/** A file of origin/qariah-main, after one `git fetch` per process. Throws on a failure. */
export function readMain(tree, rel) {
  if (!fetched.has(tree)) {
    execFileSync('git', ['-C', tree, 'fetch', '-q', 'origin', 'qariah-main'], {
      stdio: ['ignore', 'ignore', 'ignore'],
      timeout: 30000,
    });
    fetched.add(tree);
  }
  return execFileSync(
    'git',
    ['-C', tree, 'show', `origin/qariah-main:${rel}`],
    {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    },
  );
}

const labelNames = i =>
  (i.labels || []).map(l => (typeof l === 'string' ? l : l.name));

/** The distinct dates of `run-health task=triage … status=DONE` lines at or after `since`. */
export function triageDays(comments, {owner, since}) {
  const want = String(owner || '').toLowerCase();
  const days = new Set();
  for (const c of comments || []) {
    if (String((c.user && c.user.login) || '').toLowerCase() !== want) continue;
    if ((c.created_at || '') < since) continue;
    const m =
      /^run-health task=triage date=(\d{4}-\d{2}-\d{2}) status=DONE\b/.exec(
        String(c.body || '').trim(),
      );
    if (m) days.add(m[1]);
  }
  return [...days].sort();
}

/**
 * → [{check, ok, detail}]
 *   build, version  the public-beta build and its marketing version (null = unknown)
 *   betaAt          the time of its `promotion: DONE public-beta` line
 *   block           weeklyProduction of the policy (origin/qariah-main)
 *   cleanDays       the rule's days (weeklyRule)
 *   triage          the dates of the triage run-health lines since betaAt (triageDays)
 *   readFile(rel)   a file of origin/qariah-main
 *   issuesSince(iso) the issues, open AND closed, updated since iso (GitHub REST)
 */
export function cleanChecks({
  build,
  version,
  betaAt,
  block,
  cleanDays,
  triage,
  readFile,
  issuesSince,
}) {
  const out = [];
  const fail = (check, detail) => out.push({check, ok: false, detail});
  if (!build || !betaAt) {
    fail('inputs', 'no build or no public-beta DONE time');
    return out;
  }
  // 1. Seven days of data, not seven calendar days: a day with no triage run saw nothing.
  const days = triage || [];
  out.push({
    check: `${cleanDays} days of triage data since the public beta`,
    ok: Number.isFinite(cleanDays) && days.length >= cleanDays,
    detail: `${days.length} triage DONE days since ${String(betaAt).slice(
      0,
      10,
    )}${days.length ? ` (${days[0]} to ${days[days.length - 1]})` : ''}`,
  });
  // 2. The rollout record.
  let rollout = null;
  try {
    rollout = JSON.parse(readFile(ROLLOUT_REL));
  } catch (e) {
    fail(
      'rollout record',
      `cannot read ${ROLLOUT_REL} from origin/qariah-main: ${e.message}`,
    );
  }
  if (rollout) {
    out.push({
      check: 'no ramp in flight',
      ok: rollout.active === false,
      detail:
        rollout.active === false
          ? 'active-rollout.json active: false'
          : `active-rollout.json active: ${rollout.active} (${
              rollout.release || '?'
            } ${rollout.build || ''})`,
    });
    const pb = rollout.productionBuilds || {};
    const ios = Number(pb.ios && pb.ios.build);
    const android = Number(pb.android && pb.android.versionCode);
    if (!(ios > 0) || !(android > 0)) {
      fail(
        'above production',
        'active-rollout.json has no productionBuilds.ios.build or productionBuilds.android.versionCode',
      );
    } else {
      const top = Math.max(ios, android, Number(rollout.build) || 0);
      out.push({
        check: 'above production',
        ok: Number(build) > top,
        detail: `build ${build}; production iOS ${ios}, Android ${android}, rollout build ${
          rollout.build || '?'
        }`,
      });
    }
  }
  // 3. No anomaly or incident that names the build or its version, open or closed.
  const labels = new Set((block && block.cleanIssueLabels) || []);
  const prefixes = (block && block.cleanIssueLabelPrefixes) || [];
  if (labels.size === 0 && prefixes.length === 0) {
    fail(
      'anomaly and incident labels',
      'weeklyProduction has no cleanIssueLabels and no cleanIssueLabelPrefixes',
    );
    return out;
  }
  let issues;
  try {
    issues = issuesSince(betaAt).filter(
      i => !i.pull_request && (i.created_at || '') >= betaAt,
    );
  } catch (e) {
    fail('issues', `cannot read the issues: ${e.message}`);
    return out;
  }
  const names = new RegExp(`(^|[^0-9])${Number(build)}([^0-9]|$)`);
  const vre = version
    ? new RegExp(
        `(^|[^0-9.])${String(version).replace(/\./g, '\\.')}([^0-9]|$)`,
      )
    : null;
  const bad = issues.filter(i => {
    const ls = labelNames(i);
    if (!ls.some(n => labels.has(n) || prefixes.some(p => n.startsWith(p))))
      return false;
    const text = `${i.title || ''}\n${i.body || ''}`;
    return (
      ls.includes(`build:${build}`) ||
      names.test(text) ||
      (vre && vre.test(text))
    );
  });
  const show =
    bad
      .slice(0, 5)
      .map(i => `#${i.number}${i.state === 'closed' ? ' (closed)' : ''}`)
      .join(', ') + (bad.length > 5 ? ` and ${bad.length - 5} more` : '');
  out.push({
    check: `no anomaly or incident that names ${build}${
      version ? ` or ${version}` : ''
    } since the public beta`,
    ok: bad.length === 0,
    detail: bad.length
      ? show
      : `none of ${issues.length} issues (open and closed) since ${String(
          betaAt,
        ).slice(0, 10)}`,
  });
  return out;
}

/** The failed checks, as one line, or '' when every check passed. */
export function cleanFailure(checks) {
  return checks
    .filter(c => !c.ok)
    .map(c => `${c.check} (${c.detail})`)
    .join('; ');
}

/**
 * The owner's cancels on the weekly-production queue items (a reply on the queue issue counts,
 * review of D5). issuesSince(iso) → issues; commentsOf(n) → comments. → cancel events.
 */
export function queueCancels({owner, since, issuesSince, commentsOf}) {
  const items = issuesSince(since).filter(
    i =>
      !i.pull_request &&
      labelNames(i).includes('owner-queue') &&
      /owner-queue:weekly-prod-\d+/.test(i.body || ''),
  );
  const out = [];
  for (const i of items)
    out.push(
      ...parseEvents(commentsOf(i.number), {owner}).filter(
        e => e.kind === 'cancel',
      ),
    );
  return out;
}
