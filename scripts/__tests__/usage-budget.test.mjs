// @ai
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {
  decide,
  inWindow,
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
