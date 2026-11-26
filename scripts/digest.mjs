#!/usr/bin/env node
// @ai
//
// scripts/digest.mjs — the daily digest of Graph v2 (W5).
// ---------------------------------------------------------------------------
// Reads one owner day (America/Los_Angeles) and writes planning/digests/<date>.md
// with at most three findings. The rules are in scripts/lib/digest.mjs; the
// routine that runs it is .claude/routines/qariah-daily-digest.md.
//
// Usage:
//   node scripts/digest.mjs [--date=YYYY-MM-DD] --skeleton [--write]
//        Step 1 of a run: print the page state (STATE absent|in-progress|done);
//        with --write, write the skeleton page when it is absent.
//   node scripts/digest.mjs [--date=YYYY-MM-DD] [--write] [--json] [--file-orders] [--dry-run]
//        Read the inputs, name the findings, print the page. With --write: add one
//        occurrence to each matched lesson (once per date: a resumed run adds none
//        twice) and write the page. With --file-orders: file the guard work order of
//        at most ONE lesson that needs a guard (size S, label `work-order`).
//
// The default date is yesterday (owner time): a full day. GitHub calls are REST
// only (`gh api repos/...`), so the script runs in Claude Cloud.
// Exit 0 = done. Exit 1 = an error (the message says which input).

import {existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {
  collect,
  findings,
  isSkeleton,
  parseDigestMarker,
  render,
  skeleton,
} from './lib/digest.mjs';
import {
  addOccurrence,
  formatLedger,
  guardOrderBody,
  needsGuard,
  parseLedger,
  validateLedger,
} from './lib/lessons.mjs';
import {addDays, ownerDate} from './lib/run-health.mjs';
import {GH_REPO, createIssue} from './lib/triage-common.mjs';
import {diskFloors, maxWall, pages, readInputs, tryRead} from './lib/digest-io.mjs';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const args = Object.fromEntries(
  process.argv.slice(2).map(a => {
    const m = a.match(/^--([^=]+)(?:=(.*))?$/);
    return m ? [m[1], m[2] ?? true] : [a, true];
  }),
);
const NOW = args.now ? Date.parse(args.now) : Date.now();
const DATE = args.date || addDays(ownerDate(NOW), -1);
// DIGEST_DIR: another folder for the pages (the tests use a temporary folder).
const PAGE = join(process.env.DIGEST_DIR || join(ROOT, 'planning/digests'), `${DATE}.md`);
const rel = p => (p.startsWith(ROOT) ? p.slice(ROOT.length + 1) : p);
const LEDGER = process.env.LESSONS_FILE || join(ROOT, 'docs/operations/lessons.ndjson');
const DRY = !!args['dry-run'];
const SINCE = `${addDays(DATE, -1)}T00:00:00Z`;

function loadLessons() {
  return parseLedger(readFileSync(LEDGER, 'utf8'));
}

function saveLessons(ls) {
  const p = validateLedger(ls);
  if (p.length) throw new Error(`the ledger would be invalid: ${p.join('; ')}`);
  if (!DRY) writeFileSync(LEDGER, formatLedger(ls));
}

function writePage(text) {
  if (DRY) return;
  mkdirSync(dirname(PAGE), {recursive: true});
  writeFileSync(PAGE, text);
}

function main() {
  const current = existsSync(PAGE) ? readFileSync(PAGE, 'utf8') : null;
  const state = current ? parseDigestMarker(current)?.status || 'unknown' : 'absent';

  if (args.skeleton) {
    console.log(`STATE ${state} ${rel(PAGE)}`);
    if (state === 'absent' && args.write) {
      writePage(skeleton(DATE));
      console.log(`digest: wrote the skeleton ${rel(PAGE)}`);
    }
    return;
  }
  if (state === 'done' && args.write && !args.force) {
    console.log(`STATE done — ${DATE} is already written; nothing to do (--force writes it again)`);
    return;
  }
  if (current && !isSkeleton(current) && state !== 'done')
    console.log(`digest: WARN the page has no digest marker; it is replaced`);

  let lessons = loadLessons();
  const inputs = readInputs(SINCE);
  const c = collect({date: DATE, now: NOW, lessons, floors: diskFloors(ROOT), maxWallMinutes: maxWall(ROOT), ...inputs});
  const fs = findings(c);
  const actions = [];

  if (args.write) {
    for (const f of fs) {
      if (f.action !== 'occur') {
        f.did = 'a new lesson to add';
        actions.push(`NEW-LESSON "${f.title}" — evidence: ${f.evidence}`);
        continue;
      }
      const l = lessons.find(x => x.id === f.lesson);
      const tag = `digest ${DATE}`;
      if (l.occurrences.some(o => o.evidence.startsWith(tag))) {
        f.did = 'one more occurrence (already in the ledger)';
        actions.push(`${l.id}: the occurrence of ${DATE} is already in the ledger (resumed run).`);
        continue;
      }
      const {lesson, events} = addOccurrence(l, {
        date: DATE,
        evidence: `${tag}: ${f.evidence}`.slice(0, 300),
      });
      lessons = lessons.map(x => (x.id === lesson.id ? lesson : x));
      f.did = `one more occurrence (${lesson.occurrences.length} in all)`;
      actions.push(`${l.id}: one more occurrence (${lesson.occurrences.length} in all).`);
      for (const e of events) actions.push(`EVENT ${e.kind} ${e.id} — ${e.why}`);
    }
    saveLessons(lessons);
  }

  if (args['file-orders']) {
    const l = lessons
      .filter(needsGuard)
      .sort((a, b) => b.occurrences.length - a.occurrences.length)[0];
    if (l) {
      const marker = `<!-- lesson-guard ${l.id} -->`;
      const existing = tryRead('the work orders', () =>
        pages(`repos/${GH_REPO}/issues`, {labels: 'work-order', state: 'all'}).find(i =>
          (i.body || '').includes(marker),
        ),
      );
      if (existing) {
        lessons = lessons.map(x => (x.id === l.id ? {...x, guardOrder: `#${existing.number}`} : x));
        actions.push(`${l.id}: its guard work order is #${existing.number} (found).`);
      } else if (DRY) {
        actions.push(`${l.id}: would file a guard work order (size S).`);
      } else {
        const made = createIssue({
          title: `Guard for ${l.id}: ${l.title}`.slice(0, 120),
          body: guardOrderBody(l),
          labels: ['work-order'],
        });
        const n = String(made.url || '').match(/(\d+)$/)?.[1] || made.number;
        lessons = lessons.map(x => (x.id === l.id ? {...x, guardOrder: `#${n}`} : x));
        actions.push(`${l.id}: filed the guard work order #${n} (size S).`);
      }
      saveLessons(lessons);
    }
  }

  // A guard order for a lesson of this page is part of its line ("what the run did").
  for (const f of fs) {
    const l = f.lesson && lessons.find(x => x.id === f.lesson);
    if (l?.guardOrder?.startsWith('#') && actions.some(a => a.startsWith(`${l.id}: filed the guard work order`)))
      f.did = `${f.did || 'one more occurrence'}; guard work order ${l.guardOrder} (size S)`;
  }
  const page = render({...c, lessons}, fs);
  for (const a of actions) console.log(a);
  if (args.write) {
    writePage(page);
    console.log(`digest: wrote ${rel(PAGE)}${DRY ? ' (DRY RUN: not written)' : ''}`);
  }
  if (args.json) console.log(JSON.stringify({findings: fs, actions, notRead: c.notRead}, null, 2));
  else if (!args.write) console.log(page);
}

try {
  main();
} catch (e) {
  console.error(`digest: ${e.message}`);
  process.exit(1);
}
