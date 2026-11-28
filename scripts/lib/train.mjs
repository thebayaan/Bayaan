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

/**
 * The folder name of a train tree (`qariah-v2-train-<date>`, a later train of the day
 * `qariah-v2-train-<date>-2`) or of a bisect tree (`qariah-v2-bisect-<date>[-n]`). Each is a
 * sibling of the main checkout. Group 1 = train|bisect, group 2 = the date. The run-limits
 * hook (.claude/hooks/qariah-run-limits.cjs, TRAIN_TREE) holds the same pattern, and
 * .claude/hooks/test-guards.sh checks that the two agree.
 */
export const TRAIN_TREE_NAME =
  /^qariah-v2-(train|bisect)-(\d{4}-\d{2}-\d{2})(?:-\d+)?$/;

/**
 * The folder name of the tree of a scoped worker (Gate 3, `workers.worktree` in
 * docs/operations/auto-sprint-policy.json): `qariah-v2-worker-<bundle>`. `<bundle>` is the
 * name after `bundle:` of the bundle label (`storage`, `ui-a11y-build`), or `issue-<n>` for
 * a bundle of one issue: lower-case letters, digits and single hyphens. The tree is a
 * sibling of the main checkout. Group 1 = the bundle. The run-limits hook
 * (.claude/hooks/qariah-run-limits.cjs, WORKER_TREE) holds the same pattern, and
 * .claude/hooks/test-guards.sh checks that the two agree.
 */
export const WORKER_TREE_NAME = /^qariah-v2-worker-([a-z0-9]+(?:-[a-z0-9]+)*)$/;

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
  if (!pr.isDraft && isLaneTrain(pr.body, train.lanePattern))
    return 'lane-train';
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
 * The two counts of change sets: `planned` = train.changeSetsPerRun (the train
 * adopts these), `max` = train.maxChangeSetsPerRun (the train adopts the ones
 * after `planned` only while time and disk allow, see mayAdoptNext). A max
 * below the planned count, or no max, is the planned count.
 */
export function changeSetLimits(train = {}) {
  const planned = Number.isFinite(train.changeSetsPerRun)
    ? train.changeSetsPerRun
    : 3;
  const max = Number.isFinite(train.maxChangeSetsPerRun)
    ? Math.max(planned, train.maxChangeSetsPerRun)
    : planned;
  return {planned, max};
}

/**
 * The change sets of one train, in the policy order, at most `maxChangeSetsPerRun`.
 * Each taken change set gets `tier`: 'planned' for the first `changeSetsPerRun`,
 * 'if-time' for the rest (the train adopts them only while mayAdoptNext allows).
 * An upstream sync goes ALONE (adopt.upstreamSync.adoptAlone): when the first pick is a
 * sync, nothing else rides; a later sync waits for another train.
 * candidates = [{number, kind, green: true|false|null, mergeable: true|false|null}]
 * unchecked = true lets a PR with green null through (a plan made with --no-checks).
 * → {take: [...], wait: [{number, kind, why}]}
 */
export function pickChangeSets(
  candidates,
  {train = {}, adopt = {}, unchecked = false} = {},
) {
  const order = train.adoptOrder || [
    'upstream-sync',
    'lane-train',
    'loop-draft',
  ];
  const {planned, max} = changeSetLimits(train);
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
      wait.push({
        number: c.number,
        kind: c.kind,
        why: 'its checks could not be read',
      });
      continue;
    }
    if (c.mergeable === false) {
      wait.push({
        number: c.number,
        kind: c.kind,
        why: 'it does not merge cleanly',
      });
      continue;
    }
    const alone = adopt.upstreamSync
      ? adopt.upstreamSync.adoptAlone !== false
      : true;
    if (take.length && take[0].kind === 'upstream-sync' && alone) {
      wait.push({
        number: c.number,
        kind: c.kind,
        why: 'an upstream sync rides alone',
      });
      continue;
    }
    if (c.kind === 'upstream-sync' && take.length && alone) {
      wait.push({
        number: c.number,
        kind: c.kind,
        why: 'an upstream sync rides alone; another train takes it',
      });
      continue;
    }
    if (take.length >= max) {
      wait.push({
        number: c.number,
        kind: c.kind,
        why: `the train takes at most ${max} change sets a run`,
      });
      continue;
    }
    take.push({...c, tier: take.length < planned ? 'planned' : 'if-time'});
  }
  return {take, wait};
}

/**
 * May the train adopt one more change set now? (Train mode step 5.) It asks
 * before EACH change set, the planned ones too: the close-out (the uploads,
 * the train PR, the tag, the teardown) must fit inside
 * runLimits.autoSprint.maxWallMinutes.
 *   elapsedMinutes = the age of the run
 *   diskOk = `bash scripts/disk-floor.sh build` exited 0
 *   index = the place of the change set in plan.changeSets (0 = the first)
 * → {adopt: boolean, why}
 */
export function mayAdoptNext({elapsedMinutes, diskOk, index, train = {}}) {
  const {max} = changeSetLimits(train);
  const stop = Number.isFinite(train.stopNewChangeSetsAfterMinutes)
    ? train.stopNewChangeSetsAfterMinutes
    : null;
  if (index >= max)
    return {
      adopt: false,
      why: `the train takes at most ${max} change sets a run`,
    };
  if (stop !== null && !(elapsedMinutes < stop))
    return {
      adopt: false,
      why: `the run is ${elapsedMinutes} min old; no new change set after ${stop} min`,
    };
  if (!diskOk)
    return {
      adopt: false,
      why: 'disk-floor.sh build failed: no room for one more build',
    };
  return {adopt: true, why: 'time and disk allow'};
}

/**
 * What today's train does.
 * → {action: 'run'|'skip', why}
 * A train runs when qariah-main has a merge since the last train, or a change set waits.
 */
export function trainAction({merges, take}) {
  if ((merges || []).length === 0 && (take || []).length === 0)
    return {
      action: 'skip',
      why: 'nothing new: no merge since the last train, and no change set waits',
    };
  return {
    action: 'run',
    why: `${(merges || []).length} merge(s) since the last train, ${
      (take || []).length
    } change set(s) to adopt`,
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

/**
 * The order of two train names of one prefix: `<date>` < `<date>-2` < `<date>-10` < `<next date>`.
 * → negative when a is older.
 */
export function trainNameOrder(a, b) {
  const key = n => {
    const m = /(\d{4}-\d{2}-\d{2})(?:-(\d+))?$/.exec(String(n));
    return m ? [m[1], Number(m[2] || 1)] : ['', 0];
  };
  const [da, na] = key(a);
  const [db, nb] = key(b);
  return da < db ? -1 : da > db ? 1 : na - nb;
}

/** The newest green-train tag of `rows` ([{tag, sha}]), or null. */
export function newestGreenTag(rows) {
  const sorted = [...(rows || [])].sort((x, y) => trainNameOrder(y.tag, x.tag));
  return sorted[0] || null;
}

/**
 * The names of one train run on `date`: the first run of the day is `<date>`, a later run on
 * the same day is `<date>-2`, `<date>-3` (2026-11-27: a test train ran on the morning of the
 * day of the evening train). `taken` = the train branch names that exist (local or origin).
 * → {suffix, branch, worktree, tag}
 */
export function runNames(date, taken, policy = {}) {
  const used = new Set(taken || []);
  const branchOf = sfx => `train/${date}${sfx}`;
  let n = 1;
  while (used.has(branchOf(n === 1 ? '' : `-${n}`))) n++;
  const suffix = n === 1 ? '' : `-${n}`;
  const fill = s => String(s || '').replace('{YYYY-MM-DD}', `${date}${suffix}`);
  return {
    suffix,
    branch: fill(policy.branch || 'train/{YYYY-MM-DD}'),
    worktree: fill(policy.worktree || '../qariah-v2-train-{YYYY-MM-DD}'),
    tag: `${policy.lastTrainTagPrefix || 'train-green/'}${date}${suffix}`,
  };
}
