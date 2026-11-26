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
// A window is `start`..`end` in `timezone` (only "UTC" is supported). A window whose
// end is before its start runs over midnight. `days` is optional: a list of week days
// (0 = Sunday); without it, the window is every day.

const MIN_PER_DAY = 24 * 60;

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
  if ((budget.timezone || 'UTC') !== 'UTC')
    out.push('usageBudget.timezone must be "UTC"');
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

/** True when the UTC time `now` is inside window `w`. */
export function inWindow(w, now) {
  const start = parseClock(w.start);
  const end = parseClock(w.end);
  const t = now.getUTCHours() * 60 + now.getUTCMinutes();
  const day = now.getUTCDay();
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
  const t = now.getUTCHours() * 60 + now.getUTCMinutes();
  let best = null;
  for (const w of budget.windows || []) {
    if ((w.for || []).includes(task)) continue;
    const start = parseClock(w.start);
    for (let d = 0; d < 8; d++) {
      const day = (now.getUTCDay() + d) % 7;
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
  const open = (budget.windows || []).filter(w => inWindow(w, now));
  const own = open.find(w => (w.for || []).includes(task));
  if (own)
    return {
      verdict: 'priority',
      window: own.name,
      reason: `${task} owns the open window "${own.name}" (${own.start}-${own.end} UTC)`,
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
    reason: `the window "${foreign.name}" (${foreign.start}-${foreign.end} UTC) belongs to ${foreign.for.join(', ')}`,
    minutesToNextWindow,
  };
}
