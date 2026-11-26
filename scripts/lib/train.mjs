// @ai
//
// scripts/lib/train.mjs — the rules of Gate 3, the release train (Graph v2).
// Pure functions; no I/O. scripts/__tests__/train.test.mjs covers each rule.
// The CLIs are scripts/train-plan.mjs (what today's train does) and
// scripts/train-bisect.mjs (which merge broke a red train). The policy block is
// `train` in docs/operations/auto-sprint-policy.json.

/** `Merge pull request #1155 from …` → 1155, else null. */
export function prFromSubject(subject) {
  const m = /^Merge pull request #(\d+)\b/.exec(String(subject || ''));
  return m ? Number(m[1]) : null;
}

/**
 * The first-parent merges of qariah-main, from
 * `git log --first-parent --merges --format=%H%x09%cI%x09%s <since>..<head>` (newest first).
 * → oldest first: [{sha, at, subject, pr}]
 */
export function parseMergeLog(text) {
  return String(text || '')
    .split('\n')
    .filter(Boolean)
    .map(line => {
      const [sha, at, ...rest] = line.split('\t');
      const subject = rest.join('\t');
      return {sha, at, subject, pr: prFromSubject(subject)};
    })
    .reverse();
}

/** True when a PR body declares `Lane: train` (the Gate 2 Verification block). */
export function isLaneTrain(body, pattern = '^Lane:\\s*train\\s*$') {
  const re = new RegExp(pattern, 'im');
  return re.test(String(body || '').replace(/\r/g, ''));
}

/** Paths that make a change a train path (contract, Gate 2). */
export const TRAIN_PATH_RES = [
  /^ios\//,
  /^android\//,
  /^package\.json$/,
  /^package-lock\.json$/,
  /(^|\/)Podfile\.lock$/,
];

/** True when one of `paths` is a native or dependency path (both builds must run). */
export function touchesNative(paths) {
  return (paths || []).some(p => TRAIN_PATH_RES.some(re => re.test(p)));
}

/**
 * The kind of an open PR for the train, or null when the train does not take it.
 * pr = {number, isDraft, headRefName, body, labels: [{name}]}
 * adopt = the `adopt` block of the policy.
 */
export function classifyPr(pr, {adopt = {}, train = {}} = {}) {
  const labels = new Set((pr.labels || []).map(l => l.name || l));
  const branch = String(pr.headRefName || '');
  const sync = adopt.upstreamSync || {};
  if (
    (sync.label && labels.has(sync.label)) ||
    (sync.branchPattern && new RegExp(sync.branchPattern).test(branch))
  ) {
    if (sync.holdLabel && labels.has(sync.holdLabel)) return null;
    return 'upstream-sync';
  }
  if (labels.has('needs-decision') || labels.has('blocked')) return null;
  if (!pr.isDraft && isLaneTrain(pr.body, train.lanePattern)) return 'lane-train';
  const excluded = (adopt.excludeBranchPatterns || []).some(p =>
    new RegExp(p).test(branch),
  );
  const loop =
    (adopt.label && labels.has(adopt.label)) ||
    (adopt.branchPatterns || []).some(p => new RegExp(p).test(branch));
  if (loop && !excluded) return 'loop-draft';
  return null;
}

/**
 * The change sets of one train, in the policy order, at most `changeSetsPerRun`.
 * An upstream sync goes ALONE (adopt.upstreamSync.adoptAlone): when the first pick is a
 * sync, nothing else rides; a later sync waits for another train.
 * candidates = [{number, kind, green: true|false|null, mergeable: true|false|null}]
 * unchecked = true lets a PR with green null through (a plan made with --no-checks).
 * → {take: [...], wait: [{number, kind, why}]}
 */
export function pickChangeSets(candidates, {train = {}, adopt = {}, unchecked = false} = {}) {
  const order = train.adoptOrder || ['upstream-sync', 'lane-train', 'loop-draft'];
  const max = Number.isFinite(train.changeSetsPerRun) ? train.changeSetsPerRun : 3;
  const rank = k => {
    const i = order.indexOf(k);
    return i < 0 ? order.length : i;
  };
  const sorted = [...candidates].sort(
    (a, b) => rank(a.kind) - rank(b.kind) || a.number - b.number,
  );
  const take = [];
  const wait = [];
  for (const c of sorted) {
    if (c.green === false) {
      wait.push({number: c.number, kind: c.kind, why: 'checks are not green'});
      continue;
    }
    // null = the check could not be read. Only a plan that skipped the checks on purpose
    // (--no-checks, a dry run) takes it; a real train never adopts an unread PR.
    if (c.green == null && !unchecked) {
      wait.push({number: c.number, kind: c.kind, why: 'its checks could not be read'});
      continue;
    }
    if (c.mergeable === false) {
      wait.push({number: c.number, kind: c.kind, why: 'it does not merge cleanly'});
      continue;
    }
    const alone = adopt.upstreamSync ? adopt.upstreamSync.adoptAlone !== false : true;
    if (take.length && take[0].kind === 'upstream-sync' && alone) {
      wait.push({number: c.number, kind: c.kind, why: 'an upstream sync rides alone'});
      continue;
    }
    if (c.kind === 'upstream-sync' && take.length && alone) {
      wait.push({number: c.number, kind: c.kind, why: 'an upstream sync rides alone; another train takes it'});
      continue;
    }
    if (take.length >= max) {
      wait.push({number: c.number, kind: c.kind, why: `the train takes ${max} change sets a run`});
      continue;
    }
    take.push(c);
  }
  return {take, wait};
}

/**
 * What today's train does.
 * → {action: 'run'|'skip', why}
 * A train runs when qariah-main has a merge since the last train, or a change set waits.
 */
export function trainAction({merges, take}) {
  if ((merges || []).length === 0 && (take || []).length === 0)
    return {action: 'skip', why: 'nothing new: no merge since the last train, and no change set waits'};
  return {
    action: 'run',
    why: `${(merges || []).length} merge(s) since the last train, ${(take || []).length} change set(s) to adopt`,
  };
}

/**
 * One step of the bisect over the day's merges.
 * merges = oldest first; the commit before merges[0] is good, the last is bad.
 * state = {lo, hi}: merges[lo-1] (or the good ref when lo = 0) is good, merges[hi] is bad.
 * → {done: true, culprit: index} or {done: false, test: index}
 */
export function bisectStep({lo, hi}) {
  if (lo >= hi) return {done: true, culprit: hi};
  return {done: false, test: Math.floor((lo + hi) / 2)};
}

/** The bisect state after the result of a test at index `i`. */
export function bisectNext({lo, hi}, i, good) {
  return good ? {lo: i + 1, hi} : {lo, hi: i};
}

/** The highest number of test runs that a bisect over `n` merges needs. */
export function bisectSteps(n) {
  return n <= 1 ? 0 : Math.ceil(Math.log2(n));
}
