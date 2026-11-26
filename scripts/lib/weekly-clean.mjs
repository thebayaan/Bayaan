// @ai
//
// scripts/lib/weekly-clean.mjs — the "clean" checks of weekly production (Graph v2, D5 A)
// that need more than the Daily card. scripts/weekly-prod.mjs (status, plan) and
// scripts/owner-reply.mjs (promotion next, start and verify, so the publish guard runs them
// on each production command) both call cleanChecks. The I/O comes in as functions, so the
// tests use fakes. A read that fails is a failed check: the weekly path fails closed.
//
// The policy comes from origin/qariah-main, never from the working tree: a session must not
// turn the standing approval on, or loosen it, by an edit of the file in its checkout.

import {execFileSync} from 'node:child_process';

export const POLICY_REL = 'docs/operations/auto-sprint-policy.json';
export const ROLLOUT_REL = 'docs/operations/active-rollout.json';

/** A file of origin/qariah-main. Throws when git cannot read it (fail closed). */
export function readMain(tree, rel) {
  return execFileSync('git', ['-C', tree, 'show', `origin/qariah-main:${rel}`], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'ignore'],
  });
}

const labelNames = i => (i.labels || []).map(l => (typeof l === 'string' ? l : l.name));

/**
 * → [{check, ok, detail}]
 * readFile(rel) → text of origin/qariah-main; openIssuesSince(iso) → GitHub REST issues.
 */
export function cleanChecks({build, betaAt, block, readFile, openIssuesSince}) {
  const out = [];
  let rollout = null;
  try {
    rollout = JSON.parse(readFile(ROLLOUT_REL));
  } catch (e) {
    out.push({check: 'rollout record', ok: false, detail: `cannot read ${ROLLOUT_REL}: ${e.message}`});
  }
  if (rollout) {
    out.push({
      check: 'no ramp in flight',
      ok: rollout.active === false,
      detail:
        rollout.active === false
          ? 'active-rollout.json active: false'
          : `active-rollout.json active: ${rollout.active} (${rollout.release || '?'} ${rollout.build || ''})`,
    });
    const pb = rollout.productionBuilds || {};
    const ios = Number(pb.ios && pb.ios.build) || 0;
    const android = Number(pb.android && pb.android.versionCode) || 0;
    const top = Math.max(ios, android, Number(rollout.build) || 0);
    out.push({
      check: 'above production',
      ok: Number(build) > top,
      detail: `build ${build}; production iOS ${ios || '?'}, Android ${android || '?'}, rollout build ${rollout.build || '?'}`,
    });
  }
  // An incident umbrella of an older build is not a fault of this build. An issue counts when
  // it has a clean label AND names this build (the number as a word in its title or body, or
  // a label `build:<n>`).
  const labels = new Set((block && block.cleanIssueLabels) || []);
  const prefixes = (block && block.cleanIssueLabelPrefixes) || [];
  let issues;
  try {
    issues = openIssuesSince(betaAt).filter(i => !i.pull_request && (i.created_at || '') >= betaAt);
  } catch (e) {
    out.push({check: 'issues', ok: false, detail: `cannot read the open issues: ${e.message}`});
    return out;
  }
  const names = new RegExp(`(^|[^0-9])${Number(build)}([^0-9]|$)`);
  const bad = issues.filter(i => {
    const ls = labelNames(i);
    if (!ls.some(n => labels.has(n) || prefixes.some(p => n.startsWith(p)))) return false;
    return ls.includes(`build:${build}`) || names.test(`${i.title || ''}\n${i.body || ''}`);
  });
  const show =
    bad.slice(0, 5).map(i => `#${i.number}`).join(', ') + (bad.length > 5 ? ` and ${bad.length - 5} more` : '');
  out.push({
    check: `no anomaly or incident that names ${build} since the public beta`,
    ok: bad.length === 0,
    detail: bad.length ? show : `none of ${issues.length} open issues since ${String(betaAt).slice(0, 10)}`,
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
