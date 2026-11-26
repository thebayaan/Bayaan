// @ai
//
// scripts/lib/lessons.mjs — the rules of the lessons ledger (Graph v2, W5).
// ---------------------------------------------------------------------------
// The ledger is docs/operations/lessons.ndjson, one JSON object on each line
// (contract: docs/operations/graph-v2.md, "The lessons ledger"). No I/O here,
// so scripts/__tests__/lessons.test.mjs covers every rule.
//
// The rule of the ledger: the SECOND occurrence of a lesson becomes a guard (a
// hook, a CI check or a script with a test), not a sentence. needsGuard() names
// those lessons; the daily digest files one work order of size S for each.
//
// Status:
//   sentence  the lesson is a rule in words only (or nothing yet)
//   guarded   a hook, a check or a script stops it; `guard` names it and its test,
//             `guardSince` is the date the guard merged
//   proven    no recurrence for PROVEN_DAYS (4 weeks)
//   retired   the cause is gone (a retired system); the metric no longer runs
//
// A recurrence after `guardSince` is an ESCALATION: the guard did not hold.

export const STATUSES = ['sentence', 'guarded', 'proven', 'retired'];
export const PROVEN_DAYS = 28;
export const HOSTS = ['any', 'mac'];
const DAY = 86400000;

const ID_RE = /^L-\d{3}$/;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** Parse the NDJSON text. Throws on a bad line, with its line number. */
export function parseLedger(text) {
  const out = [];
  String(text || '')
    .split('\n')
    .forEach((raw, i) => {
      const line = raw.trim();
      if (!line) return;
      let o;
      try {
        o = JSON.parse(line);
      } catch (e) {
        throw new Error(`lessons.ndjson line ${i + 1}: not JSON (${e.message})`);
      }
      out.push(o);
    });
  return out;
}

/** One line for each lesson, in id order. Ends with a newline. */
export function formatLedger(lessons) {
  return (
    [...lessons]
      .sort((a, b) => a.id.localeCompare(b.id))
      .map(l => JSON.stringify(l))
      .join('\n') + '\n'
  );
}

/** A list of problems. Empty = valid. */
export function validateLesson(l) {
  const p = [];
  if (!ID_RE.test(l.id || '')) p.push(`bad id ${JSON.stringify(l.id)}`);
  if (!l.title) p.push('no title');
  if (!DATE_RE.test(l.firstSeen || '')) p.push('bad firstSeen');
  if (!STATUSES.includes(l.status)) p.push(`bad status ${l.status}`);
  if (!Array.isArray(l.occurrences) || !l.occurrences.length)
    p.push('no occurrence');
  else
    for (const o of l.occurrences)
      if (!DATE_RE.test(o.date || '') || !o.evidence)
        p.push(`bad occurrence ${JSON.stringify(o)}`);
  if (l.status !== 'retired' && !l.metric) p.push('no metric');
  if (l.metricHost && !HOSTS.includes(l.metricHost))
    p.push(`bad metricHost ${l.metricHost}`);
  if (l.status === 'guarded' && !l.guard) p.push('guarded with no guard');
  if (l.status === 'guarded' && !DATE_RE.test(l.guardSince || ''))
    p.push('guarded with no guardSince');
  if (l.match) {
    try {
      new RegExp(l.match, 'i');
    } catch {
      p.push('bad match regex');
    }
  }
  return p;
}

/** Problems of the whole ledger: each lesson, and duplicate ids. */
export function validateLedger(lessons) {
  const p = [];
  const seen = new Set();
  for (const l of lessons) {
    for (const x of validateLesson(l)) p.push(`${l.id}: ${x}`);
    if (seen.has(l.id)) p.push(`${l.id}: duplicate id`);
    seen.add(l.id);
  }
  return p;
}

export function nextId(lessons) {
  const n = lessons.reduce(
    (m, l) => Math.max(m, Number((l.id || '').slice(2)) || 0),
    0,
  );
  return `L-${String(n + 1).padStart(3, '0')}`;
}

/** The newest occurrence date, or firstSeen. */
export function lastSeen(l) {
  return (l.occurrences || [])
    .map(o => o.date)
    .reduce((m, d) => (d > m ? d : m), l.firstSeen || '');
}

const days = (a, b) => Math.floor((Date.parse(b) - Date.parse(a)) / DAY);

/**
 * Add one occurrence. Returns {lesson, events}. An event is
 * {kind:'escalate'|'needs-guard', id, why}.
 */
export function addOccurrence(l, {date, evidence}) {
  if (!DATE_RE.test(date || '')) throw new Error(`bad date ${date}`);
  if (!evidence) throw new Error('an occurrence needs evidence');
  const next = {
    ...l,
    occurrences: [...(l.occurrences || []), {date, evidence}],
  };
  const events = [];
  if (
    (l.status === 'guarded' || l.status === 'proven') &&
    l.guardSince &&
    date >= l.guardSince
  ) {
    next.status = 'guarded';
    next.escalated = date;
    events.push({
      kind: 'escalate',
      id: l.id,
      why: `recurred on ${date} (${evidence}) after its guard ${l.guard} merged on ${l.guardSince}`,
    });
  } else if (l.status === 'proven') {
    next.status = 'sentence';
  }
  if (needsGuard(next))
    events.push({
      kind: 'needs-guard',
      id: l.id,
      why: `${next.occurrences.length} occurrences and no guard`,
    });
  return {lesson: next, events};
}

/** The second occurrence becomes a guard: true when a lesson still has none. */
export function needsGuard(l) {
  return (
    l.status === 'sentence' &&
    (l.occurrences || []).length >= 2 &&
    !l.guardOrder
  );
}

/**
 * Apply one metric result (the dream pass, `lessons.mjs check`).
 * count: a number, or null when the metric did not run (error).
 * Returns {lesson, events}.
 */
export function applyCheck(l, {date, count, error, since}) {
  if (l.status === 'retired') return {lesson: l, events: []};
  const base = {
    ...l,
    lastCheck: {date, count: count ?? null, ...(error ? {error} : {})},
  };
  if (count == null) return {lesson: base, events: []};
  if (count > 0) {
    return addOccurrence(base, {
      date,
      evidence: `metric: ${count} since ${since || l.lastCheck?.date || l.firstSeen}`,
    });
  }
  // Quiet. Four quiet weeks since the last occurrence (and since the guard) = proven.
  const quietFrom = [lastSeen(l), l.guardSince || ''].reduce((m, d) =>
    d > m ? d : m,
  );
  if (
    (l.status === 'guarded' || l.status === 'sentence') &&
    days(quietFrom, date) >= PROVEN_DAYS
  ) {
    return {
      lesson: {...base, status: 'proven', provenOn: date},
      events: [{kind: 'proven', id: l.id, why: `quiet since ${quietFrom}`}],
    };
  }
  return {lesson: base, events: []};
}

/**
 * Does a finding text match a lesson? The lesson's `match` is a regex
 * (case-insensitive). Returns the first lesson that matches, or null.
 * A retired lesson never matches.
 */
export function matchLesson(lessons, text) {
  for (const l of lessons) {
    if (l.status === 'retired' || !l.match) continue;
    if (new RegExp(l.match, 'i').test(text)) return l;
  }
  return null;
}

/** Counts by status, for the weekly retro ("the state of each lesson"). */
export function stateSummary(lessons) {
  const s = Object.fromEntries(STATUSES.map(k => [k, 0]));
  for (const l of lessons) s[l.status] = (s[l.status] || 0) + 1;
  return {
    ...s,
    needsGuard: lessons.filter(needsGuard).map(l => l.id),
    escalated: lessons.filter(l => l.escalated).map(l => l.id),
  };
}

/** The body of the size-S work order that turns a lesson into a guard. */
export function guardOrderBody(l, {holder = 'qariah-daily-digest'} = {}) {
  return [
    `<!-- lesson-guard ${l.id} -->`,
    `The lesson ${l.id} has ${l.occurrences.length} occurrences and no guard. The rule of`,
    '`docs/operations/lessons.ndjson`: the second occurrence becomes a guard (a hook, a CI',
    'check or a script, with a test), not a sentence.',
    '',
    `**${l.id} — ${l.title}**`,
    '',
    'Occurrences:',
    ...l.occurrences.map(o => `- ${o.date}: ${o.evidence}`),
    '',
    `Metric: \`${l.metric}\``,
    '',
    '### Work order',
    '',
    'size: S',
    `holder: ${holder}`,
    `branch: qariah/guard-${l.id.toLowerCase()}`,
    'worktree: none yet',
    `files: ${l.guardFiles || 'scripts/**, .claude/hooks/**, scripts/__tests__/**'}`,
    'devices: none',
    'upstream: qariah-only — none',
    `scope: Add a guard that stops "${l.title}", with a test; set ${l.id} to guarded in the ledger.`,
    '',
    `When the guard merges: \`node scripts/lessons.mjs guard ${l.id} --guard="<path and its test>"\`.`,
  ].join('\n');
}
