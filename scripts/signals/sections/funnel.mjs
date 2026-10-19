// @ai
//
// Signals snapshot section `funnel`: how far each install got, over its whole
// life to dataThrough. Two populations, each in total and by platform:
//
//   all     every install from the first organic event to dataThrough
//   aged30  installs whose day 0 (the LA day of the first organic event) is
//           30 or more days before dataThrough: day 0 <= dataThrough - 30.
//           For them the 30-day window below does not hold day 0, so "still
//           monthly active" means they came back.
//
// The steps (an install counts in a step when it EVER sent one of its events):
//
//   installed     Application Installed or Application Updated
//   opened        cold_start_began
//   pastLoading   splash_hidden
//   loggedIn      sign_in_succeeded, or onboarding_completed with signed_in = true
//   started       playback_started or mushaf_page_opened         (extra row)
//   reallyUsed    meaningful_listen, mushaf_page_read or
//                 playback_completed                              (extra row)
//   mau           any event in the 30 LA days that end on dataThrough
//                 ("still monthly active")
//   churned       no event in those 30 days (installs - mau)
//
// The event conditions of the first six steps are the Daily card's journey
// (scripts/daily-card.mjs, STEPS and stepCond), so the funnel and the card
// agree on what each step means; the test checks that they stay the same. An
// event that came later than the install is missing for older installs: the
// definitions give each step's first organic event. "Logged in" is a floor
// (the card says why).
//
// One install = one person_id; its platform is the first $os_name it sent
// (iPadOS counts as iOS; none = unknown). All versions, lab devices excluded.

import {labExclusionSQL, sqlList} from '../../lib/lab-exclusion.mjs';
import {addDays, cell, laDaySQL, laDaysWhere} from '../lib/rules.mjs';

export const name = 'funnel';
export const required = false;

// The PostHog project holds no event before 2026-05-07 UTC (checked
// 2026-10-18), so a scan from this date sees every install.
export const SCAN_FROM = '2026-05-01';
export const AGED_DAYS = 30;
export const MAU_DAYS = 30;
export const PLATFORMS = ['iOS', 'Android', 'unknown'];
export const POPULATIONS = ['all', 'aged30'];

// The Daily card's journey steps (scripts/daily-card.mjs STEPS), same keys.
export const CARD_STEPS = [
  {key: 'installed', label: 'Installed', events: ['Application Installed', 'Application Updated']},
  {key: 'opened', label: 'Opened', events: ['cold_start_began']},
  {key: 'past_loading', label: 'Past loading', events: ['splash_hidden']},
  {
    key: 'logged_in',
    label: 'Logged in',
    events: ['sign_in_succeeded'],
    or: "(event = 'onboarding_completed' AND properties.signed_in = true)",
  },
  {key: 'started', label: 'Started', events: ['playback_started', 'mushaf_page_opened']},
  {key: 'used_it', label: 'Really used', events: ['meaningful_listen', 'mushaf_page_read', 'playback_completed']},
];
export const stepCond = s => [`event IN (${sqlList(s.events)})`, s.or].filter(Boolean).join(' OR ');

/** The rows of the section, in the owner's order; `extra` rows show in the Use view. */
export const STEPS = [
  {key: 'installed', card: 'installed', label: 'Installed', extra: false},
  {key: 'opened', card: 'opened', label: 'Opened', extra: false},
  {key: 'pastLoading', card: 'past_loading', label: 'Past loading', extra: false},
  {key: 'loggedIn', card: 'logged_in', label: 'Logged in', extra: false},
  {key: 'started', card: 'started', label: 'Started', extra: true},
  {key: 'reallyUsed', card: 'used_it', label: 'Really used', extra: true},
  {key: 'mau', label: 'Still monthly active', extra: false},
  {key: 'churned', label: 'Churned', extra: false},
];
const STEP_KEYS = STEPS.map(s => s.key);

const counts = {
  type: 'object',
  required: ['installs', 'steps'],
  additionalProperties: false,
  properties: {
    installs: {$ref: '#/$defs/cell'},
    steps: {
      type: 'array',
      minItems: STEPS.length,
      maxItems: STEPS.length,
      items: {
        type: 'object',
        required: ['key', 'installs'],
        additionalProperties: false,
        properties: {key: {enum: STEP_KEYS}, installs: {$ref: '#/$defs/cell'}},
      },
    },
  },
};
const population = {
  type: 'object',
  required: ['total', 'byPlatform'],
  additionalProperties: false,
  properties: {
    total: counts,
    byPlatform: {
      type: 'object',
      required: PLATFORMS,
      additionalProperties: false,
      properties: Object.fromEntries(PLATFORMS.map(p => [p, counts])),
    },
  },
};

export const schema = {
  type: 'object',
  required: ['through', 'steps', 'definitions', ...POPULATIONS],
  additionalProperties: false,
  properties: {
    through: {$ref: '#/$defs/laDate'},
    steps: {
      type: 'array',
      items: {
        type: 'object',
        required: ['key', 'label', 'extra'],
        additionalProperties: false,
        properties: {key: {enum: STEP_KEYS}, label: {type: 'string'}, extra: {type: 'boolean'}},
      },
    },
    definitions: {type: 'object', additionalProperties: {type: 'string'}},
    all: population,
    aged30: population,
  },
};

const OS = 'properties.$os_name';

/** The HogQL query: one row per (population, platform), platform 'total' included. */
export function funnelQuery(to) {
  const agedCut = addDays(to, -AGED_DAYS);
  const mauFrom = addDays(to, -(MAU_DAYS - 1));
  const cols = CARD_STEPS.map(s => `countIf(${stepCond(s)}) AS ${s.key}`).join(',\n              ');
  const reach = CARD_STEPS.map(s => `countIf(${s.key} > 0) AS ${s.key}`).join(',\n       ');
  return `SELECT pop, plat, count() AS installs,
       ${reach},
       countIf(last_day >= toDate('${mauFrom}')) AS mau
     FROM (
       SELECT *, arrayJoin(if(day0 <= toDate('${agedCut}'), ['all', 'aged30'], ['all'])) AS pop,
              arrayJoin(['total', multiIf(os0 IN ('iOS', 'iPadOS'), 'iOS', os0 = 'Android', 'Android', 'unknown')]) AS plat
       FROM (
         SELECT person_id, min(${laDaySQL()}) AS day0, max(${laDaySQL()}) AS last_day,
                argMinIf(${OS}, timestamp, notEmpty(ifNull(${OS}, ''))) AS os0,
              ${cols}
         FROM events
         WHERE ${laDaysWhere(SCAN_FROM, to)} AND ${labExclusionSQL()}
         GROUP BY person_id
       )
     )
     GROUP BY pop, plat
     ORDER BY pop, plat`;
}

/** The first organic LA day of each step event (for the definitions). */
export function firstSeenQuery(to) {
  const events = [...new Set(CARD_STEPS.flatMap(s => s.events)), 'onboarding_completed'];
  return `SELECT ev, toString(min(${laDaySQL()})) AS first_day
     FROM (
       SELECT timestamp,
              if(event = 'onboarding_completed', if(properties.signed_in = true, 'onboarding_completed:signed_in', ''), event) AS ev
       FROM events
       WHERE ${laDaysWhere(SCAN_FROM, to)} AND event IN (${sqlList(events)}) AND ${labExclusionSQL()}
     )
     WHERE ev != ''
     GROUP BY ev`;
}

const num = v => Number(v) || 0;

/**
 * rows: [pop, plat, installs, installed, opened, past_loading, logged_in,
 * started, used_it, mau]; first: [event, firstDay].
 */
export function shape(rows, first, to) {
  const firstDay = new Map(first.map(([e, d]) => [String(e), String(d).slice(0, 10)]));
  const raw = {};
  for (const r of rows) {
    const [pop, plat] = r;
    const [installs, ...vals] = r.slice(2).map(num);
    const byCard = Object.fromEntries(CARD_STEPS.map((s, i) => [s.key, vals[i]]));
    const mau = vals[CARD_STEPS.length];
    ((raw[pop] ||= {})[plat] = {installs, byCard, mau});
  }
  const counts = r => {
    const c = r || {installs: 0, byCard: {}, mau: 0};
    const value = s =>
      s.key === 'mau' ? c.mau : s.key === 'churned' ? c.installs - c.mau : c.byCard[s.card] || 0;
    return {installs: cell(c.installs), steps: STEPS.map(s => ({key: s.key, installs: cell(value(s))}))};
  };
  const popOut = p => ({
    total: counts(raw[p]?.total),
    byPlatform: Object.fromEntries(PLATFORMS.map(pl => [pl, counts(raw[p]?.[pl])])),
  });

  // "first organic event: cold_start_began 2026-06-17" — an install that was
  // active only before that day cannot reach the step.
  const since = events =>
    `first organic event: ${events
      .map(e => `${e.replace(':signed_in', ' (signed_in)')} ${firstDay.get(e) || 'none yet'}`)
      .join(', ')}`;
  const stepDef = (s, extra = '') => {
    const evs = [...s.events, ...(s.or ? ['onboarding_completed:signed_in'] : [])];
    return `ever sent ${s.events.join(' or ')}${s.or ? ', or onboarding_completed with signed_in = true' : ''}${extra} (${since(evs)})`;
  };
  const card = Object.fromEntries(CARD_STEPS.map(s => [s.key, s]));
  return {
    through: to,
    steps: STEPS.map(({key, label, extra}) => ({key, label, extra})),
    definitions: {
      install: 'one PostHog person_id (the app never calls identify()); all versions, lab excluded',
      all: `every install with an organic event from the first organic event to ${to}`,
      aged30: `installs whose day 0 (the LA day of the first organic event) is on or before ${addDays(to, -AGED_DAYS)} (30 or more days before ${to})`,
      byPlatform: 'the first $os_name of the install; iPadOS counts as iOS; no $os_name = unknown',
      installed: stepDef(card.installed),
      opened: stepDef(card.opened),
      pastLoading: stepDef(card.past_loading),
      loggedIn: stepDef(card.logged_in, ' — a floor: PostHog does not see a sign-in from an older build'),
      started: stepDef(card.started),
      reallyUsed: stepDef(card.used_it),
      mau: `any event from ${addDays(to, -(MAU_DAYS - 1))} to ${to} (the 30 LA days that end on through)`,
      churned: 'no event in those 30 days (installs - mau)',
      firstOrganicEvent: 'the first LA day on which a non-lab install sent the event (the instrumentation start); an install that was active only before that day cannot reach the step',
      source: 'the event conditions of installed … reallyUsed are the Daily card journey (scripts/daily-card.mjs STEPS)',
    },
    all: popOut('all'),
    aged30: popOut('aged30'),
  };
}

export async function collect(ctx) {
  const rows = await ctx.hogql(funnelQuery(ctx.dataThrough), {limit: 100});
  // The second query only labels the definitions; run it after the first so
  // that this section holds one PostHog slot at a time.
  const first = await ctx.hogql(firstSeenQuery(ctx.dataThrough), {limit: 100});
  return {status: 'ok', source: 'PostHog HogQL', data: shape(rows, first, ctx.dataThrough)};
}
