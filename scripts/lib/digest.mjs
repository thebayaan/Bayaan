// @ai
//
// scripts/lib/digest.mjs — the rules of the daily digest (Graph v2, W5).
// ---------------------------------------------------------------------------
// The digest (scripts/digest.mjs, routine .claude/routines/qariah-daily-digest.md)
// reads one owner day (America/Los_Angeles) of:
//   - the close notes (`<!-- close-note v1 -->` comments on work-order issues),
//   - the run-health lines on the Daily card (#510),
//   - the owner queue (issues with the label `owner-queue`),
//   - the merged PRs, by lane,
//   - the lessons ledger,
// and names AT MOST THREE findings. Each finding matches a lesson (one more
// occurrence) or is a new lesson. No I/O here: scripts/__tests__/digest.test.mjs.
//
// Robustness (contract, "Robustness"): the run writes the skeleton page first
// (status=in-progress) and commits it. A page that stays in-progress is a run that
// died; the next run resumes it (isSkeleton) and never writes a second page.

import {matchLesson, needsGuard} from './lessons.mjs';
import {
  END_SLACK_MINUTES,
  SCHEDULE,
  ownerDate,
  parseRunHealthLine,
  zonedToUtc,
} from './run-health.mjs';

export const MAX_FINDINGS = 3;
export const CLOSE_NOTE_MARK = '<!-- close-note v1 -->';
export const DAILY_TASKS = ['triage', 'autoSprint', 'auditor'];
export const WAIT_HOURS = 48;
export const BAD_STATUSES = ['FAILED', 'STOPPED-LIMIT'];
const OUTCOMES = ['DONE', 'PARTIAL', 'BLOCKED', 'FAILED'];

/** `<!-- digest v1 date=D status=S -->` → {date, status}, or null. */
export function parseDigestMarker(text) {
  const m = String(text || '').match(
    /<!-- digest v1 date=(\d{4}-\d{2}-\d{2}) status=([a-z-]+) -->/,
  );
  return m ? {date: m[1], status: m[2]} : null;
}

/** True when the page is a skeleton that a run left (resume it). */
export function isSkeleton(text) {
  return parseDigestMarker(text)?.status === 'in-progress';
}

/** A close-note comment → its fields, or null. */
export function parseCloseNote(body) {
  const s = String(body || '');
  if (!s.includes(CLOSE_NOTE_MARK)) return null;
  const f = {};
  for (const line of s.split('\n')) {
    const m = line.match(/^\s*(outcome|prs|went-wrong|owner-interventions|lesson):\s*(.*)$/);
    if (m) f[m[1]] = m[2].trim();
  }
  const outcome = OUTCOMES.includes((f.outcome || '').toUpperCase())
    ? f.outcome.toUpperCase()
    : 'UNKNOWN';
  const iv = Number((f['owner-interventions'] || '0').match(/^\d+/)?.[0] || 0);
  const none = v => !v || /^none\.?$/i.test(v);
  return {
    outcome,
    prs: (f.prs || '').match(/#\d+/g) || [],
    wentWrong: none(f['went-wrong']) ? '' : f['went-wrong'],
    ownerInterventions: iv,
    interventionsWhy: (f['owner-interventions'] || '').replace(/^\d+\s*[—-]?\s*/, ''),
    lesson: none(f.lesson) ? '' : f.lesson,
  };
}

/**
 * The lane of a merged PR. The PR contract (Gate 2) names it in the body
 * (`Lane: session|train`, `Work order: records`). Before Gate 2, the branch decides.
 */
export function prLane(pr) {
  const body = pr.body || '';
  const ref = pr.head?.ref || '';
  if (/^Work order:\s*records\b/im.test(body)) return 'records';
  const m = body.match(/^Lane:\s*(session|train)\b/im);
  if (m) return m[1].toLowerCase();
  if (/^(retro|digest|dream|records|docs\/records)\//.test(ref)) return 'records';
  if (/^(auto-sprint|train|chore\/upstream-sync)/.test(ref)) return 'train';
  return 'session';
}

export const hasContract = pr => /^### Verification\b/m.test(pr.body || '');

/** The owner day of an ISO time. */
export const dayOf = iso => (iso ? ownerDate(Date.parse(iso)) : '');

/**
 * Collect the numbers of one day. Inputs are REST shapes; a missing input is
 * null (the page then says "not read").
 */
export function collect({
  date,
  now,
  cardComments,
  workOrderComments,
  queueIssues,
  mergedPrs,
  lessons,
  floors,
  maxWallMinutes,
}) {
  const out = {date, notRead: [], floors: floors || {}};

  // Scheduled runs.
  if (cardComments) {
    const lines = cardComments
      .map(c => ({...parseRunHealthLine(c.body), at: c.created_at}))
      .filter(l => l.task && l.date === date);
    const by = {};
    for (const l of lines) (by[l.task] ||= []).push(l);
    out.runs = lines;
    // A task is missing only when its run is due: start + its wall limit + slack has
    // passed (scripts/lib/run-health.mjs SCHEDULE). A digest of today does not call
    // the 9:30pm Auditor missing at noon.
    const due = t =>
      !SCHEDULE[t] ||
      zonedToUtc(date, SCHEDULE[t]) +
        ((maxWallMinutes || {})[t] ?? 480) * 60000 +
        END_SLACK_MINUTES * 60000 <=
        now;
    out.missing = DAILY_TASKS.filter(t => !by[t] && due(t));
    out.runCounts = {DONE: 0, SKIPPED: 0, 'STOPPED-LIMIT': 0, FAILED: 0};
    for (const l of lines)
      out.runCounts[l.status] = (out.runCounts[l.status] || 0) + 1;
  } else out.notRead.push('run-health lines');

  // Close notes.
  if (workOrderComments) {
    out.closeNotes = workOrderComments
      .filter(c => dayOf(c.created_at) === date)
      .map(c => ({...parseCloseNote(c.body), issue: c.issue, at: c.created_at}))
      .filter(n => n.outcome);
  } else out.notRead.push('close notes');

  // Owner queue.
  if (queueIssues) {
    const created = queueIssues.filter(i => dayOf(i.created_at) === date);
    const closed = queueIssues.filter(i => i.closed_at && dayOf(i.closed_at) === date);
    const open = queueIssues.filter(i => i.state === 'open');
    const waiting = open.filter(
      i =>
        now - Date.parse(i.created_at) >= WAIT_HOURS * 3600000 &&
        !(i.labels || []).some(l => (l.name || l) === 'escalated'),
    );
    const hours = closed.map(
      i => (Date.parse(i.closed_at) - Date.parse(i.created_at)) / 3600000,
    );
    out.queue = {
      closedHours: hours,
      deviceItems: created.filter(i => DEVICE_RE.test(i.title || '')).length,
      created: created.length,
      closed: closed.length,
      open: open.length,
      waiting: waiting.map(i => ({number: i.number, title: i.title, created_at: i.created_at})),
      medianHoursToClose: hours.length ? median(hours) : null,
    };
  } else out.notRead.push('owner queue');

  // Merged PRs.
  if (mergedPrs) {
    const day = mergedPrs.filter(p => p.merged_at && dayOf(p.merged_at) === date);
    const lanes = {session: 0, train: 0, records: 0};
    for (const p of day) lanes[prLane(p)]++;
    out.prs = {
      merged: day.length,
      lanes,
      withContract: day.filter(hasContract).length,
      list: day.map(p => ({number: p.number, title: p.title, lane: prLane(p), contract: hasContract(p)})),
    };
  } else out.notRead.push('merged PRs');

  out.lessons = lessons || [];
  return out;
}

function median(a) {
  const s = [...a].sort((x, y) => x - y);
  const m = Math.floor(s.length / 2);
  return Math.round((s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2) * 10) / 10;
}

/**
 * The candidate findings of a day, best first, at most MAX_FINDINGS.
 * Each: {title, evidence, text, weight, lesson (id|null), lessonTitle, action}.
 * action: 'occur' (one more occurrence of the lesson) | 'new' (a new lesson).
 */
export function findings(c) {
  const cands = [];
  const push = (title, evidence, weight, text = `${title} ${evidence}`) =>
    cands.push({title, evidence, text, weight});

  for (const r of c.runs || []) {
    if (!BAD_STATUSES.includes(r.status)) continue;
    const gb = Number(r.freeGB);
    const floor = (c.floors || {})[r.task] ?? (c.floors || {}).other;
    const low = Number.isFinite(gb) && floor != null && gb < floor;
    const free = Number.isFinite(gb)
      ? `, ${gb} GB free${low ? ` (under the disk floor of ${floor} GB)` : ''}`
      : '';
    const limit = r.status === 'STOPPED-LIMIT' || r.stop === 'rate_limit';
    push(
      `${r.task} ${r.status}${limit ? ' (usage limit)' : ''}`,
      `run-health task=${r.task} date=${r.date} status=${r.status}${free}`,
      3,
      // Only the facts that name a cause go into the match text: a run with
      // enough free space must not match the disk lesson.
      `${r.task} ${r.status}${limit ? ' usage limit' : ''}${low ? ' disk floor' : ''}`,
    );
  }
  if ((c.missing || []).length)
    push(
      `No run-health line for ${c.missing.join(', ')}`,
      `a scheduled run is missing on ${c.date}: ${c.missing.join(', ')}`,
      2,
      `missed run no line ${c.missing.join(' ')}`,
    );
  for (const n of c.closeNotes || []) {
    if (n.outcome !== 'DONE')
      push(
        `A session ended ${n.outcome}`,
        `close note on #${n.issue}: ${n.wentWrong || 'no reason given'}`,
        3,
        `${n.wentWrong} ${n.lesson}`,
      );
    else if (n.ownerInterventions > 0)
      push(
        `The owner stepped in ${n.ownerInterventions} time(s)`,
        `close note on #${n.issue}: ${n.interventionsWhy || 'no reason given'}`,
        2,
        `${n.interventionsWhy} ${n.lesson}`,
      );
    else if (n.lesson)
      push(`A session named a lesson`, `close note on #${n.issue}: ${n.lesson}`, 1, n.lesson);
  }
  const w = c.queue?.waiting || [];
  if (w.length)
    push(
      `${w.length} owner-queue item(s) wait 48 hours or more with no escalation`,
      w.slice(0, 5).map(i => `#${i.number}`).join(', '),
      2,
    );
  if (c.prs && c.prs.merged && c.prs.withContract < c.prs.merged)
    push(
      `${c.prs.merged - c.prs.withContract} of ${c.prs.merged} merged PRs had no Verification block`,
      c.prs.list.filter(p => !p.contract).slice(0, 5).map(p => `#${p.number}`).join(', '),
      1,
    );

  // Match each candidate to a lesson; one finding per lesson (the heaviest).
  const byKey = new Map();
  for (const f of cands) {
    const l = matchLesson(c.lessons || [], f.text);
    const g = {
      ...f,
      lesson: l?.id || null,
      lessonTitle: l?.title || null,
      action: l ? 'occur' : 'new',
      weight:
        f.weight +
        (l && (l.status === 'guarded' || l.status === 'proven') ? 2 : 0) +
        (l && needsGuard(l) ? 1 : 0),
      escalate: !!(l && (l.status === 'guarded' || l.status === 'proven')),
    };
    const key = g.lesson || `new:${g.title}`;
    const prev = byKey.get(key);
    if (!prev) byKey.set(key, g);
    else {
      prev.evidence += `; ${g.evidence}`;
      prev.weight = Math.max(prev.weight, g.weight) + 1;
    }
  }
  return [...byKey.values()]
    .sort((a, b) => b.weight - a.weight)
    .slice(0, MAX_FINDINGS);
}

export const AGENT_RECORD_LINE =
  'An agent record, not an owner report: the weekly retro and the dream pass read it.';

/** The page that a run writes first (step 2a): a run that dies leaves it. */
export function skeleton(date) {
  return [
    `<!-- digest v1 date=${date} status=in-progress -->`,
    `# Daily digest — ${date}`,
    '',
    AGENT_RECORD_LINE,
    '',
    '_In progress. A page that stays in progress is a run that died; the next run resumes it._',
    '',
  ].join('\n');
}

/**
 * The page (owner format of 2026-11-26: "this seems complex. can we simplify?"):
 * the date and at most three findings, one line each — what happened, the lesson id,
 * and what the run did. A day with no finding: "No finding." An input that could not be
 * read gets one line, so that "No finding." never hides a failed read.
 * Each finding may carry `did` (what the run did); else the planned action is shown.
 */
export function render(c, fs) {
  const lines = [
    `<!-- digest v1 date=${c.date} status=done -->`,
    `# Daily digest — ${c.date}`,
    '',
    AGENT_RECORD_LINE,
    '',
  ];
  if (c.notRead?.length) lines.push(`Not read: ${c.notRead.join(', ')}.`, '');
  if (!fs.length) lines.push('No finding.');
  for (const f of fs) {
    const id = f.lesson || 'new lesson';
    const did =
      f.did ||
      (f.action === 'occur' ? 'one more occurrence' : 'a new lesson to add');
    lines.push(`- ${f.title} (${f.evidence}) — ${id}${f.escalate ? ' — ESCALATE: its guard did not hold' : ''} — ${did}.`);
  }
  lines.push('');
  return lines.join('\n');
}


const DEVICE_RE = /device|phone|presence|not attached|emulator|simulator/i;

/**
 * The weekly numbers of the contract ("The weekly numbers"), from one `collect()` per
 * day of the window. `dream` is the newest dream record's marker fields (owner
 * messages come only from the Mac), or null.
 */
export function weekNumbers(days, {lessons = [], dream = null} = {}) {
  const read = k => days.every(d => d[k] !== undefined);
  const runs = days.flatMap(d => d.runs || []);
  const sumLanes = {session: 0, train: 0, records: 0};
  let merged = 0;
  let withContract = 0;
  for (const d of days)
    if (d.prs) {
      merged += d.prs.merged;
      withContract += d.prs.withContract;
      for (const k of Object.keys(sumLanes)) sumLanes[k] += d.prs.lanes[k];
    }
  const closedHours = days.flatMap(d => d.queue?.closedHours || []);
  const floors = days[0]?.floors || {};
  const lowWater = runs.filter(r => {
    const gb = Number(r.freeGB);
    const f = floors[r.task] ?? floors.other;
    return Number.isFinite(gb) && f != null && gb < f;
  });
  const st = {sentence: 0, guarded: 0, proven: 0, retired: 0};
  for (const l of lessons) st[l.status]++;
  return {
    prsByLane: read('prs') ? sumLanes : null,
    prsByGate: read('prs') ? {withContract, without: merged - withContract} : null,
    ownerMessagesPerDay:
      dream && Number.isFinite(dream.ownerMessages) && dream.days
        ? Math.round((dream.ownerMessages / dream.days) * 10) / 10
        : null,
    queueMedianHoursToAnswer: closedHours.length ? median(closedHours) : null,
    queueAsked: read('queue') ? days.reduce((s, d) => s + d.queue.created, 0) : null,
    diskLowWater: read('runs') ? lowWater.length : null,
    devicePresenceMisses: read('queue') ? days.reduce((s, d) => s + (d.queue.deviceItems || 0), 0) : null,
    rateLimitStops: read('runs')
      ? runs.filter(r => r.status === 'STOPPED-LIMIT' || r.stop === 'rate_limit').length
      : null,
    lessons: {...st, needsGuard: lessons.filter(needsGuard).map(l => l.id), escalated: lessons.filter(l => l.escalated).map(l => l.id)},
  };
}

/** The rows for the "The numbers" table of the weekly retro. */
export function weekRows(w) {
  const nr = v => (v == null ? 'not read' : String(v));
  return [
    ['PRs by lane: session / train / records', w.prsByLane ? `${w.prsByLane.session} / ${w.prsByLane.train} / ${w.prsByLane.records}` : 'not read'],
    ['PRs by gate: with a Verification block / without', w.prsByGate ? `${w.prsByGate.withContract} / ${w.prsByGate.without}` : 'not read'],
    ['Owner messages per day (the dream record)', nr(w.ownerMessagesPerDay)],
    ['Owner queue: items asked / median hours to answer', `${nr(w.queueAsked)} / ${nr(w.queueMedianHoursToAnswer)}`],
    ['Disk low-water events (a run under its disk floor)', nr(w.diskLowWater)],
    ['Device-presence misses (owner-queue items about a device)', nr(w.devicePresenceMisses)],
    ['`rate_limit` stops', nr(w.rateLimitStops)],
    [
      'Lessons: sentence / guarded / proven / retired; need a guard; escalated',
      `${w.lessons.sentence} / ${w.lessons.guarded} / ${w.lessons.proven} / ${w.lessons.retired}; ${w.lessons.needsGuard.join(', ') || 'none'}; ${w.lessons.escalated.join(', ') || 'none'}`,
    ],
  ];
}

/** `<!-- dream v1 date=D status=S owner-messages=N days=M -->` → fields, or null. */
export function parseDreamMarker(text) {
  const m = String(text || '').match(/<!-- dream v1 date=(\S+) status=(\S+) owner-messages=(\d+) days=(\d+) -->/);
  return m ? {date: m[1], status: m[2], ownerMessages: Number(m[3]), days: Number(m[4])} : null;
}
