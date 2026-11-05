// @ai
//
// scripts/lib/scoper-facts.mjs
// ----------------------------
// The GitHub reads that scripts/scoper.mjs and the Daily card (BRIEFS) share.
// REST only (scripts/lib/triage-common.mjs), so it works in Claude Cloud.
// The rules are in scripts/lib/scoper.mjs; this file only fetches.

import {getIssue, listIssues} from './triage-common.mjs';
import {BRIEF_LABEL, readingsDone, shippedAt} from './scoper.mjs';

/**
 * Every issue with the `brief` label (open and closed), newest first, each
 * with `shipped` (the production date from the prod-close comment) and
 * `done` (the reading days already posted). The comments are fetched only for
 * a brief that can be shipped: a closed one, or one with a `fixed-in:` label.
 * @returns {{issue:object, comments:object[], shipped:?string, done:Set<number>}[]}
 */
export function loadBriefs({limit = 60} = {}) {
  const rows = listIssues({state: 'all', labels: BRIEF_LABEL, limit});
  return rows.map(issue => {
    const canShip =
      issue.state === 'closed' ||
      (issue.labels || []).some(l => /^fixed-in:/.test(l.name));
    const comments = canShip
      ? getIssue(issue.number, {comments: true}).comments
      : [];
    return {
      issue,
      comments,
      shipped: shippedAt(comments),
      done: readingsDone(comments),
    };
  });
}
