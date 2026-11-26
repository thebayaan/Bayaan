// @ai
//
// scripts/lib/usage-budget.mjs — the Usage Budget of Graph v2 (decision D6 A).
// Pure functions; no I/O. scripts/__tests__/usage-budget.test.mjs covers each rule.
//
// The policy block `usageBudget` in docs/operations/auto-sprint-policy.json names the
// priority windows. In its window, a priority task (the train, the Auditor) has the
// Claude usage limit first. A gated task (a scoped worker) that starts in a window
// that is not its own waits (the run ends SKIPPED, and the next firing tries again),
// or, with `inWindow: "cheaper"`, runs with every step on the cheaper model.
//
// A window is `start`..`end` in `timezone`, an IANA zone such as "America/Los_Angeles" (the
// scheduled tasks fire in Pacific time, so the windows follow PST and PDT with them; a UTC
// window drifts one hour at each change, review 2026-11-26). A window whose end is before
// its start runs over midnight. `days` is optional: a list of local week days (0 = Sunday);
// without it, the window is every day. The minutes to the next window count local clock
// minutes, so they are one hour wrong across a change of PST and PDT.

const MIN_PER_DAY = 24 * 60;
const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

/** True when `tz` is a time zone that Intl knows. */
export function validZone(tz) {
  try {
    new Intl.DateTimeFormat('en-US', {timeZone: tz}).format(new Date(0));
    return true;
  } catch {
    return false;
  }
}

/** The local clock of `now` in `tz` → {t: minutes after local midnight, day: 0 = Sunday}. */
export function localClock(now, tz = 'UTC') {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', {
      timeZone: tz,
      hourCycle: 'h23',
      hour: '2-digit',
      minute: '2-digit',
      weekday: 'short',
    })
      .formatToParts(now)
      .map(p => [p.type, p.value]),
  );
  return {
    t: (Number(parts.hour) % 24) * 60 + Number(parts.minute),
    day: WEEKDAYS.indexOf(parts.weekday),
  };
}

/** "HH:MM" → minutes after midnight, or null. */
export function parseClock(text) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(text || '').trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  if (h > 23 || min > 59) return null;
  return h * 60 + min;
}

/** Problems in a usageBudget block; an empty list = valid. */
export function validate(budget) {
  const out = [];
  if (!budget || typeof budget !== 'object') return ['usageBudget is missing'];
  if (!validZone(budget.timezone || 'UTC'))
    out.push('usageBudget.timezone must be an IANA time zone, such as "America/Los_Angeles"');
  if (!Array.isArray(budget.windows) || budget.windows.length === 0)
    out.push('usageBudget.windows must be a non-empty list');
  for (const [i, w] of (budget.windows || []).entries()) {
    if (!w || !w.name) out.push(`windows[${i}] has no name`);
    if (!Array.isArray(w && w.for) || w.for.length === 0)
      out.push(`windows[${i}] has no "for" tasks`);
    if (parseClock(w && w.start) === null)
      out.push(`windows[${i}].start is not HH:MM`);
    if (parseClock(w && w.end) === null)
      out.push(`windows[${i}].end is not HH:MM`);
  }
  if (!Array.isArray(budget.gated)) out.push('usageBudget.gated must be a list');
  if (!['wait', 'cheaper'].includes(budget.inWindow))
    out.push('usageBudget.inWindow must be "wait" or "cheaper"');
  return out;
}

/** True when the time `now` is inside window `w`, read in time zone `tz`. */
export function inWindow(w, now, tz = 'UTC') {
  const start = parseClock(w.start);
  const end = parseClock(w.end);
  const {t, day} = localClock(now, tz);
  const prevDay = (day + 6) % 7;
  const dayOk = d => !Array.isArray(w.days) || w.days.includes(d);
  if (start === end) return false;
  if (start < end) return t >= start && t < end && dayOk(day);
  // Over midnight: the part after the start belongs to today, the part before the
  // end belongs to the window that started yesterday.
  if (t >= start) return dayOk(day);
  if (t < end) return dayOk(prevDay);
  return false;
}

/** Minutes from `now` to the next start of any window that is not for `task`. */
export function minutesToNextForeignWindow(budget, task, now) {
  const {t, day: today} = localClock(now, budget.timezone || 'UTC');
  let best = null;
  for (const w of budget.windows || []) {
    if ((w.for || []).includes(task)) continue;
    const start = parseClock(w.start);
    for (let d = 0; d < 8; d++) {
      const day = (today + d) % 7;
      if (Array.isArray(w.days) && !w.days.includes(day)) continue;
      const delta = d * MIN_PER_DAY + start - t;
      if (delta <= 0) continue;
      if (best === null || delta < best) best = delta;
      break;
    }
  }
  return best;
}

/**
 * The verdict for a task that starts at `now`.
 * → {verdict: 'run'|'priority'|'wait'|'cheaper', window, reason, minutesToNextWindow}
 *   run      = no window applies; run on the default model as the skill says.
 *   priority = the task owns the open window.
 *   wait     = a gated task in another task's window: end SKIPPED, try at the next firing.
 *   cheaper  = a gated task in another task's window, inWindow "cheaper": every step on
 *              the cheaper model (the qariah-runner agent); the main thread only routes.
 */
export function decide(budget, task, now) {
  const minutesToNextWindow = minutesToNextForeignWindow(budget, task, now);
  const tz = budget.timezone || 'UTC';
  const open = (budget.windows || []).filter(w => inWindow(w, now, tz));
  const own = open.find(w => (w.for || []).includes(task));
  if (own)
    return {
      verdict: 'priority',
      window: own.name,
      reason: `${task} owns the open window "${own.name}" (${own.start}-${own.end} ${tz})`,
      minutesToNextWindow,
    };
  const foreign = open[0];
  if (!foreign || !(budget.gated || []).includes(task))
    return {
      verdict: 'run',
      window: null,
      reason: foreign
        ? `${task} is not gated; the window "${foreign.name}" does not stop it`
        : 'no priority window is open',
      minutesToNextWindow,
    };
  const verdict = budget.inWindow === 'cheaper' ? 'cheaper' : 'wait';
  return {
    verdict,
    window: foreign.name,
    reason: `the window "${foreign.name}" (${foreign.start}-${foreign.end} ${tz}) belongs to ${foreign.for.join(', ')}`,
    minutesToNextWindow,
  };
}
