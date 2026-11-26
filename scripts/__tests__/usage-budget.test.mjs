// @ai
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {
  decide,
  inWindow,
  localClock,
  minutesToNextForeignWindow,
  parseClock,
  validate,
} from '../lib/usage-budget.mjs';

const budget = {
  timezone: 'UTC',
  windows: [
    {name: 'train', for: ['autoSprint'], start: '23:00', end: '04:00'},
    {name: 'auditor', for: ['auditor'], start: '05:30', end: '13:30'},
  ],
  gated: ['worker'],
  inWindow: 'wait',
  cheaperModel: 'sonnet',
};
const at = iso => new Date(iso);

test('parseClock reads HH:MM and refuses junk', () => {
  assert.equal(parseClock('23:10'), 23 * 60 + 10);
  assert.equal(parseClock('7:05'), 7 * 60 + 5);
  assert.equal(parseClock('24:00'), null);
  assert.equal(parseClock('noon'), null);
});

test('the policy block in the repository is valid', () => {
  const p = JSON.parse(
    readFileSync(new URL('../../docs/operations/auto-sprint-policy.json', import.meta.url), 'utf8'),
  );
  assert.deepEqual(validate(p.usageBudget), []);
  assert.ok(p.usageBudget.gated.includes('worker'));
});

test('validate names each fault', () => {
  assert.ok(validate(null).length > 0);
  assert.ok(validate({...budget, inWindow: 'maybe'}).some(x => x.includes('inWindow')));
  assert.ok(validate({...budget, windows: [{name: 'x', for: [], start: '1', end: '2'}]}).length >= 3);
});

test('a window over midnight holds both sides of midnight', () => {
  const w = budget.windows[0];
  assert.equal(inWindow(w, at('2026-11-26T23:10:00Z')), true);
  assert.equal(inWindow(w, at('2026-11-27T03:59:00Z')), true);
  assert.equal(inWindow(w, at('2026-11-27T04:00:00Z')), false);
  assert.equal(inWindow(w, at('2026-11-26T22:59:00Z')), false);
});

test('days limit a window, and the early part of an overnight window is the day before', () => {
  const w = {name: 'x', for: ['a'], start: '23:00', end: '02:00', days: [4]}; // Thursday
  assert.equal(inWindow(w, at('2026-11-26T23:30:00Z')), true); // Thursday night
  assert.equal(inWindow(w, at('2026-11-27T01:00:00Z')), true); // Friday early = Thursday's window
  assert.equal(inWindow(w, at('2026-11-28T01:00:00Z')), false); // Saturday early = Friday's
});

test('the train owns its window', () => {
  const r = decide(budget, 'autoSprint', at('2026-11-26T23:15:00Z'));
  assert.equal(r.verdict, 'priority');
  assert.equal(r.window, 'train');
});

test('a worker in the train window waits', () => {
  const r = decide(budget, 'worker', at('2026-11-27T01:00:00Z'));
  assert.equal(r.verdict, 'wait');
  assert.equal(r.window, 'train');
});

test('a worker in the auditor window waits, or goes cheaper when the policy says so', () => {
  assert.equal(decide(budget, 'worker', at('2026-11-27T06:00:00Z')).verdict, 'wait');
  assert.equal(
    decide({...budget, inWindow: 'cheaper'}, 'worker', at('2026-11-27T06:00:00Z')).verdict,
    'cheaper',
  );
});

test('a worker outside every window runs, and knows when the next window opens', () => {
  const r = decide(budget, 'worker', at('2026-11-26T15:30:00Z'));
  assert.equal(r.verdict, 'run');
  assert.equal(r.minutesToNextWindow, 7 * 60 + 30);
});

test('a task that is not gated runs in a foreign window', () => {
  assert.equal(decide(budget, 'retro', at('2026-11-27T01:00:00Z')).verdict, 'run');
});

test('the next foreign window skips the task own window', () => {
  // At 22:00 the train window is 60 minutes away; for the train itself, the next
  // foreign window is the auditor window at 05:30.
  assert.equal(minutesToNextForeignWindow(budget, 'worker', at('2026-11-26T22:00:00Z')), 60);
  assert.equal(minutesToNextForeignWindow(budget, 'autoSprint', at('2026-11-26T22:00:00Z')), 7 * 60 + 30);
});

// The windows in Pacific time (review 2026-11-26): the tasks fire in Pacific time, so a UTC
// window protects nothing after the change to PDT. One date in PST, one in PDT.
test('the repository windows follow the tasks through PST and PDT', () => {
  const p = JSON.parse(
    readFileSync(new URL('../../docs/operations/auto-sprint-policy.json', import.meta.url), 'utf8'),
  );
  const b = p.usageBudget;
  assert.equal(b.timezone, 'America/Los_Angeles');
  const cases = [
    // [UTC time, task, verdict, the local time it stands for]
    ['2026-11-26T23:10:00Z', 'autoSprint', 'priority', 'PST Thu 15:10, the train fires'],
    ['2027-03-15T22:10:00Z', 'autoSprint', 'priority', 'PDT Mon 15:10, the train fires'],
    ['2026-11-27T05:33:00Z', 'auditor', 'priority', 'PST Thu 21:33, the Auditor fires'],
    ['2027-03-16T04:33:00Z', 'auditor', 'priority', 'PDT Mon 21:33, the Auditor fires'],
    ['2026-11-27T00:00:00Z', 'worker', 'wait', 'PST Thu 16:00, in the train window'],
    ['2027-03-15T23:00:00Z', 'worker', 'wait', 'PDT Mon 16:00, in the train window'],
    ['2026-11-29T12:00:00Z', 'worker', 'run', 'PST Sun 04:00, after the Auditor window'],
    ['2027-03-14T11:00:00Z', 'worker', 'run', 'PDT Sun 04:00, after the Auditor window'],
    ['2026-11-27T19:30:00Z', 'worker', 'run', 'PST Fri 11:30, a worker firing'],
    ['2027-03-15T18:30:00Z', 'worker', 'run', 'PDT Mon 11:30, a worker firing'],
  ];
  for (const [iso, task, verdict, what] of cases)
    assert.equal(decide(b, task, at(iso)).verdict, verdict, `${what} (${iso})`);
  assert.equal(decide(b, 'worker', at('2026-11-27T19:30:00Z')).minutesToNextWindow, 210);
  assert.equal(decide(b, 'worker', at('2027-03-15T18:30:00Z')).minutesToNextWindow, 210);
});

test('localClock reads the local hour and week day; validate refuses an unknown zone', () => {
  assert.deepEqual(localClock(at('2026-11-27T07:59:00Z'), 'America/Los_Angeles'), {t: 23 * 60 + 59, day: 4});
  assert.deepEqual(localClock(at('2027-03-15T07:59:00Z'), 'America/Los_Angeles'), {t: 0 * 60 + 59, day: 1});
  assert.ok(validate({...budget, timezone: 'Mars/Olympus'}).some(x => x.includes('timezone')));
  assert.deepEqual(validate({...budget, timezone: 'America/Los_Angeles'}), []);
});
