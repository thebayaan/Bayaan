#!/usr/bin/env node
// @ai
//
// scripts/weekly-prod.mjs — weekly production (Graph v2, D5 A; owner 2026-11-26).
//
//   node scripts/weekly-prod.mjs status [--json]
//   node scripts/weekly-prod.mjs plan [--apply] [--json]
//   node scripts/weekly-prod.mjs notes --ios-out=<file> --play-out=<file> [--sha=<commit>]
//
// Each week the last public beta with a READY audit and seven clean days starts the 7-day
// production ramp, unless the owner replied `hold prod`. The Daily-card rule (READY, the
// public-beta DONE line, the hold, the notice, one start a week) is evaluateWeekly in
// scripts/lib/promotion-approval.mjs. This script adds the checks that need more than the
// Daily card ("clean"):
//   - no production ramp is in flight: docs/operations/active-rollout.json (from
//     origin/qariah-main) has `active: false`;
//   - the build is above both production builds of that file;
//   - no open issue with a label of `cleanIssueLabels` or a prefix of
//     `cleanIssueLabelPrefixes` (`anomaly`, `incident:*`) that names the build (its number in
//     the title or the body, or a label `build:<n>`) was opened since the public beta.
//
// `status` prints the verdict. Exit 0 = there is work (notice-due: run `plan --apply`;
// approved: the Promoter may start), 3 = nothing to do this firing, 4 = held or not clean
// (the line says why), 1 = an error.
// `plan` (a dry run without --apply) posts `promotion: PLANNED prod <build> commit=<sha>` on
// the Daily card and files ONE owner-queue decision item that says when the ramp starts and
// gives the reply `hold prod`. It only acts on notice-due and a clean build.
// `notes` writes the App Store and the Play "What's new" text from data/changelog.json at
// the READY commit (the text that the public beta already showed): the Play text is cut to
// 500 characters.
// The Promoter skill (.claude/skills/qariah-promoter, "Weekly production") runs it.

import {execFileSync, spawnSync} from 'node:child_process';
import {mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {dailyCardIssue} from './lib/owner-actions-facts.mjs';
import {ownerOf} from './lib/owner-replies.mjs';
import {parseEvents, weeklyCandidate, weeklyRule} from './lib/promotion-approval.mjs';
import {GH_REPO, commentOnIssue, ghApi} from './lib/triage-common.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const tree = join(here, '..');
const argv = process.argv.slice(2);
const flags = Object.fromEntries(
  argv.filter(a => a.startsWith('--')).map(a => {
    const m = a.match(/^--([^=]+)(?:=(.*))?$/);
    return [m[1], m[2] ?? true];
  }),
);
const [cmd] = argv.filter(a => !a.startsWith('--'));
const PLAY_LIMIT = 500;

function usage(msg) {
  console.error(`weekly-prod: ${msg}`);
  console.error('usage: weekly-prod.mjs status [--json] | plan [--apply] [--json] | notes --ios-out=<f> --play-out=<f> [--sha=<c>]');
  process.exit(2);
}

function fromMain(rel) {
  try {
    return execFileSync('git', ['-C', tree, 'show', `origin/qariah-main:${rel}`], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'ignore'],
    });
  } catch {
    return readFileSync(join(tree, rel), 'utf8');
  }
}

// QARIAH_POLICY_FILE reads another policy file (a dry run of a branch before it merges).
function policyBlock() {
  const text = process.env.QARIAH_POLICY_FILE
    ? readFileSync(process.env.QARIAH_POLICY_FILE, 'utf8')
    : fromMain('docs/operations/auto-sprint-policy.json');
  return JSON.parse(text).weeklyProduction || null;
}

function readEvents() {
  const issue = dailyCardIssue();
  if (!issue) throw new Error('no open "Daily card" issue');
  const since = new Date(Date.now() - 60 * 864e5).toISOString();
  const comments = ghApi(`repos/${GH_REPO}/issues/${issue.number}/comments`, {
    query: {per_page: 100, since},
    paginate: true,
  });
  return {issue, events: parseEvents(comments, {owner: ownerOf(GH_REPO)})};
}

const labelNames = i => (i.labels || []).map(l => (typeof l === 'string' ? l : l.name));

/** The clean checks that need more than the Daily card. → [{check, ok, detail}] */
function cleanChecks(build, betaAt, block) {
  const out = [];
  let rollout = null;
  try {
    rollout = JSON.parse(fromMain('docs/operations/active-rollout.json'));
  } catch (e) {
    out.push({check: 'rollout', ok: false, detail: `cannot read active-rollout.json: ${e.message}`});
  }
  if (rollout) {
    out.push({
      check: 'no ramp in flight',
      ok: rollout.active === false,
      detail: rollout.active === false ? 'active-rollout.json active: false' : `active-rollout.json active: ${rollout.active} (${rollout.release || '?'} ${rollout.build || ''})`,
    });
    const pb = rollout.productionBuilds || {};
    const ios = Number(pb.ios && pb.ios.build);
    const android = Number(pb.android && pb.android.versionCode);
    const top = Math.max(Number.isFinite(ios) ? ios : 0, Number.isFinite(android) ? android : 0,
      Number(rollout.build) || 0);
    out.push({
      check: 'above production',
      ok: Number(build) > top,
      detail: `build ${build}; production iOS ${ios || '?'}, Android ${android || '?'}, rollout build ${rollout.build || '?'}`,
    });
  }
  const labels = new Set(block.cleanIssueLabels || []);
  const prefixes = block.cleanIssueLabelPrefixes || [];
  const issues = ghApi(`repos/${GH_REPO}/issues`, {
    query: {state: 'open', since: betaAt},
    paginate: true,
  }).filter(i => !i.pull_request && i.created_at >= betaAt);
  // An incident umbrella of an older build (the vc3763 ANRs, for example) is not a fault of
  // this build. An issue counts when it has a clean label AND names this build: the number as
  // a word in its title or body, or a label `build:<n>`.
  const names = new RegExp(`(^|[^0-9])${build}([^0-9]|$)`);
  const bad = issues.filter(i => {
    const ls = labelNames(i);
    if (!ls.some(n => labels.has(n) || prefixes.some(p => n.startsWith(p)))) return false;
    return ls.includes(`build:${build}`) || names.test(`${i.title || ''}\n${i.body || ''}`);
  });
  const show = bad.slice(0, 5).map(i => `#${i.number}`).join(', ') + (bad.length > 5 ? ` and ${bad.length - 5} more` : '');
  out.push({
    check: `no anomaly or incident that names ${build} since the public beta`,
    ok: bad.length === 0,
    detail: bad.length ? show : `none of ${issues.length} open issues since ${betaAt.slice(0, 10)}`,
  });
  return out;
}

function verdict() {
  const block = policyBlock();
  const rule = weeklyRule(block);
  if (!rule) return {state: 'disabled', reason: 'weeklyProduction.enabled is not true', exit: 3};
  const {issue, events} = readEvents();
  const w = weeklyCandidate(events, {rule});
  if (!w) return {state: 'none', reason: 'no public beta has a DONE line', exit: 3, issue};
  const base = {issue, rule, build: w.build, state: w.state, reason: w.reason, sha: w.ready && w.ready.sha, betaAt: w.beta && w.beta.at};
  if (['notice-due', 'notice', 'approved'].includes(w.state)) {
    const checks = cleanChecks(w.build, w.beta.at, block);
    const failed = checks.filter(c => !c.ok);
    if (failed.length)
      return {...base, checks, clean: false, exit: 4, reason: `not clean: ${failed.map(c => `${c.check} (${c.detail})`).join('; ')}`};
    const startAt = w.approval ? new Date(Date.parse(w.approval.at) + rule.noticeHours * 36e5).toISOString() : null;
    return {...base, checks, clean: true, startAt, exit: w.state === 'notice' ? 3 : 0};
  }
  const exit = ['held', 'cancelled', 'voided', 'failed', 'stale'].includes(w.state) ? 4 : 3;
  return {...base, exit};
}

function print(v) {
  if (flags.json) {
    const {issue, ...rest} = v;
    console.log(JSON.stringify({...rest, dailyCard: issue ? issue.number : null}));
    return;
  }
  console.log(`weekly-prod: ${v.state}${v.build ? ` ${v.build}` : ''} — ${v.reason}`);
  for (const c of v.checks || []) console.log(`  ${c.ok ? 'ok  ' : 'FAIL'} ${c.check}: ${c.detail}`);
  if (v.startAt) console.log(`  the ramp may start at ${v.startAt}`);
}

function notes() {
  const ios = flags['ios-out'];
  const play = flags['play-out'];
  if (typeof ios !== 'string' || typeof play !== 'string') usage('notes needs --ios-out and --play-out');
  const sha = typeof flags.sha === 'string' ? flags.sha : 'origin/qariah-main';
  const log = JSON.parse(execFileSync('git', ['-C', tree, 'show', `${sha}:data/changelog.json`], {encoding: 'utf8'}));
  const entry = log[0];
  if (!entry) throw new Error('data/changelog.json has no entry');
  const lines = (entry.highlights || []).map(h => `• ${h.title}: ${h.description}`);
  const full = [entry.title, '', ...lines].join('\n').trim();
  let short = [entry.title, ...(entry.highlights || []).map(h => `• ${h.title}`)].join('\n');
  if (short.length > PLAY_LIMIT) short = short.slice(0, PLAY_LIMIT - 1).trimEnd() + '…';
  writeFileSync(ios, full + '\n');
  writeFileSync(play, short + '\n');
  console.log(`weekly-prod: notes for ${entry.version} (${sha}): App Store ${full.length} chars → ${ios}; Play ${short.length} chars → ${play}`);
}

function plan(v) {
  if (v.state !== 'notice-due' || !v.clean) {
    print(v);
    console.log('weekly-prod: nothing to plan');
    process.exit(v.exit === 0 ? 3 : v.exit);
  }
  const startAt = new Date(Date.now() + v.rule.noticeHours * 36e5).toISOString();
  const line = `promotion: PLANNED prod ${v.build} commit=${v.sha}`;
  const body = [
    line,
    '',
    `Weekly production (Graph v2, D5 A): public beta ${v.build} has a READY audit and ${v.rule.cleanDays} clean days.`,
    `The Promoter starts its 7-day production ramp at the first firing after ${startAt}.`,
    'Reply `owner-reply: hold prod` (or `hold prod ' + v.build + '`) to stop it.',
  ].join('\n');
  if (!flags.apply) {
    print(v);
    console.log(`[dry-run] would comment on #${v.issue.number}:\n${body}`);
    console.log(`[dry-run] would file: node scripts/owner-queue.mjs ask --kind=decision --priority=P1 --run=promoter --key=weekly-prod-${v.build} --title="Production ${v.build} starts at ${startAt.slice(0, 16)}Z unless you hold it" --reply="hold prod" --due=${startAt} --body-file=<file>`);
    return;
  }
  const url = commentOnIssue(v.issue.number, body);
  const dir = mkdtempSync(join(tmpdir(), 'weekly-prod-'));
  const file = join(dir, 'body.md');
  writeFileSync(file, `${body}\n\nThe notice: ${url}\n`);
  const r = spawnSync('node', [join(here, 'owner-queue.mjs'), 'ask', '--kind=decision', '--priority=P1', '--run=promoter',
    `--key=weekly-prod-${v.build}`, `--title=Production ${v.build} starts at ${startAt.slice(0, 16)}Z unless you hold it`,
    '--reply=hold prod', `--due=${startAt}`, `--body-file=${file}`], {encoding: 'utf8'});
  console.log(`weekly-prod: PLANNED ${v.build}: ${url}`);
  process.stdout.write(r.stdout || '');
  if (r.status !== 0) {
    console.error(`weekly-prod: WARN the owner-queue item did not file (exit ${r.status}): ${(r.stderr || '').trim()}`);
    process.exit(1);
  }
}

try {
  if (cmd === 'notes') notes();
  else if (cmd === 'status' || cmd === 'plan') {
    const v = verdict();
    if (cmd === 'plan') plan(v);
    else {
      print(v);
      process.exit(v.exit);
    }
  } else usage(cmd ? `unknown command "${cmd}"` : 'no command');
} catch (e) {
  console.error(`weekly-prod: FAIL ${String(e.message || e).slice(0, 300)}`);
  process.exit(1);
}
