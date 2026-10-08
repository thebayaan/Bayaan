// @ai
//
// scripts/lib/ab-card.mjs
// -----------------------
// The A/B section of the daily card: the staged Android build and the boot
// splash A/B that rides it (docs/operations/active-rollout.json → `abTest`).
//
// WHAT IT ANSWERS. How many organic users run the build, how they split into
// treatment, control and NOT ENROLLED, and for each group how many devices hit
// an ANR or another boot problem — each count beside its denominator.
//
// THE TRAP IT EXISTS FOR. `boot_splash_mode = 'control'` is the default on
// EVERY device that the flag does not target, so counting arms over all users
// reports the whole population as "control". On 2026-10-06 a run printed
// "56 control, 1 treatment"; the truth was 5 enrolled devices (1 treatment,
// 4 control) and about 60 that were not enrolled. Arms here count ONLY devices
// with a `boot_risk_enrolled` event; the rest go on their own line.
//
// Definitions follow planning/anr-hotfix-v2-plan.md section 5 (on
// hotfix/3.2.0-anr-splash). Pure functions are exported for
// scripts/__tests__/ab-card.test.mjs.

import {labExclusionSQL, sqlList} from './lab-exclusion.mjs';

// PostHog returns 100 rows when a query has no LIMIT, with no warning. The
// per-device query has one row per device, so it needs an explicit cap.
export const AB_ROW_CAP = 100_000;

export const ARMS = ['treatment', 'control'];

// Below this many enrolled devices the arms are a handful of phones, and a
// single device moves any comparison. Config can override it.
export const MIN_ENROLLED_TO_JUDGE = 30;

const W = 44; // the card's phone width

/**
 * The A/B to report, or null when the section must not print: the rollout is
 * not active, or the JSON does not name both the build and the flag.
 */
export function abConfig(cfg) {
  if (!cfg || cfg.active !== true) return null;
  const ab = cfg.abTest;
  const build = cfg.build;
  if (!ab || !ab.flag || build === undefined || build === null) return null;
  return {
    build: String(build),
    flag: String(ab.flag),
    flagId: ab.posthogFlagId ?? null,
    sentryRelease: cfg.sentryRelease || null,
    minEnrolled: Number(ab.minEnrolledToJudge) || MIN_ENROLLED_TO_JUDGE,
  };
}

/**
 * HogQL for the section. Both queries are organic only (lab-exclusion.mjs) and
 * scoped to the build, over the build's whole life.
 *
 *  perDevice — one row for each device: enrolled?, last assigned arm, and the
 *    problem flags. The arm is the newest `treatment`/`control` value from
 *    `boot_splash_flag_resolved` (raw JSON: `properties.value` reads
 *    'treatment' as null, plan Q3) or `$feature_flag_called`.
 *  perProcessArm — plan Q1 and Q2: devices with an ANR exit, and devices with a
 *    known previous process, grouped by the arm of the process that died. A
 *    device can count under both arms; that is correct for this metric.
 */
export function abQueries({build, flag}) {
  const scope = `properties.$app_build = ${sqlList([build])} AND ${labExclusionSQL()}`;
  const assigned = `multiIf(
      event = 'boot_splash_flag_resolved', JSONExtractString(properties, 'value'),
      event = '$feature_flag_called' AND properties.$feature_flag = ${sqlList([flag])},
        toString(properties.$feature_flag_response),
      '')`;
  const perDevice = `SELECT distinct_id,
       max(event = 'boot_risk_enrolled') AS enrolled,
       argMaxIf(${assigned}, timestamp, ${assigned} IN ('treatment', 'control')) AS arm,
       max(event = 'cold_start_began' AND properties.prev_exit_reason = 'anr') AS anr,
       max(properties.boot_splash_mode = 'fallback'
           OR properties.prev_process_boot_splash_mode = 'fallback') AS fallback,
       max(event = 'splash_stalled') AS stalled,
       max(event = 'cold_start_began') AS opened,
       max(event = 'splash_hidden') AS past_splash
     FROM events
     WHERE ${scope}
     GROUP BY distinct_id
     LIMIT ${AB_ROW_CAP}`;
  const perProcessArm = `SELECT properties.prev_process_boot_splash_mode AS arm,
       uniqIf(distinct_id, properties.prev_exit_reason = 'anr') AS anr_devices,
       uniqIf(distinct_id, properties.prev_process_known = true) AS ran_devices,
       uniqIf(uuid, properties.prev_process_known = true) AS exits
     FROM events
     WHERE event = 'cold_start_began' AND properties.boot_risk = true AND ${scope}
     GROUP BY arm
     LIMIT ${AB_ROW_CAP}`;
  return {perDevice, perProcessArm};
}

const truthy = v => v === true || v === 1 || v === '1' || v === 'true';

const emptyGroup = () => ({
  devices: 0,
  anr: 0,
  fallback: 0,
  stalled: 0,
  noBoot: 0,
});

/**
 * Fold the per-device rows into groups. An arm counts ONLY when the device
 * enrolled; a non-enrolled device goes to `notEnrolled` whatever its arm value
 * says. An enrolled device with no treatment/control value goes to `noArm`.
 *
 * rows: [distinct_id, enrolled, arm, anr, fallback, stalled, opened, past_splash]
 * processRows: [arm, anr_devices, ran_devices, exits]
 */
export function buildAbModel(rows, processRows = []) {
  const groups = {
    treatment: emptyGroup(),
    control: emptyGroup(),
    noArm: emptyGroup(),
    notEnrolled: emptyGroup(),
  };
  for (const [, enrolled, arm, anr, fallback, stalled, opened, past] of rows) {
    const key = !truthy(enrolled)
      ? 'notEnrolled'
      : ARMS.includes(arm)
        ? arm
        : 'noArm';
    const g = groups[key];
    g.devices += 1;
    if (truthy(anr)) g.anr += 1;
    if (truthy(fallback)) g.fallback += 1;
    if (truthy(stalled)) g.stalled += 1;
    if (truthy(opened) && !truthy(past)) g.noBoot += 1;
  }
  const byProcessArm = {};
  for (const [arm, anrDevices, ranDevices, exits] of processRows) {
    byProcessArm[arm || 'none'] = {
      anr: Number(anrDevices) || 0,
      ran: Number(ranDevices) || 0,
      exits: Number(exits) || 0,
    };
  }
  const enrolled =
    groups.treatment.devices + groups.control.devices + groups.noArm.devices;
  return {
    users: enrolled + groups.notEnrolled.devices,
    enrolled,
    groups,
    byProcessArm,
  };
}

const num = (n, w) => String(n).padStart(w);

/**
 * The card lines. `model` is buildAbModel()'s output plus `ab` (abConfig) and
 * `sentry` (fetchAbSentry). `model.error` prints a single unavailable line.
 * No percentage appears anywhere: every count stands beside its denominator.
 */
export function renderAbCard(model) {
  const {ab} = model;
  const L = [];
  L.push(`A/B · ${ab.flag} · Android ${ab.build}`);
  if (model.error) {
    L.push(`  unavailable (${model.error})`.slice(0, W));
    return L;
  }
  const {groups: g} = model;
  L.push(`organic, lab excluded, since ${ab.build} shipped`);
  L.push('');
  L.push(`${'Users on build'.padEnd(17)}${num(model.users, 4)}`);
  L.push(`${'  enrolled'.padEnd(17)}${num(model.enrolled, 4)}`);
  L.push(`${'    treatment'.padEnd(17)}${num(g.treatment.devices, 4)}`);
  L.push(`${'    control'.padEnd(17)}${num(g.control.devices, 4)}`);
  L.push(`${'    no arm yet'.padEnd(17)}${num(g.noArm.devices, 4)}`);
  L.push(`${'  not enrolled'.padEnd(17)}${num(g.notEnrolled.devices, 4)}`);
  if (model.enrolled < ab.minEnrolled) {
    L.push(
      `TOO FEW to judge: ${model.enrolled} enrolled, need ${ab.minEnrolled}`,
    );
  }

  // Plan Q1 over Q2: the primary metric.
  L.push('');
  L.push('ANR EXIT · arm of the process that died');
  L.push(`${''.padEnd(13)}${'devices'.padStart(12)}${'exits'.padStart(7)}`);
  for (const arm of ARMS) {
    const p = model.byProcessArm[arm] || {anr: 0, ran: 0, exits: 0};
    L.push(
      `${`  ${arm}`.padEnd(13)}${`${p.anr} of ${p.ran}`.padStart(12)}${num(p.exits, 7)}`,
    );
  }
  L.push('devices = with an ANR exit of those that');
  L.push('  ran the arm (plan Q1 of Q2)');

  // Per device, by assigned arm (intention to treat) and not-enrolled.
  L.push('');
  L.push('DEVICES BY ASSIGNED ARM');
  L.push(
    `${''.padEnd(13)}${'of'.padStart(4)}${'anr'.padStart(5)}${'fallb'.padStart(6)}${'stall'.padStart(6)}${'noboot'.padStart(7)}`,
  );
  const row = (label, x) =>
    `${`  ${label}`.padEnd(13)}${num(x.devices, 4)}${num(x.anr, 5)}${num(x.fallback, 6)}${num(x.stalled, 6)}${num(x.noBoot, 7)}`;
  L.push(row('treatment', g.treatment));
  L.push(row('control', g.control));
  L.push(row('no arm yet', g.noArm));
  L.push(row('not enrol', g.notEnrolled));
  L.push('anr = an ANR exit on this build, in any');
  L.push('  launch; ANR EXIT above splits by the arm');
  L.push('  of the launch that died');
  L.push('fallb = crash-guard fallback launch');
  L.push('stall = splash_stalled: measurement, and');
  L.push('  the A/B intake trigger, not a regression');
  L.push('noboot = opened, never got past splash');

  L.push('');
  L.push(...renderAbSentry(model.sentry, ab));
  return L;
}

function renderAbSentry(sentry, ab) {
  const head = `SENTRY fatal+ANR · ${ab.build} · per build`;
  if (!sentry) return [head, '  unavailable (no SENTRY_READ_TOKEN)'];
  if (sentry.error)
    return [head, `  unavailable (${sentry.error})`.slice(0, W)];
  const L = [head];
  L.push(`${'  issues on build'.padEnd(17)}${num(sentry.onBuild.length, 4)}`);
  L.push(`${'  first seen here'.padEnd(17)}${num(sentry.firstSeen.length, 4)}`);
  if (sentry.firstSeen.length === 0) L.push('    none');
  for (const i of sentry.firstSeen) {
    L.push(
      `    ${i.id} · ${i.users} user${i.users === 1 ? '' : 's'}`.slice(0, W),
    );
  }
  L.push('  events carry no splash-mode tag, so');
  L.push('  Sentry cannot split them by arm');
  return L;
}

/**
 * Sentry fatal issues (crashes and ANRs) on the release, production only, and
 * the subset first seen on it. userCount is the whole issue's count: exact for
 * an issue first seen on this build, an upper bound otherwise, so it prints
 * only for the first-seen ones.
 */
export async function fetchAbSentry({token, org, host, release}) {
  if (!token || !release) return null;
  const list = async query => {
    const url = new URL(`${host}/api/0/organizations/${org}/issues/`);
    url.searchParams.set(
      'query',
      `${query} level:fatal environment:production`,
    );
    url.searchParams.set('statsPeriod', '90d');
    url.searchParams.set('limit', '100');
    const res = await fetch(url, {
      headers: {Authorization: `Bearer ${token}`},
      // eslint-disable-next-line no-undef -- Node 18+ global; the shared ESLint env is the RN app's
      signal: AbortSignal.timeout(30_000),
    });
    if (!res.ok) throw new Error(`Sentry ${res.status}`);
    const body = await res.json();
    if (!Array.isArray(body)) throw new Error('Sentry: not a list');
    return body.map(i => ({id: i.shortId, users: Number(i.userCount) || 0}));
  };
  try {
    const [onBuild, firstSeen] = await Promise.all([
      list(`release:${release}`),
      list(`firstRelease:${release}`),
    ]);
    return {onBuild, firstSeen};
  } catch (e) {
    return {error: String(e.message || e).slice(0, 60)};
  }
}

/** Run both HogQL queries and Sentry; never throws. */
export async function collectAbModel(ab, {hogql, sentry}) {
  try {
    const q = abQueries(ab);
    const [rows, processRows, s] = await Promise.all([
      hogql(q.perDevice),
      hogql(q.perProcessArm),
      fetchAbSentry({...sentry, release: ab.sentryRelease}),
    ]);
    return {ab, ...buildAbModel(rows, processRows), sentry: s};
  } catch (e) {
    return {ab, error: String(e.message || e).slice(0, 60)};
  }
}
