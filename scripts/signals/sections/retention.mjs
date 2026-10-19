// @ai
//
// Signals snapshot section `retention`: weekly install cohorts and how many of
// each cohort came back (planning/signals-phase1-design.md, "Retention
// definitions").
//
// Day 0 is the LA day of an install's first organic event. A cohort is the
// installs whose day 0 falls in one LA week (Monday start).
//
//   d2              active on day 1. Mature when the install is at least
//                   48 hours old: day 0 + 2 <= dataThrough.
//   d7              active on any of days 6, 7 or 8. Mature when day 8 is
//                   complete: day 0 + 8 <= dataThrough.
//   d28             active on any of days 27, 28 or 29. Mature when day 29 is
//                   complete: day 0 + 29 <= dataThrough.
//   cameBack2ndDay  active on 2 or more distinct days in days 0 to 29 (the old
//                   "day-2 retention" of rollout-engagement.mjs). Mature when
//                   day 29 is complete.
//
// A cohort shows a share only when ALL its members are mature, that is when
// the last day of its week (Sunday) is mature; else the measure is null. Each
// share is a rate(): num = retained installs, den = the cohort.
//
// "Active" = any organic event on the LA day. All versions, lab devices
// excluded. Activity after dataThrough does not count, so a cohort's numbers
// do not change with the run time.

import {labExclusionSQL} from '../../lib/lab-exclusion.mjs';
import {addDays, cell, laDaySQL, laDaysWhere, rate} from '../lib/rules.mjs';

export const name = 'retention';
export const required = false;

// The PostHog project holds no event before 2026-05-07 UTC (checked
// 2026-10-18), so a scan from this date sees every install's day 0.
export const SCAN_FROM = '2026-05-01';

/** The last day that must be complete, counted from day 0, for each measure. */
export const MATURE_AFTER = {d2: 2, d7: 8, d28: 29, cameBack2ndDay: 29};
export const MEASURES = Object.keys(MATURE_AFTER);

const rateOrNull = {anyOf: [{$ref: '#/$defs/rate'}, {type: 'null'}]};

export const schema = {
  type: 'object',
  required: ['through', 'definitions', 'cohorts'],
  additionalProperties: false,
  properties: {
    through: {$ref: '#/$defs/laDate'},
    definitions: {type: 'object', additionalProperties: {type: 'string'}},
    cohorts: {
      type: 'array',
      items: {
        type: 'object',
        required: ['week', 'cohort', ...MEASURES],
        additionalProperties: false,
        properties: {
          week: {$ref: '#/$defs/laDate'},
          cohort: {$ref: '#/$defs/cell'},
          ...Object.fromEntries(MEASURES.map(m => [m, rateOrNull])),
        },
      },
    },
  },
};

/** The HogQL query: one row per cohort week. */
export function retentionQuery(to) {
  return `SELECT toString(week) AS cohort_week, count() AS cohort,
       countIf(has(offs, 1)) AS d2,
       countIf(arrayExists(x -> x >= 6 AND x <= 8, offs)) AS d7,
       countIf(arrayExists(x -> x >= 27 AND x <= 29, offs)) AS d28,
       countIf(arrayCount(x -> x <= 29, offs) >= 2) AS came_back
     FROM (
       SELECT toMonday(day0) AS week, arrayMap(d -> dateDiff('day', day0, d), days) AS offs
       FROM (
         SELECT person_id, min(day) AS day0, groupUniqArray(day) AS days
         FROM (
           SELECT person_id, ${laDaySQL()} AS day
           FROM events
           WHERE ${laDaysWhere(SCAN_FROM, to)} AND ${labExclusionSQL()}
           GROUP BY person_id, day
         )
         GROUP BY person_id
       )
     )
     GROUP BY week
     ORDER BY week`;
}

/** Is the measure mature for every install of the cohort that starts on `week`? */
export const isMature = (week, measure, to) => addDays(week, 6 + MATURE_AFTER[measure]) <= to;

/** Rows [week, cohort, d2, d7, d28, came_back] → the section data. */
export function shape(rows, to) {
  const cohorts = rows
    .map(r => r.map((v, i) => (i === 0 ? String(v).slice(0, 10) : Number(v) || 0)))
    .filter(([week]) => week <= to)
    .sort((a, b) => a[0].localeCompare(b[0]))
    .map(([week, size, d2, d7, d28, cameBack]) => {
      const retained = {d2, d7, d28, cameBack2ndDay: cameBack};
      return {
        week,
        cohort: cell(size),
        ...Object.fromEntries(
          MEASURES.map(m => [m, isMature(week, m, to) ? rate(retained[m], size) : null]),
        ),
      };
    });
  return {
    through: to,
    definitions: {
      cohort: 'installs whose day 0 (the LA day of the first organic event) falls in the LA week (Monday start)',
      d2: 'active on day 1; mature when day 0 + 2 <= through (48 hours)',
      d7: 'active on any of days 6, 7 or 8; mature when day 8 is complete',
      d28: 'active on any of days 27, 28 or 29; mature when day 29 is complete',
      cameBack2ndDay: 'active on 2 or more distinct LA days in days 0 to 29; mature when day 29 is complete',
      maturity: 'a share is null until every member of the cohort is mature (the Sunday of the week + the days above <= through)',
      rate: 'num = retained installs, den = the cohort; active = any organic event on the LA day; all versions, lab excluded; activity after `through` does not count',
    },
    cohorts,
  };
}

export async function collect(ctx) {
  const rows = await ctx.hogql(retentionQuery(ctx.dataThrough), {limit: 1000});
  return {status: 'ok', source: 'PostHog HogQL', data: shape(rows, ctx.dataThrough)};
}
