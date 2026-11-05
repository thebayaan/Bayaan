#!/usr/bin/env node
// @ai
//
// scripts/scoper.mjs — the Scoper: evidence → at most two feature briefs a week.
// ---------------------------------------------------------------------------
// The weekly step of the autonomous pipeline that keeps feature direction
// human (owner decision 2026-11-04: one weekly reply on feature briefs). The
// rules are in scripts/lib/scoper.mjs; the skill is
// .claude/skills/qariah-scoper/SKILL.md; the contract is in
// docs/operations/feedback-graph.md ("The Scoper").
//
//   node scripts/scoper.mjs candidates [--days=7] [--json]
//       The ranked candidate list: open feature-request, enhancement and
//       needs-decision issues; the feedback themes of the week; the TECH_DEBT
//       rows with product impact; the open upstream RFCs; the Daily card
//       numbers. Read-only. Exit 0.
//
//   node scripts/scoper.mjs file --body-file=<path> [--dry-run]
//       File one brief (label `brief`) from a Markdown body that a session
//       wrote in the brief form. Refuses a body that misses a section, a
//       metric path or a target, and refuses a third brief in one week. Then
//       comments on each source issue. Exit 0 = filed, 1 = refused.
//
//   node scripts/scoper.mjs replies [--days=30] [--dry-run]
//       Apply the owner's `go|later|drop feature <n>` replies from the Daily
//       card to the briefs. Each reply applies once (a marker comment).
//
//   node scripts/scoper.mjs read [--snapshot=<file>] [--date=YYYY-MM-DD] [--dry-run]
//       For each brief whose build is in production (the prod-close comment),
//       read the success metric at 7 and 28 days from the signals snapshot
//       (the file, else the bucket's daily file, else latest.json), comment
//       the reading, and at 28 days label brief:met or brief:not-met.
//
//   node scripts/scoper.mjs card
//       The BRIEFS lines of the Daily card (scripts/daily-card.mjs calls the
//       same functions).
//
// Every write goes through scripts/lib/triage-common.mjs, so shadow mode
// refuses it. Exit 2 = usage error.

import {existsSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {
  GH_REPO,
  addIssueLabels,
  closeIssue,
  commentOnIssue,
  createIssue,
  getIssue,
  ghApi,
  isShadowRun,
  listIssues,
  removeIssueLabel,
  upsertLabel,
} from './lib/triage-common.mjs';
import {ROOT, readOwnerReplies} from './lib/owner-actions-facts.mjs';
import {ownerOf} from './lib/owner-replies.mjs';
import {laDate} from './signals/lib/rules.mjs';
import {loadBriefs} from './lib/scoper-facts.mjs';
import {
  BRIEF_LABEL,
  BRIEF_LABELS,
  MET_LABEL,
  NOT_MET_LABEL,
  addDays,
  appliedReplies,
  briefLines,
  briefMarker,
  briefProblems,
  briefsLeftThisWeek,
  candidateLines,
  cardNumbers,
  dueReadings,
  feedbackThemes,
  openRfcs,
  parseBrief,
  parseBriefMarker,
  parseFeatureReply,
  rankCandidates,
  readPath,
  readingComment,
  replyEffect,
  techDebtRows,
} from './lib/scoper.mjs';

const UPSTREAM_REPO = process.env.UPSTREAM_REPO || 'thebayaan/Bayaan';

const argv = process.argv.slice(2);
const flags = Object.fromEntries(
  argv
    .filter(a => a.startsWith('--'))
    .map(a => {
      const m = a.match(/^--([^=]+)(?:=(.*))?$/);
      return [m[1], m[2] ?? true];
    }),
);
const [cmd] = argv.filter(a => !a.startsWith('--'));
const DRY = !!flags['dry-run'];
const TODAY = typeof flags.date === 'string' ? flags.date : laDate();

function usage(msg) {
  if (msg) console.error(`❌ ${msg}`);
  console.error(
    'usage: scoper.mjs candidates [--days=7] [--json] | file --body-file=<path> [--dry-run] | replies [--days=30] [--dry-run] | read [--snapshot=<file>] [--date=YYYY-MM-DD] [--dry-run] | card',
  );
  process.exit(2);
}

const say = s => console.log(s);
const would = s => say(`${DRY ? '· DRY RUN — would' : '✓'} ${s}`);

function ensureBriefLabels() {
  if (DRY) return;
  for (const [name, [color, description]] of Object.entries(BRIEF_LABELS)) {
    try {
      upsertLabel(name, color, description);
    } catch {
      /* exists, or a race */
    }
  }
}

// --- candidates -----------------------------------------------------------------

function newestCard() {
  try {
    const issue = listIssues({state: 'open', labels: 'ops'}).find(
      i => i.title === 'Daily card',
    );
    if (!issue) return null;
    const since = new Date(Date.now() - 7 * 864e5).toISOString();
    const comments = ghApi(`repos/${GH_REPO}/issues/${issue.number}/comments`, {
      query: {per_page: 100, since},
      paginate: true,
    });
    const cards = comments.map(c => cardNumbers(c.body)).filter(Boolean);
    return cards.length ? cards[cards.length - 1] : null;
  } catch {
    return null;
  }
}

function candidates() {
  const days = Number(flags.days) || 7;
  const since = addDays(TODAY, -(days - 1));
  const byNumber = new Map();
  for (const label of ['feature-request', 'enhancement', 'needs-decision'])
    for (const i of listIssues({state: 'open', labels: label, limit: 100}))
      byNumber.set(i.number, i);
  const issues = [...byNumber.values()];
  const recent = listIssues({
    state: 'all',
    since: `${since}T00:00:00Z`,
    limit: 300,
  });
  const themes = feedbackThemes(recent, {since});
  const debtPath = join(ROOT, 'TECH_DEBT.md');
  const debt = existsSync(debtPath)
    ? techDebtRows(readFileSync(debtPath, 'utf8'))
    : [];
  let rfcs = [];
  let rfcNote = '';
  try {
    const pulls = ghApi(`repos/${UPSTREAM_REPO}/pulls`, {
      query: {state: 'open', per_page: 100},
    });
    rfcs = openRfcs(pulls, {owner: ownerOf(GH_REPO)});
  } catch (e) {
    rfcNote = `upstream RFCs unavailable (${String(e.message).slice(0, 80)})`;
  }
  const briefs = loadBriefs();
  const covered = new Set();
  for (const b of briefs)
    if (b.issue.state === 'open')
      for (const n of parseBriefMarker(b.issue.body)) covered.add(n);
  const ranked = rankCandidates({
    issues,
    themes,
    debt,
    rfcs,
    today: TODAY,
    covered,
  });
  const newest = newestCard();
  const left = briefsLeftThisWeek(
    briefs.map(b => b.issue),
    {today: TODAY},
  );
  if (flags.json) {
    say(
      JSON.stringify({
        today: TODAY,
        days,
        briefsLeftThisWeek: left,
        ranked,
        themes,
        debt,
        rfcs,
        rfcNote,
        card: newest,
        covered: [...covered],
      }),
    );
    return;
  }
  say(`SCOPER · ${TODAY} · briefs left this week: ${left}`);
  say('');
  say('CANDIDATES (score · ref · title · why)');
  for (const l of candidateLines(ranked)) say(`  ${l}`);
  say('');
  say(`FEEDBACK THEMES · since ${since}`);
  if (!themes.length) say('  none');
  for (const t of themes)
    say(`  ${t.theme}: ${t.count} (${t.issues.map(n => `#${n}`).join(' ')})`);
  say('');
  say('TECH_DEBT with product impact');
  if (!debt.length) say('  none');
  for (const d of debt) say(`  #${d.id} ${d.item.slice(0, 90)} [${d.status}]`);
  say('');
  say(`OPEN UPSTREAM RFCs (${UPSTREAM_REPO})`);
  if (rfcNote) say(`  ${rfcNote}`);
  else if (!rfcs.length) say('  none');
  for (const r of rfcs)
    say(
      `  #${r.number} ${r.title} (${r.createdAt}${r.draft ? ', draft' : ''})`,
    );
  say('');
  if (covered.size)
    say(
      `COVERED by an open brief: ${[...covered].map(n => `#${n}`).join(' ')}`,
      '',
    );
  say(
    newest
      ? `SNAPSHOT NUMBERS · from the Daily card ${newest.date}`
      : 'SNAPSHOT NUMBERS · no Daily card in the last 7 days',
  );
  for (const b of Object.values((newest && newest.blocks) || {}))
    for (const l of b) say(`  ${l}`);
}

// --- file -----------------------------------------------------------------------

function file() {
  if (typeof flags['body-file'] !== 'string')
    usage('file needs --body-file=<path>');
  const body = readFileSync(flags['body-file'], 'utf8');
  const parsed = parseBrief(body);
  const problems = briefProblems(parsed);
  if (problems.length) {
    console.error('❌ the brief is not complete:');
    for (const p of problems) console.error(`  - ${p}`);
    process.exit(1);
  }
  const briefs = loadBriefs();
  const left = briefsLeftThisWeek(
    briefs.map(b => b.issue),
    {today: TODAY},
  );
  if (left <= 0) {
    console.error(
      `❌ ${briefs.length ? 'two' : 'no'} briefs were filed in the last 7 days; the limit is two a week. File it next week.`,
    );
    process.exit(1);
  }
  const open = briefs.filter(b => b.issue.state === 'open');
  const dup = open.find(b =>
    parseBriefMarker(b.issue.body).some(n => parsed.sources.includes(n)),
  );
  if (dup) {
    console.error(
      `❌ brief #${dup.issue.number} already names one of the sources ${parsed.sources.map(n => `#${n}`).join(' ')}`,
    );
    process.exit(1);
  }
  const text = `${briefMarker(parsed.sources)}\n${body.trim()}\n`;
  const title = `[brief] ${parsed.title}`;
  if (DRY) {
    would(
      `create issue "${title}" with label ${BRIEF_LABEL} (sources ${parsed.sources.map(n => `#${n}`).join(' ')}, metric ${parsed.metric.path}, target ${parsed.metric.target.op} ${parsed.metric.target.value}, cost ${parsed.costDays} sprint days)`,
    );
    for (const n of parsed.sources)
      would(`comment on #${n}: a brief covers this`);
    say('---');
    say(text);
    return;
  }
  ensureBriefLabels();
  const made = createIssue({title, body: text, labels: [BRIEF_LABEL]});
  say(`✓ brief #${made.number} ${made.url}`);
  for (const n of parsed.sources) {
    try {
      commentOnIssue(
        n,
        `Brief #${made.number} covers this: ${made.url}. The owner replies on the Daily card: \`owner-reply: go feature ${made.number}\`, \`later feature ${made.number}\` or \`drop feature ${made.number}\`.`,
      );
    } catch (e) {
      console.warn(`  ⚠ could not comment on #${n}: ${e.message}`);
    }
  }
}

// --- replies --------------------------------------------------------------------

function replies() {
  const days = Number(flags.days) || 30;
  const since = addDays(TODAY, -days);
  const {replies: all} = readOwnerReplies();
  const feature = all
    .map(r => ({...r, parsed: parseFeatureReply(r.text)}))
    .filter(r => r.parsed && r.date >= since);
  if (!feature.length) {
    say('no feature replies');
    return;
  }
  ensureBriefLabels();
  let applied = 0;
  for (const r of feature) {
    const {verb, issue: n} = r.parsed;
    let issue;
    try {
      issue = getIssue(n, {comments: true});
    } catch (err) {
      say(
        `  ⚠ ${r.date} "${verb} feature ${n}": cannot read #${n} (${String(err.message).slice(0, 60)})`,
      );
      continue;
    }
    if (!(issue.labels || []).some(l => l.name === BRIEF_LABEL)) {
      say(
        `  ⚠ ${r.date} "${verb} feature ${n}": #${n} is not a brief (no ${BRIEF_LABEL} label); ignored`,
      );
      continue;
    }
    if (appliedReplies(issue.comments).has(r.at)) {
      say(`  = ${r.date} "${verb} feature ${n}": already applied`);
      continue;
    }
    const e = replyEffect({verb, at: r.at, date: r.date});
    if (DRY) {
      would(
        `${verb} on #${n}: +${e.add.join(' +') || '-'} -${e.remove.join(' -') || '-'}${e.close ? ', close as not planned' : ''}`,
      );
      continue;
    }
    for (const l of e.remove) removeIssueLabel(n, l);
    if (e.add.length) addIssueLabels(n, e.add);
    if (e.close) closeIssue(n, {reason: 'not planned', comment: e.comment});
    else commentOnIssue(n, e.comment);
    say(`✓ ${verb} feature ${n} (${r.date})`);
    applied++;
  }
  say(
    `${DRY ? 'would apply' : 'applied'} ${DRY ? feature.length : applied} of ${feature.length}`,
  );
}

// --- read -----------------------------------------------------------------------

async function snapshotFor(date, bucket) {
  if (typeof flags.snapshot === 'string') {
    const f = flags.snapshot;
    if (!existsSync(f)) throw new Error(`--snapshot ${f}: no such file`);
    return {snapshot: JSON.parse(readFileSync(f, 'utf8')), from: f};
  }
  if (bucket) {
    const daily = await bucket.getJson(`snapshots/daily/${date}.json`);
    if (daily) return {snapshot: daily, from: `snapshots/daily/${date}.json`};
    const latest = await bucket.getJson('snapshots/latest.json');
    if (latest) return {snapshot: latest, from: 'snapshots/latest.json'};
  }
  const local = join(ROOT, 'build', 'signals', `snapshot-${date}.json`);
  if (existsSync(local))
    return {snapshot: JSON.parse(readFileSync(local, 'utf8')), from: local};
  return null;
}

async function baselineFor(metric, shipped, bucket) {
  if (typeof metric.baseline === 'number') return metric.baseline;
  if (!bucket) return null;
  const s = await bucket.getJson(`snapshots/daily/${shipped}.json`);
  if (!s) return null;
  const v = readPath(s, metric.path);
  return typeof v === 'number'
    ? v
    : v && typeof v.value === 'number'
      ? v.value
      : null;
}

async function read() {
  const {signalsBucket} = await import('./signals/lib/bucket.mjs');
  const bucket = await signalsBucket();
  const briefs = loadBriefs().filter(b => b.shipped);
  if (!briefs.length) {
    say('no brief is in production yet');
    return;
  }
  let posted = 0;
  for (const b of briefs) {
    const due = dueReadings({shipped: b.shipped, today: TODAY, done: b.done});
    if (!due.length) {
      say(
        `  = #${b.issue.number} in production since ${b.shipped}: nothing due (done: ${[...b.done].join(', ') || 'none'})`,
      );
      continue;
    }
    const parsed = parseBrief(b.issue.body);
    const found = await snapshotFor(TODAY, bucket);
    if (!found) {
      say(
        `  ⚠ #${b.issue.number}: no snapshot for ${TODAY} (no --snapshot, no bucket key, no local file)`,
      );
      continue;
    }
    const baseline = await baselineFor(parsed.metric, b.shipped, bucket);
    for (const day of due) {
      const value = readPath(found.snapshot, parsed.metric.path);
      const r = readingComment({
        day,
        path: parsed.metric.path,
        baseline,
        value,
        target: parsed.metric.target,
        snapshotDate: found.snapshot.date || TODAY,
        shipped: b.shipped,
      });
      if (DRY) {
        would(
          `comment the ${day}-day reading on #${b.issue.number} (${found.from})${r.verdict ? `, label ${r.verdict === 'met' ? MET_LABEL : NOT_MET_LABEL}` : ''}`,
        );
        say(
          r.body
            .split('\n')
            .map(l => `    ${l}`)
            .join('\n'),
        );
        continue;
      }
      ensureBriefLabels();
      commentOnIssue(b.issue.number, r.body);
      if (r.verdict) {
        addIssueLabels(b.issue.number, [
          r.verdict === 'met' ? MET_LABEL : NOT_MET_LABEL,
        ]);
        if (b.issue.state !== 'closed')
          closeIssue(b.issue.number, {reason: 'completed'});
      }
      say(
        `✓ #${b.issue.number} day ${day}${r.verdict ? ` → ${r.verdict}` : ''}`,
      );
      posted++;
    }
  }
  say(
    `${DRY ? 'would post' : 'posted'} ${posted} reading${posted === 1 ? '' : 's'}`,
  );
}

// --- card -----------------------------------------------------------------------

function card() {
  for (const l of briefLines(loadBriefs())) say(l);
}

// --- main -----------------------------------------------------------------------

try {
  if (cmd === 'candidates') candidates();
  else if (cmd === 'file') file();
  else if (cmd === 'replies') replies();
  else if (cmd === 'read') await read();
  else if (cmd === 'card') card();
  else usage();
} catch (e) {
  console.error(
    `❌ ${e.message}${isShadowRun() ? ' (shadow mode is on: .claude/.shadow-run)' : ''}`,
  );
  process.exit(1);
}
