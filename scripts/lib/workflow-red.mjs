// @ai
//
// scripts/lib/workflow-red.mjs
// ----------------------------
// The rules of the Steward's "red workflows" input (2026-11-18). A scheduled
// workflow that fails again and again reached nobody: the Diagnostics Watch
// failed on 11-13, 11-14 and 11-17 (an App Store Connect HTTP 500), and the
// only sign was the stage Collect on the Pipeline page. Each Steward run now
// reads the failed scheduled runs, and files one `info` owner-queue item for a
// workflow that is red by these rules. Pure functions: scripts/workflow-red.mjs
// reads GitHub and calls them; scripts/__tests__/workflow-red.test.mjs tests them.
//
// The rules:
//   - Only the runs of the events `schedule` and `workflow_run` count. A push or
//     a pull request run is the author's to watch.
//   - A workflow is red when its last two completed runs failed, or when 3 of
//     its last 8 completed runs failed. A cancelled or skipped run is neither.
//   - One item for each workflow, with the key `workflow-red-<workflow file>`.
//     An item that already names the newest failed run is not filed again.
//   - A third-party outage (an HTTP 5xx from Apple, Google, Sentry or PostHog in
//     the error line) is lane a (answer: the outage, the date, nothing to do),
//     unless the workflow failed on 3 days in a row. Then it is a normal item.

/** The conclusions that count as a failure. */
export const FAILED = new Set(['failure', 'timed_out', 'startup_failure']);
/** The events whose runs count. */
export const EVENTS = new Set(['schedule', 'workflow_run']);
/** The window of the "3 of the last 8" rule. */
export const WINDOW = 8;
/** A third-party outage stays lane a for fewer failed days in a row than this. */
export const OUTAGE_DAYS = 3;

const newestFirst = runs =>
  [...runs].sort((a, b) => (a.created_at < b.created_at ? 1 : -1));

/** The completed runs that count (a pass or a failure), newest first. */
export function countedRuns(runs) {
  return newestFirst(
    (runs || []).filter(
      r =>
        (!r.event || EVENTS.has(r.event)) &&
        r.conclusion &&
        (r.conclusion === 'success' || FAILED.has(r.conclusion)),
    ),
  );
}

/**
 * The verdict for the runs of one workflow.
 * → {red, why, inARow, failedOfLast, last}  (`last` = the number of runs read, at most 8)
 */
export function redVerdict(runs) {
  const list = countedRuns(runs).slice(0, WINDOW);
  let inARow = 0;
  while (inARow < list.length && FAILED.has(list[inARow].conclusion)) inARow++;
  const failedOfLast = list.filter(r => FAILED.has(r.conclusion)).length;
  const why =
    inARow >= 2
      ? `the last ${inARow} runs failed`
      : failedOfLast >= 3
        ? `${failedOfLast} of the last ${list.length} runs failed`
        : null;
  return {red: Boolean(why), why, inARow, failedOfLast, last: list.length};
}

/**
 * The number of days in a row, from the newest day back, whose newest counted
 * run failed. A day with no run ends the count.
 */
export function failedDaysInARow(runs) {
  const byDay = new Map();
  for (const r of countedRuns(runs)) {
    const day = String(r.created_at).slice(0, 10);
    if (!byDay.has(day)) byDay.set(day, r); // the newest run of the day
  }
  let n = 0;
  let expect = null;
  for (const [day, r] of byDay) {
    if (expect && day !== expect) break;
    if (!FAILED.has(r.conclusion)) break;
    n++;
    const d = new Date(`${day}T00:00:00Z`);
    d.setUTCDate(d.getUTCDate() - 1);
    expect = d.toISOString().slice(0, 10);
  }
  return n;
}

const THIRD_PARTY_RE =
  /\b(ASC|App Store Connect|appstoreconnect|Apple|Google|googleapis|Play|Sentry|PostHog)\b/i;
const HTTP_5XX_RE = /\b(?:HTTP\s*)?5\d\d\b/;

/** True when an error line is an HTTP 5xx from Apple, Google, Sentry or PostHog. */
export function isThirdPartyOutage(line) {
  const s = String(line || '');
  return HTTP_5XX_RE.test(s) && THIRD_PARTY_RE.test(s);
}

// gh run view --log-failed prints `<job>\t<step>\t<timestamp> <text>`.
const LOG_PREFIX_RE = /^[^\t]*\t[^\t]*\t\d{4}-\d\d-\d\dT[\d:.]+Z\s?/;
// eslint-disable-next-line no-control-regex
const ANSI_RE = /\u001b\[[0-9;]*m|\^\[\[[0-9;]*m/g;
const ERROR_RE = /(✖|##\[error\]|::error::|\bError:|\bERR!|\bFATAL\b|\bFAIL\b)/;
const NOT_THE_CAUSE_RE = /Process completed with exit code|^\s*echo\s/;

/**
 * The first line of a failed log that says what failed, with no log prefix and
 * no colour codes, at most 300 characters. null when no line matches.
 */
export function errorLine(logText) {
  for (const raw of String(logText || '').split('\n')) {
    const line = raw.replace(LOG_PREFIX_RE, '').replace(ANSI_RE, '').trim();
    if (!line || NOT_THE_CAUSE_RE.test(line)) continue;
    if (ERROR_RE.test(line))
      return line.replace(/^##\[error\]/, '').slice(0, 300);
  }
  return null;
}

/**
 * The steps that a workflow's own "Fail when a step failed" step names
 * (`::error::Failed steps: appstore-reviews=failure`), or null. A line of the
 * script source (`echo "::error::…"`) does not count.
 */
export function failedStepsLine(logText) {
  for (const raw of String(logText || '').split('\n')) {
    const line = raw.replace(LOG_PREFIX_RE, '').replace(ANSI_RE, '').trim();
    if (/^\s*echo\s/.test(line)) continue;
    const m = line.match(/^(?:##\[error\]|::error::)Failed steps: (.+)$/);
    if (m) return m[1].trim();
  }
  return null;
}

/** The owner-queue key of a workflow file (`.github/workflows/x.yml` → `workflow-red-x.yml`). */
export function redKey(path) {
  return `workflow-red-${String(path).split('/').pop()}`;
}

/** The marker of the newest failed run in an item body. scripts/workflow-red.mjs looks for it. */
export const runMarker = id => `newest failed run: ${id}`;

/**
 * The lane and the owner-queue item for one red workflow.
 * @param {{path, name, verdict, run: {id, created_at, html_url}, step, error, daysInARow}} w
 * → {key, lane: 'a'|null, outage, title, body}
 */
export function redItem(w) {
  const outage = isThirdPartyOutage(w.error);
  const lane = outage && w.daysInARow < OUTAGE_DAYS ? 'a' : null;
  const file = String(w.path).split('/').pop();
  const day = String(w.run.created_at).slice(0, 10);
  const title = `Workflow red: ${w.name} (${file}) — ${w.verdict.why}`;
  const body = [
    `**Impact:** the scheduled workflow ${w.name} (\`${w.path}\`) is red: ${w.verdict.why} (${w.daysInARow} failed day(s) in a row).`,
    '',
    `- Newest failed run: ${w.run.html_url} (${w.run.created_at})`,
    `- Failing step: ${w.step || 'not read'}`,
    `- Error line: ${w.error ? `\`${w.error.replace(/`/g, "'")}\`` : `not read (run \`gh run view ${w.run.id} -R <repo> --log-failed\`)`}`,
    outage
      ? lane === 'a'
        ? `- Lane a: a third-party outage on ${day}. Nothing to do here; the next run tries again.`
        : `- A third-party outage, but it repeats ${w.daysInARow} days in a row: look at it as a normal failure.`
      : '- Not a third-party outage: the cause is on our side, or not known yet.',
    '',
    `<!-- ${runMarker(w.run.id)} -->`,
  ].join('\n');
  return {key: redKey(w.path), lane, outage, title, body};
}
