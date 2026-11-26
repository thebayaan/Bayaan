#!/usr/bin/env node
// @ai
//
// scripts/upstream-queue.mjs — the open Qariah PRs on thebayaan/Bayaan.
// ---------------------------------------------------------------------------
//   node scripts/upstream-queue.mjs list [--json] [--limit=<n>] [--ping-days=7] [--now=<ISO>] [--from=<file>]
//   node scripts/upstream-queue.mjs check            exit 0 (no limit), or 1 over a --limit=<n>
//   node scripts/upstream-queue.mjs round-up --out=<file>   writes the draft comment; never posts
//   node scripts/upstream-queue.mjs snapshot --out=<file>   writes the raw queue (the GitHub Action)
//   node scripts/upstream-queue.mjs inbox [--json] [--out=<file>] [--bots]   the comments we have not answered
//
// Reads GitHub REST through `gh api` (read-only). `list` prints the table (or
// JSON) with the age and the last activity of each PR, and who it waits on.
// `check` is the guard the Steward runs before it proposes a new upstream post.
// `inbox` prints, for each open PR, every conversation comment, review body
// and inline comment that came after our last word (rules: inboxItem() in the
// lib). A review round starts from it. A snapshot from before 2026-11-26 has
// no inline comments; then `inbox` says so.
// `round-up` writes the text when the oldest PR that waits on the maintainer
// has waited `--ping-days` or more (default 7); it writes nothing otherwise.
// Rules: scripts/lib/upstream-queue.mjs. Exit 2 = usage or a GitHub error.
//
// A cloud session cannot read thebayaan/Bayaan (#1104: 403 on the token and
// on the public API). Then the script reads the snapshot that
// .github/workflows/upstream-queue-snapshot.yml writes each day to the branch
// `data/upstream-queue` of this repository. `--from=<file>` reads a snapshot
// file directly.

import {execFileSync} from 'node:child_process';
import {readFileSync, writeFileSync} from 'node:fs';
import {
  inboxItem,
  ownerFromRemote,
  queueItem,
  renderInbox,
  renderTable,
  roundUpText,
  summarize,
} from './lib/upstream-queue.mjs';

const UPSTREAM = process.env.UPSTREAM_REPO || 'thebayaan/Bayaan';

function parseArgs(argv) {
  const o = {_: []};
  for (const a of argv) {
    const m = /^--([a-z-]+)(?:=(.*))?$/.exec(a);
    if (m) o[m[1]] = m[2] === undefined ? true : m[2];
    else o._.push(a);
  }
  return o;
}

function joinPages(out) {
  // --paginate concatenates arrays; join them.
  return JSON.parse(
    '[' +
      out
        .trim()
        .replace(/\]\s*\[/g, ',')
        .replace(/^\[|\]$/g, '') +
      ']',
  );
}

// A cloud session's `gh` token can be scoped to this repository only, and
// then GitHub answers 403 for thebayaan/Bayaan. The repository is public, so
// read it without a token: one page of 100 items, inside the limit of 60
// unauthenticated requests an hour.
function publicApi(path) {
  const url = `https://api.github.com/${path}`;
  const out = execFileSync(
    'curl',
    ['-fsSL', '-H', 'Accept: application/vnd.github+json', url],
    {encoding: 'utf8'},
  );
  return JSON.parse(out);
}

let tokenRefused = false;
function api(path) {
  if (!tokenRefused) {
    try {
      return joinPages(
        execFileSync('gh', ['api', '--paginate', path], {
          encoding: 'utf8',
          stdio: ['ignore', 'pipe', 'pipe'],
        }),
      );
    } catch (e) {
      const why = `${e.stderr || ''} ${e.message || ''}`;
      if (!/\b(401|403|404)\b|not accessible|Bad credentials/i.test(why)) {
        throw e;
      }
      tokenRefused = true;
      console.error(
        'upstream-queue: the gh token cannot read the upstream repository; reading it without a token',
      );
    }
  }
  return publicApi(path);
}

const SNAPSHOT_BRANCH = 'data/upstream-queue';
const SNAPSHOT_FILE = 'upstream-queue.json';
const SNAPSHOT_STALE_DAYS = 3;

function whoAmI(o) {
  return (
    o.author ||
    process.env.UPSTREAM_AUTHOR ||
    ownerFromRemote(
      execFileSync('git', ['remote', 'get-url', 'origin'], {
        encoding: 'utf8',
      }),
    ) ||
    execFileSync('gh', ['api', 'user', '--jq', '.login'], {
      encoding: 'utf8',
    }).trim()
  );
}

// The raw queue: each open PR of ours, with its comments and reviews.
function readLive(o) {
  const me = whoAmI(o);
  const prs = api(`repos/${UPSTREAM}/pulls?state=open&per_page=100`).filter(
    p => p.user && p.user.login === me,
  );
  return {
    upstream: UPSTREAM,
    author: me,
    fetchedAt: new Date().toISOString(),
    prs: prs.map(pr => ({
      pr,
      comments: api(
        `repos/${UPSTREAM}/issues/${pr.number}/comments?per_page=100`,
      ),
      reviews: api(`repos/${UPSTREAM}/pulls/${pr.number}/reviews?per_page=100`),
      // @ai: the inline review comments, for `inbox`.
      reviewComments: api(
        `repos/${UPSTREAM}/pulls/${pr.number}/comments?per_page=100`,
      ),
    })),
  };
}

function readSnapshotBranch() {
  execFileSync('git', ['fetch', '-q', 'origin', SNAPSHOT_BRANCH], {
    stdio: ['ignore', 'ignore', 'pipe'],
  });
  return JSON.parse(
    execFileSync('git', ['show', `FETCH_HEAD:${SNAPSHOT_FILE}`], {
      encoding: 'utf8',
    }),
  );
}

function readRaw(o) {
  if (o.from) return JSON.parse(readFileSync(o.from, 'utf8'));
  try {
    return readLive(o);
  } catch (live) {
    let snap;
    try {
      snap = readSnapshotBranch();
    } catch {
      throw live;
    }
    const age = (Date.now() - Date.parse(snap.fetchedAt)) / 86400000;
    console.error(
      `upstream-queue: the live read failed (${
        String(live.message).split('\n')[0]
      }); read the snapshot of ${
        snap.fetchedAt
      } from the branch ${SNAPSHOT_BRANCH}${
        age > SNAPSHOT_STALE_DAYS
          ? ` — STALE: ${Math.floor(
              age,
            )} days old, check the upstream-queue-snapshot workflow`
          : ''
      }`,
    );
    return snap;
  }
}

function readQueue(o) {
  const raw = readRaw(o);
  const now = o.now || new Date().toISOString();
  const items = raw.prs.map(({pr, comments, reviews}) => {
    const lc = comments[comments.length - 1];
    const lr = reviews[reviews.length - 1];
    return queueItem(
      pr,
      {
        lastComment: lc ? {user: lc.user.login, at: lc.created_at} : undefined,
        lastReview: lr
          ? {user: lr.user.login, state: lr.state, at: lr.submitted_at}
          : undefined,
      },
      {now, us: raw.author},
    );
  });
  return summarize(items, {
    limit: Number(o.limit) || undefined,
    pingDays: Number(o['ping-days']) || undefined,
  });
}

const o = parseArgs(process.argv.slice(2));
const cmd = o._[0];
try {
  if (cmd === 'list') {
    const s = readQueue(o);
    if (o.json) console.log(JSON.stringify(s, null, 2));
    else process.stdout.write(renderTable(s));
  } else if (cmd === 'snapshot') {
    if (!o.out) throw new Error('snapshot needs --out=<file>');
    const raw = readLive(o);
    writeFileSync(o.out, JSON.stringify(raw, null, 2) + '\n');
    console.log(
      `${raw.prs.length} open PRs of ${raw.author} written to ${o.out}`,
    );
  } else if (cmd === 'inbox') {
    // @ai-start
    const raw = readRaw(o);
    const items = raw.prs.map(p =>
      inboxItem(p.pr, p, {us: raw.author, bots: !!o.bots}),
    );
    if (raw.prs.some(p => !p.reviewComments)) {
      console.error(
        'upstream-queue: the snapshot has no inline review comments; run the inbox on a Mac with gh, or after the next snapshot',
      );
    }
    const text = o.json
      ? JSON.stringify(items, null, 2) + '\n'
      : renderInbox(items, {fetchedAt: raw.fetchedAt});
    if (o.out) {
      writeFileSync(o.out, text);
      const n = items.reduce((k, i) => k + i.open.length, 0);
      console.log(`${n} open item(s) written to ${o.out}`);
    } else {
      process.stdout.write(text);
    }
    // @ai-end
  } else if (cmd === 'check') {
    const s = readQueue(o);
    console.log(
      `${s.open} open${s.limit == null ? ' (no limit)' : ` of ${s.limit}`}: ${
        s.canPropose
          ? 'a new upstream post is allowed'
          : 'REFUSED — the queue is over its limit; no new upstream post'
      }`,
    );
    process.exit(s.canPropose ? 0 : 1);
  } else if (cmd === 'round-up') {
    const s = readQueue(o);
    const text = roundUpText(s, {
      pingDays: Number(o['ping-days']) || undefined,
    });
    if (!text) {
      console.log(
        `no round-up due: the oldest wait on the maintainer is ${s.oldestIdleDays} days`,
      );
    } else if (o.out) {
      writeFileSync(o.out, text);
      console.log(`round-up draft written to ${o.out} (not posted)`);
    } else {
      process.stdout.write(text);
    }
  } else {
    console.error(
      'usage: node scripts/upstream-queue.mjs <list|check|round-up|snapshot|inbox> [--json] [--out=<file>] [--from=<file>] [--limit=<n>] [--ping-days=7] [--bots]',
    );
    process.exit(2);
  }
} catch (e) {
  console.error(`upstream-queue: ${e.message}`);
  process.exit(2);
}
