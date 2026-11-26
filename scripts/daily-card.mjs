#!/usr/bin/env node
// @ai
//
// scripts/daily-card.mjs
// ----------------------
// The one-screen rollout card: how many real people are using the release, how
// far they get, and what is failing them. Built to be COPY-PASTED INTO WHATSAPP
// — narrow enough not to wrap on a phone, wrapped in a ``` block so the column
// alignment survives.
//
// WHY THIS EXISTS. The daily loop's report grew into several screens of prose,
// which is a format nobody reads on a phone and which buried the two questions
// that actually matter during a ramp: how many people, and did it work for them.
// This prints those first and everything else only when it is not fine.
//
// THE LAYOUT (owner, 2026-10-11; the ANR block changed 2026-10-20; BUILDS
// and the 7 and 30 day columns 2026-10-30): header (date, what is counted, the
// rollout only while active-rollout.json `active` is true), BUILDS, JOURNEY,
// ACTIVE, USE, FAILURES, FREEZES (ANR), the ops sections, NEEDS YOU last.
// scripts/lib/card-layout.mjs explains what each block counts. FREEZES (ANR)
// is one line of users who froze per platform with a verdict, and Google's
// score (scripts/lib/anr-card.mjs, planning/signals-anr-listens-design.md).
// The A/B section of the 2027 rollout was removed on 2026-10-30.
//
// WHAT IT IS NOT. `rollout-engagement.mjs` stays the diagnostic instrument —
// cohorts, activation, retention, per-OS splits, threshold alerts. This is the
// headline. When they disagree, engagement is the one to debug.
//
//   node scripts/daily-card.mjs
//   node scripts/daily-card.mjs --at=2026-10-30T18:00:00.000Z  # the end of the windows
//   node scripts/daily-card.mjs --ios='20% ▲ rising' --android='50%'
//                                                    # the rollout lines; printed
//                                                    # only while `active` is true
//   node scripts/daily-card.mjs --json
//   node scripts/daily-card.mjs --anr                # the FREEZES (ANR) block only
//   node scripts/daily-card.mjs --no-anr             # the card without it
//   node scripts/daily-card.mjs --no-ab              # accepted; does nothing (G-C8)
//   node scripts/daily-card.mjs --release-watch      # the RELEASE WATCH section only
//   node scripts/daily-card.mjs --no-owner           # the card without NEEDS YOU
//                                                    # (scripts/owner-actions.mjs)
//   node scripts/daily-card.mjs --sections=triage    # the card without SHIPPED (the
//                                                    # cloud routine; SHIPPED reads a local file)
//   node scripts/daily-card.mjs --sections=triage --post-issue='Daily card'
//        # also post the card as a comment on the open `ops` issue with that exact
//        # title (created and pinned when missing). Shadow mode posts only to
//        # 'Daily card (shadow)'.
//
// In a cloud session (CLAUDE_CODE_REMOTE=true) the card reads no local file
// under build/, and GitHub is read over REST only (scripts/lib/triage-common.mjs).
//
// Env: POSTHOG_PERSONAL_API_TOKEN + POSTHOG_PROJECT_ID (required)
//      SENTRY_READ_TOKEN + SENTRY_ORG + SENTRY_PROJECT (optional — without them
//      the crash half of the failure section is omitted rather than guessed at)
//      Play service account + APP_STORE_CONNECT_API_KEY_ID (optional — the ANR
//      section prints `unavailable` for a source it cannot reach)

import {existsSync, readFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {classifyIntake, INTAKE_WINDOW_HOURS} from './lib/intake.mjs';
import {shallowWatchBuilds} from './lib/release-watch.mjs';
import {cardSection, evaluateOwnerActions} from './lib/owner-actions.mjs';
import {dropOverlap, needsYouLines} from './lib/owner-queue.mjs';
import {ownerOf} from './lib/owner-replies.mjs';
import {briefLines} from './lib/scoper.mjs';
import {loadBriefs} from './lib/scoper-facts.mjs';
import {
  approvalReply,
  candidates,
  parseEvents,
} from './lib/promotion-approval.mjs';
import {
  fixedInLabelled,
  loadOwnerActions,
  loadOwnerActionsWithReplies,
  makeFacts,
  noFixBuildsOf,
  readOwnerQueue,
} from './lib/owner-actions-facts.mjs';
import {ownerDate} from './lib/run-health.mjs';
import {
  commentOnIssue,
  findOrCreateIssue,
  ghApi,
  isCloudSession,
  isShadowRun,
  listIssues,
  listOpenPulls,
  SHADOW_CARD_TITLE,
} from './lib/triage-common.mjs';
import {
  fetchAscHang,
  fetchPlayAnr,
  fetchSentryAnr,
  fetchSentryWeek,
  freezeOptions,
  renderAnrCard,
} from './lib/anr-card.mjs';
import {labExclusionSQL, sqlList} from './lib/lab-exclusion.mjs';
import {STEPS, stepCond} from './lib/journey-steps.mjs';
import {asOfFor, laDate} from './signals/lib/rules.mjs';
import {createPosthogClient, posthogConfig} from './lib/posthog-client.mjs';
import {
  anrScoreBuilds,
  cardBuilds,
  renderActive,
  renderHeader,
  renderBuilds,
  renderJourneyWindows,
  renderUse,
  wrap,
} from './lib/card-layout.mjs';
import {
  fixedInLabelOf,
  parseTriageState,
  resolveFixedIn,
} from './lib/triage-taxonomy.mjs';

const CONFIG_PATH = 'docs/operations/active-rollout.json';

// PostHog silently truncates at 100 rows when a query omits LIMIT — the bug that
// understated this rollout for its whole life (see rollout-engagement.mjs).
// Every query here is aggregate-shaped and tiny, but pass a cap regardless.
const ROW_CAP = 100_000;

// NON-PEOPLE. The production PostHog project carries our own traffic (boot-gate
// hardware, CI emulators, dev simulators) — roughly 13% of all 3.2.0 users.
// The definition now lives in scripts/lib/lab-exclusion.mjs so this card and
// rollout-engagement.mjs cannot disagree about what counts as a person; they
// did disagree for the life of the 3.2.0 rollout, and only this file filtered.

const ARGS = Object.fromEntries(
  process.argv.slice(2).map(a => {
    const m = a.match(/^--([^=]+)(?:=(.*))?$/);
    return m ? [m[1], m[2] ?? true] : [a, true];
  }),
);

// --- the end of the windows --------------------------------------------------
//
// Since 2026-10-25 (owner decision A) the PostHog numbers of the card (people,
// the journey, the journey lines of FAILURES, ACTIVE and USE) end at one
// instant, AT: 11:00 in Los Angeles on the LA date of the run, or the run time
// when that is earlier (the signals snapshot's asOf, rules.mjs asOfFor). They
// count only the events that PostHog received by AT (created_at). The
// snapshot passes its own asOf (--at), so the card and the snapshot give the
// same numbers whenever each runs. Before, the windows ended at run time, and
// PostHog still receives old events for hours: a snapshot that ran 2 to 8
// hours after the card missed the 3% match on the 1-day windows (the checks of
// 2026-10-18 to 2026-10-23).
function windowEnd() {
  const at = ARGS.at ? new Date(String(ARGS.at)) : new Date(asOfFor(laDate()));
  if (Number.isNaN(at.getTime()))
    throw new Error(`--at must be an ISO time, got "${ARGS.at}"`);
  return at;
}
const AT = windowEnd();
const AT_SQL = `toDateTime('${AT.toISOString().slice(0, 19).replace('T', ' ')}')`;
const RECEIVED = `created_at <= ${AT_SQL}`;
/** "11:00": the end of the windows on the Los Angeles clock. */
const AT_LA = AT.toLocaleTimeString('en-GB', {
  timeZone: 'America/Los_Angeles', // the asOf rule is a Los Angeles time
  hour: '2-digit',
  minute: '2-digit',
});

const PH = posthogConfig();
const {token: PH_TOKEN, project: PH_PROJECT} = PH;

const SENTRY_TOKEN = process.env.SENTRY_READ_TOKEN;
const SENTRY_ORG = process.env.SENTRY_ORG || 'qariah';
const SENTRY_HOST = (
  process.env.SENTRY_REGION_HOST || 'https://sentry.io'
).replace(/\/$/, '');

const posthog = createPosthogClient({...PH, timeoutMs: 90_000});

// Every query here carries its own LIMIT ROW_CAP. A result that holds ROW_CAP
// rows might be cut off, so it throws instead of returning a number.
const hogql = query =>
  posthog.hogql(query, {
    cap: ROW_CAP,
    capMessage: () => 'hit ROW_CAP — refusing to report truncated data',
  });

// --- the journey -------------------------------------------------------------
//
// The steps and their HogQL condition: scripts/lib/journey-steps.mjs.

// --- how much it is being used -----------------------------------------------
//
// The journey above counts PEOPLE and answers "did it work for them". It cannot
// answer "how much is it being used", because a person who played one ayah and a
// person who played four hundred are the same single tick in "Really used". This
// block is the volume half: raw event counts, not reach.
//
// `playback_started` is the honest recitation-start count. It fires ONCE per
// track — ExpoAudioProvider guards it with hasFiredStartedRef and only clears
// that when the track id changes — so pausing and resuming the same recitation
// does NOT re-count, and the number cannot be inflated by a user scrubbing.
// User uploads are excluded at the emit site, so this is catalog listening only.
//
// The other three are the depth behind that headline:
//   • meaningful_listen  — fired at 10% of the track or 30s, whichever is SMALLER
//   • playback_completed — played through to the end
//   • mushaf_page_opened — the reading side, which the play count is blind to.
//     Since TECH_DEBT #391 an app build sends it once for each page in a Mushaf
//     session (a swipe back to a page is not a new page), so "Mushaf pages" now
//     counts distinct pages of each session, and falls as people update.
const USAGE = [
  {key: 'plays', label: 'Recitations', events: ['playback_started']},
  {key: 'heard', label: 'Heard properly', events: ['meaningful_listen']},
  {key: 'finished', label: 'Finished', events: ['playback_completed']},
  {key: 'pages', label: 'Mushaf pages', events: ['mushaf_page_opened']},
];

function loadConfig() {
  try {
    return JSON.parse(readFileSync(CONFIG_PATH, 'utf8'));
  } catch {
    return null;
  }
}

// The three trailing windows of ACTIVE and USE, ending at AT, one day before
// and two days before. Trailing windows, not calendar days: "Today" is the 24 h
// to AT (11:00 LA), so it is a full day at any hour.
const ACTIVE_ROWS = [
  {label: 'Today', shift: 0},
  {label: 'Yesterday', shift: 1},
  {label: 'Day before', shift: 2},
];
const trailing = (days, shift = 0) =>
  `timestamp > ${AT_SQL} - INTERVAL ${days + shift} DAY AND timestamp <= ` +
  (shift ? `${AT_SQL} - INTERVAL ${shift} DAY` : AT_SQL);

// --- builds and people (since 2026-10-30) ------------------------------------
//
// Owner decisions 2026-10-30, after 2027 reached 100%: no numbers for one
// rollout. BUILDS has a row for each v2 build with more than LIVE_MIN_PEOPLE
// people in the last 7 days, and one row for the other builds (each person
// once). People and the journey count every v2 build. Two windows end at AT:
// the last 7 days and the last 30 days. Before, people and the journey
// counted the builds of active-rollout.json card.builds since the rollout
// start (2026-09-28).
//
// EVERY number is derived from a PER-USER subquery, never from grouping raw
// events: $os_name is not set on every event, so grouping events puts one
// person under both platforms (a 329-person release once printed as "340
// people · iPhone 219 · Android 121"). An install is iOS when any of its
// events says iOS or iPadOS, else Android.
const LIVE_MIN_PEOPLE = 50;
const V2_MIN_BUILD = 500;
const IN_7_DAYS = `timestamp > ${AT_SQL} - INTERVAL 7 DAY`;
const V2_30_DAYS = `timestamp > ${AT_SQL} - INTERVAL 30 DAY AND timestamp <= ${AT_SQL}
       AND ${RECEIVED} AND ${labExclusionSQL()}
       AND toIntOrZero(toString(properties.$app_build)) >= ${V2_MIN_BUILD}`;
const IS_IOS = `countIf(properties.$os_name IN ('iOS', 'iPadOS')) > 0`;

async function collectPeople() {
  const buildRows = await hogql(`SELECT plat, build, any(ver) AS version,
       countIf(d7 > 0) AS p7, count() AS p30
     FROM (
       SELECT person_id, toString(properties.$app_build) AS build,
         if(${IS_IOS}, 'iOS', 'Android') AS plat,
         any(toString(properties.$app_version)) AS ver,
         countIf(${IN_7_DAYS}) AS d7
       FROM events WHERE ${V2_30_DAYS}
       GROUP BY person_id, build)
     GROUP BY plat, build ORDER BY p7 DESC, p30 DESC LIMIT ${ROW_CAP}`);
  const all = buildRows.map(r => ({
    platform: String(r[0]),
    build: String(r[1]),
    version: String(r[2] ?? ''),
    d7: Number(r[3]),
    d30: Number(r[4]),
  }));
  const order = {iOS: 0, Android: 1};
  const shown = all
    .filter(b => b.d7 > LIVE_MIN_PEOPLE)
    .sort((a, b) => order[a.platform] - order[b.platform] || b.d7 - a.d7);
  // The other builds by build number: a beta number can exist on both
  // platforms, and an event without $os_name names no platform.
  const shownNumbers = [...new Set(shown.map(b => b.build))];
  const isOther = shownNumbers.length
    ? `toString(properties.$app_build) NOT IN (${sqlList(shownNumbers)})`
    : 'true';
  const stepCols = STEPS.flatMap(st => [
    `countIf(${stepCond(st)}) AS ${st.key}30`,
    `countIf((${stepCond(st)}) AND ${IN_7_DAYS}) AS ${st.key}7`,
  ]).join(',\n         ');
  const reach = STEPS.flatMap(st => [
    `countIf(${st.key}7 > 0)`,
    `countIf(${st.key}30 > 0)`,
  ]).join(', ');
  const rows = await hogql(`SELECT plat, countIf(a7 > 0), count(),
       countIf(o7 > 0), countIf(o30 > 0), ${reach}
     FROM (
       SELECT person_id, if(${IS_IOS}, 'iOS', 'Android') AS plat,
         countIf(${IN_7_DAYS}) AS a7,
         countIf(${isOther}) AS o30,
         countIf((${isOther}) AND ${IN_7_DAYS}) AS o7,
         ${stepCols}
       FROM events WHERE ${V2_30_DAYS}
       GROUP BY person_id)
     GROUP BY plat LIMIT ${ROW_CAP}`);
  const byPlat = Object.fromEntries(
    rows.map(r => [String(r[0]), r.map(Number)]),
  );
  const sum = i => rows.reduce((a, r) => a + Number(r[i]), 0);
  const plat = (p, i) => (byPlat[p] ? byPlat[p][i] : 0);
  const step = (key, w) =>
    5 + STEPS.findIndex(st => st.key === key) * 2 + (w === 'd7' ? 0 : 1);
  const window = (w, i) => ({
    total: sum(i),
    iOS: plat('iOS', i),
    Android: plat('Android', i),
    installed: sum(step('installed', w)),
  });
  const otherBuilds = all.length - shown.length;
  return {
    liveBuilds: {
      minPeople: LIVE_MIN_PEOPLE,
      rows: shown,
      other: otherBuilds
        ? {builds: otherBuilds, d7: sum(3), d30: sum(4)}
        : null,
    },
    peopleWindows: {d7: window('d7', 1), d30: window('d30', 2)},
    journeyWindows: STEPS.filter(st => st.key !== 'installed').map(st => ({
      key: st.key,
      label: st.label,
      d7: sum(step(st.key, 'd7')),
      d30: sum(step(st.key, 'd30')),
    })),
  };
}

async function collect(cfg) {
  const builds = cardBuilds(cfg);
  if (!builds.length)
    throw new Error(
      'active-rollout.json names no production build (card.builds, sentryRelease)',
    );
  const scope = `properties.$app_build IN (${sqlList(builds.map(b => b.build))}) AND ${labExclusionSQL()}`;

  // ACTIVE and USE count EVERY version, unlike the rest of the card. Scoping
  // them to the counted builds would measure rollout ADOPTION, not activity: a
  // person active every day on an older build is a real active user, and the
  // numbers would dip whenever a new build starts rolling. Lab traffic is still
  // excluded. Safe only because this PostHog project receives v2 traffic only
  // (verified 2026-08-30: 3.2.0, 3.2.1, 3.1.8 and nothing else; v1 Flutter
  // never shipped PostHog). IF ANOTHER APP EVER REPORTS HERE, a version filter
  // becomes mandatory. One 32-day scan answers all nine ACTIVE numbers, and
  // one 30-day scan all twelve USE numbers.
  const activeCols = ACTIVE_ROWS.flatMap(({shift}) =>
    [1, 7, 30].map(d => `uniqIf(person_id, ${trailing(d, shift)})`),
  ).join(',\n       ');
  const activeQuery = `SELECT ${activeCols}
     FROM events
     WHERE timestamp > ${AT_SQL} - INTERVAL 32 DAY AND timestamp <= ${AT_SQL}
       AND ${RECEIVED} AND ${labExclusionSQL()}`;

  // USE is a straight event count, so grouping raw events is CORRECT here (we
  // want every occurrence).
  const usageQuery = `SELECT event,
       countIf(${trailing(1)}), countIf(${trailing(7)}), count()
     FROM events
     WHERE timestamp > ${AT_SQL} - INTERVAL 30 DAY AND timestamp <= ${AT_SQL}
       AND ${RECEIVED} AND ${labExclusionSQL()}
       AND event IN (${sqlList(USAGE.flatMap(u => u.events))})
     GROUP BY event LIMIT ${ROW_CAP}`;

  const [people, usageRows, activeRows] = await Promise.all([
    collectPeople(),
    hogql(usageQuery),
    hogql(activeQuery),
  ]);

  // Absent row ⇒ null, never 0: nobody active and "the query returned nothing"
  // are different claims, and the renderer prints them differently.
  let active = null;
  if (activeRows && activeRows.length) {
    const v = activeRows[0].map(Number);
    active = ACTIVE_ROWS.map(({label}, i) => ({
      label,
      dau: v[i * 3],
      wau: v[i * 3 + 1],
      mau: v[i * 3 + 2],
    }));
  }

  // Absent event ⇒ 0, never undefined: a metric that never fired must print as a
  // real zero, not vanish from the block (an absent line reads as "not checked").
  const usageByEvent = Object.fromEntries(
    usageRows.map(r => [String(r[0]), r.slice(1).map(Number)]),
  );
  const usage = USAGE.map(u => {
    const hits = u.events.map(e => usageByEvent[e]).filter(Boolean);
    const sum = i => hits.reduce((a, h) => a + h[i], 0);
    return {
      label: u.label,
      key: u.key,
      day: sum(0),
      week: sum(1),
      month: sum(2),
    };
  });

  // Journey failures are computed PER USER, not by subtracting two aggregates.
  // `installed - opened` silently assumes opened ⊆ installed, and says nothing
  // about which individuals fell out — so it cannot apply the two tests below
  // that separate a real failure from an artifact:
  //
  //   • screen_content_rendered fired ⇒ the screen came up. Whatever else
  //     happened, that user was NOT stuck on a loading spinner. This is exactly
  //     what useContentReadyWatchdog was built to tell us; use it.
  //   • the whole session lasted < MIN_HUMAN_SESSION_MS ⇒ nobody was there.
  //     Both "stuck" users on 2026-08-15 installed, rendered and backgrounded
  //     inside ~150ms, which is store/scanner install-verification at machine
  //     speed, not a person failing to get in.
  const MIN_HUMAN_SESSION_MS = 2000;
  //
  // Since 2026-10-24 (planning/android-anr-boot-stall-rca-2026-10-24.md):
  //   • the window is the last STUCK_DAYS days, not the card's window. A
  //     running total since the launch only grows, so it read as a rise.
  //   • a person whose events cover less than STALL_MS and who sent no
  //     splash_stalled LEFT DURING THE SPLASH. The app had not had the time
  //     to fail: the stall timer (app/_layout.tsx SPLASH_TTI_BUDGET_MS) fires
  //     at 12 s. Build 2027 sees these people because it makes the PostHog
  //     client at module load; 1717 made it after the ready gate and saw
  //     none. The card prints them on a line of their own, not as a failure.
  const STUCK_DAYS = 7;
  const STALL_MS = 12000;
  const stuck = await hogql(`SELECT build, platform, kind, count() AS n FROM (
       SELECT any(properties.$app_build) AS build,
         multiIf(any(properties.$os_name) IN ('iOS', 'iPadOS'), 'iOS', 'Android') AS platform,
         person_id,
         countIf(event IN ('Application Installed','Application Updated')) AS installed,
         countIf(event = 'cold_start_began') AS opened,
         countIf(event = 'splash_hidden') AS past,
         countIf(event = 'screen_content_rendered') AS rendered,
         countIf(event = 'splash_stalled') AS stalled,
         dateDiff('millisecond', min(timestamp), max(timestamp)) AS span_ms,
         multiIf(
           stalled = 0 AND span_ms < ${STALL_MS}, '${LEFT_DURING_SPLASH}',
           opened = 0, 'never got in',
           'stuck on loading') AS kind
       FROM events WHERE timestamp > ${AT_SQL} - INTERVAL ${STUCK_DAYS} DAY AND timestamp <= ${AT_SQL}
         AND ${RECEIVED} AND ${scope}
       GROUP BY person_id
       HAVING installed > 0
          AND span_ms >= ${MIN_HUMAN_SESSION_MS}
          AND rendered = 0
          AND (opened = 0 OR past = 0)
     ) GROUP BY build, platform, kind ORDER BY n DESC LIMIT ${ROW_CAP}`);

  return {builds, ...people, stuck, usage, active};
}

// --- failures ----------------------------------------------------------------
//
// Two independent sources, because they catch different things:
//   1. JOURNEY failures (PostHog) — people who fell out of the funnel. These are
//      silent: nobody crashes, nobody files anything, the user just never gets in.
//   2. CRASH failures (Sentry) — error/fatal issues on this release.
// A clean card must mean BOTH are clean, or it teaches the reader to ignore it.

// The journey kind of a person who left before the app could fail (collect()).
const LEFT_DURING_SPLASH = 'left during the splash';

const journeyRows = stuck =>
  stuck
    .map(([build, platform, kind, n]) => ({
      n: Number(n),
      platform,
      build,
      what: kind,
    }))
    .filter(f => f.n > 0)
    .sort((a, b) => b.n - a.n);

function journeyFailures(stuck) {
  return journeyRows(stuck).filter(f => f.what !== LEFT_DURING_SPLASH);
}

// The people who left during the splash: a line under FAILURES, not a failure.
function leftDuringSplash(stuck) {
  return journeyRows(stuck).filter(f => f.what === LEFT_DURING_SPLASH);
}

// Sentry titles are developer strings — full of `Error Domain=NSCocoaErrorDomain
// Code=640`, URLs and UserInfo dictionaries. This card gets forwarded to people
// who do not read stack traces, and a title chopped mid-word ("Failed to write
// value.Erro") reads as a broken tool rather than a real finding. Map the shapes
// we actually see to plain language, and otherwise cut on a word boundary.
const CRASH_PHRASES = [
  [/out of space|Code=640|No space left/i, 'phone storage full'],
  [/Unable to open URL/i, "couldn't open a link"],
  [/Network request failed/i, 'network request failed'],
  [/WatchdogTermination/i, 'app froze, OS killed it'],
  [/OutOfMemoryError/i, 'ran out of memory'],
  // QF API errors carry the URL and the server's JSON in the title.
  [/^QF \S+ failed: 5\d\d/, 'QF server error'],
  [/^QF \S+ failed/, 'QF request failed'],
];

function humanizeCrash(raw) {
  const s = String(raw).replace(/\s+/g, ' ').trim();
  for (const [re, phrase] of CRASH_PHRASES) if (re.test(s)) return phrase;
  const head = s.split(/(?<=[.!?])\s|:\s/)[0];
  if (head.length <= 30) return head;
  // Cut on a word boundary, unless that leaves only a stub ("QF…").
  const cut = head.slice(0, 29).replace(/\s+\S*$/, '');
  return `${cut.length >= 15 ? cut : head.slice(0, 29)}…`;
}

// Sentry requests that failed in sentryFailures(). The card still prints the
// rows it got; `--json` reports the count (crashesFailedRequests), so the
// signals snapshot can mark its card section partial instead of trusting a
// short list (planning/signals-phase1-design.md, gap 19).
let sentryFailedRequests = 0;

async function sentryFailures(builds, cfg) {
  if (!SENTRY_TOKEN) return null;

  // Sentry releases carry the BUILD suffix (com.qariah.app@3.2.0+1713), so a
  // query for the bare version matches nothing at all — and returns 200 with an
  // empty list, i.e. it looks exactly like "no crashes". Query per build and
  // merge. Sentry rejects OR in this search, so it is one request per build.
  const suppress = new Set(
    ((cfg && cfg.card && cfg.card.suppressIssues) || []).map(s => s.id || s),
  );
  const seen = new Map();

  for (const b of builds) {
    const url = new URL(
      `${SENTRY_HOST}/api/0/organizations/${SENTRY_ORG}/issues/`,
    );
    url.searchParams.set(
      'query',
      `release:com.qariah.app@${b.version}+${b.build} is:unresolved`,
    );
    url.searchParams.set('statsPeriod', '14d');
    url.searchParams.set('limit', '25');
    let issues;
    try {
      const res = await fetch(url, {
        headers: {Authorization: `Bearer ${SENTRY_TOKEN}`},
      });
      if (!res.ok) {
        sentryFailedRequests++;
        continue;
      }
      issues = await res.json();
    } catch {
      sentryFailedRequests++;
      continue;
    }
    if (!Array.isArray(issues)) {
      sentryFailedRequests++;
      continue;
    }

    for (const i of issues) {
      // Warnings are the memory probe and assorted lint-grade noise — not
      // "failures a person hit". Only error/fatal earns a line on this card.
      if (i.level !== 'error' && i.level !== 'fatal') continue;
      if (suppress.has(i.shortId)) continue;
      if (!seen.has(i.shortId)) {
        seen.set(i.shortId, {
          id: i.shortId,
          level: i.level,
          // NOTE: userCount is the WHOLE-ISSUE count across every release, not
          // this build's share. Shown as an upper bound; never quote it as
          // "N users on this build".
          users: Number(i.userCount) || 0,
          title: humanizeCrash(
            (i.metadata && i.metadata.value) || i.title || '',
          ),
          builds: [b.build],
        });
      } else {
        seen.get(i.shortId).builds.push(b.build);
      }
    }
  }

  return [...seen.values()].sort((a, b) => b.users - a.users).slice(0, 5);
}

// --- ANR -----------------------------------------------------------------------
//
// The card prints sentry.week (users who froze in the last 7 complete UTC
// days, the production builds of card.builds) and Play's 7-day rate, pooled
// over the production versionCodes of card.builds (decision G-G4; before
// 2026-10-20 the card pooled every v2 versionCode that Play had data for). The
// JSON also keeps the daily Sentry rates and the App Store hang rate.
//
// The daily Sentry rates: Sentry sessions carry no OS, so each release's
// platform comes from PostHog: the OS its cold starts report. A build number
// seen on both platforms (the internal builds share numbers) gets no platform
// and is left out of those rates entirely, which also keeps the simulators and
// emulators out. sentry.week uses the same map to add the older builds that
// still have users to the builds of card.builds (anr-card.mjs weekReleases).
async function collectAnr(cfg) {
  const rows = await hogql(`SELECT properties.$app_build AS build,
       countIf(properties.$os IN ('iOS', 'iPadOS')) AS ios,
       countIf(properties.$os = 'Android') AS android
     FROM events
     WHERE event = 'cold_start_began' AND timestamp > now() - INTERVAL 35 DAY
     GROUP BY build LIMIT ${ROW_CAP}`);
  const platformOfBuild = new Map();
  for (const [build, ios, android] of rows) {
    const total = Number(ios) + Number(android);
    if (!build || !total) continue;
    if (Number(ios) / total >= 0.9)
      platformOfBuild.set(String(build), 'iPhone');
    else if (Number(android) / total >= 0.9) {
      platformOfBuild.set(String(build), 'Android');
    }
  }
  const builds = cardBuilds(cfg);
  // Google's score pools only the builds without `anrScore: false`.
  const androidCodes = anrScoreBuilds(cfg)
    .filter(b => b.platform === 'Android')
    .map(b => Number(b.build));
  const [play, sentry, appStore, week] = await Promise.all([
    // No Android production build: no Play line (null), not every v2 code.
    androidCodes.length ? fetchPlayAnr({codes: androidCodes}) : null,
    fetchSentryAnr({
      token: SENTRY_TOKEN,
      org: SENTRY_ORG,
      host: SENTRY_HOST,
      platformOfBuild,
    }),
    fetchAscHang(),
    fetchSentryWeek({
      token: SENTRY_TOKEN,
      org: SENTRY_ORG,
      host: SENTRY_HOST,
      builds,
      platformOf: platformOfBuild,
    }),
  ]);
  // Additive: anr.sentry.week sits beside the daily rates. It is kept when
  // the daily rates failed ({error, week}), because it does not depend on them.
  return {play, sentry: sentry ? {...sentry, week} : null, appStore};
}

// The FREEZES (ANR) block options: a staged rollout runs while `active` is
// true and two Android production builds serve users.
const anrOptions = cfg =>
  freezeOptions({
    active: !!(cfg && cfg.active === true),
    builds: cardBuilds(cfg),
  });

// --- ops sections (feedback graph) -------------------------------------------
//
// Five sections the daily auto-sprint and the fix loop hand the owner. Each
// source is optional and independent: a missing file or an offline `gh` prints
// `unavailable`, never a fabricated zero. `--no-ops` skips the block entirely
// (the PostHog-only card the 1pm loop pastes when it has no shipping news).
//
//   SHIPPED       build/auto-sprint-last.json  — written by post-sprint Step 14b/16
//   HELD          `needs-decision` issues       — the owner's queue (design / copy / product)
//   REPLY DRAFTS  `reply-draft` issues          — store-review replies awaiting the owner's numbers
//   CI FOLLOW-UP  remediation-drafted drafts blocked by a red check OR a base
//                 conflict — the loop's Step 3.5 queue
//   RELEASE WATCH issues whose fix is built but not in production, and each new
//                 build that no issue names as its fix build (releaseWatchLines)
//   BRIEFS        the feature briefs (`brief` issues, scripts/scoper.mjs): the
//                 ones that wait for the owner's reply, the approved, the held,
//                 and a shipped one until its 28-day reading

const GH_REPO = process.env.GH_REPO || 'omar-zarka/qariah-v2';
const BUILD_DIR = process.env.QARIAH_BUILD_DIR || 'build';

function shippedLines() {
  if (isCloudSession())
    return ['not available in a cloud session (build/ is a local file)'];
  const f = `${BUILD_DIR}/auto-sprint-last.json`;
  if (!existsSync(f)) return ['none today (no build/auto-sprint-last.json)'];
  let a;
  try {
    a = JSON.parse(readFileSync(f, 'utf8'));
  } catch {
    return ['unreadable build/auto-sprint-last.json'];
  }
  const today = new Date().toLocaleDateString('en-CA');
  if (a.date !== today)
    return [`none today (last: ${a.date || '?'} · ${a.branch || '?'})`];
  if (a.skipped) return [`skipped — ${a.skipped}`];
  const L = [];
  L.push(
    `${a.branch || '?'} → PR #${a.sprintPr || '?'} · merged: ${a.merged ? 'yes' : `no — ${a.mergeBlockedBy || 'gates not all green'}`}`,
  );
  const b = a.builds || {};
  L.push(
    `iOS ${b.ios || '?'} (${a.deliveryUuid || 'no delivery uuid'}) · Android ${b.android || '?'} (${a.playTrack || 'no track'})`,
  );
  L.push(
    `fixed: ${(a.fixed || []).length ? (a.fixed || []).map(n => `#${n}`).join(' ') : 'none'} · adopted drafts: ${(a.adopted || []).length}`,
  );
  return L;
}

function heldLines() {
  try {
    const rows = listIssues({
      state: 'open',
      labels: 'needs-decision',
      limit: 20,
    });
    if (!rows.length) return ['none'];
    return rows.map(r => `#${r.number} ${r.title.slice(0, 70)}`);
  } catch {
    return ['unavailable (gh offline or unauthenticated)'];
  }
}

// The READY lines and the publish results (scripts/lib/promotion-approval.mjs). A
// comment from the owner's own login sends no GitHub notice, so the card names them.
function releaseLines() {
  try {
    const issue = listIssues({state: 'open', labels: 'ops'}).find(
      i => i.title === 'Daily card',
    );
    if (!issue) return ['none'];
    const since = new Date(Date.now() - 14 * 864e5).toISOString();
    const comments = ghApi(`repos/${GH_REPO}/issues/${issue.number}/comments`, {
      query: {per_page: 100, since},
      paginate: true,
    });
    const events = parseEvents(comments, {owner: ownerOf(GH_REPO)});
    const out = [];
    for (const c of candidates(events)) {
      if (c.state === 'no-approval' && c.action) {
        out.push(
          `READY ${c.action} ${c.build}: to publish, comment on this issue: ${approvalReply(c)}`,
        );
      } else if (['approved', 'in-progress'].includes(c.state)) {
        out.push(`${c.action} ${c.build}: ${c.state}, the Promoter has it`);
      } else if (['failed', 'stale'].includes(c.state)) {
        out.push(`FAILED ${c.action} ${c.build}: ${c.reason}`);
      }
    }
    return out.length ? out : ['none'];
  } catch {
    return ['unavailable (gh offline or unauthenticated)'];
  }
}

// The feature briefs (the Scoper, docs/operations/feedback-graph.md). The owner
// answers each one with one reply on this issue: go, later or drop feature <n>.
function briefsLines() {
  try {
    return briefLines(loadBriefs());
  } catch {
    return ['unavailable (gh offline or unauthenticated)'];
  }
}

function replyDraftLines() {
  try {
    const rows = listIssues({state: 'open', labels: 'reply-draft', limit: 20});
    if (!rows.length) return ['none'];
    return rows
      .map(
        (r, i) =>
          `${String(i + 1).padStart(2)}. #${r.number} ${r.title.slice(0, 64)}`,
      )
      .concat([
        'to post: say "post replies <numbers>" → node scripts/review-reply.mjs post --issue=<n>',
      ]);
  } catch {
    return ['unavailable (gh offline or unauthenticated)'];
  }
}

function ciFollowUpLines() {
  try {
    // A loop draft = label OR branch pattern (the label sat on the issues only until
    // 2026-09-07, so a label-only query saw nothing). ops/* and repro-* are not fixes.
    const isLoop = r =>
      ((r.labels || []).some(l => l.name === 'remediation-drafted') ||
        /^qariah\/(fix|triage)-/.test(r.headRefName || '')) &&
      !/^(ops\/|qariah\/repro-)/.test(r.headRefName || '');
    // REST: the checks and `mergeable` are read only for the loop drafts.
    const rows = listOpenPulls({limit: 60, filter: isLoop});
    // A draft is blocked by a red check OR by a conflict with the base. The
    // auto-sprint adopts neither, so reporting only checks called a CONFLICTING
    // draft "green" and parked it silently (observed on #331, 2026-09-08).
    const redCheck = r =>
      (r.statusCheckRollup || []).some(c =>
        /FAIL|ERROR|TIMED_OUT|CANCELLED/i.test(c.conclusion || c.state || ''),
      );
    const conflicting = r => r.mergeable === 'CONFLICTING';
    const blocked = rows.filter(r => redCheck(r) || conflicting(r));
    if (!rows.length) return ['no open loop drafts'];
    if (!blocked.length) return [`all ${rows.length} loop drafts green`];
    return blocked.map(r => {
      const why = [
        redCheck(r) ? 'red check' : null,
        conflicting(r) ? 'CONFLICTING with base' : null,
      ]
        .filter(Boolean)
        .join(' + ');
      return `PR #${r.number} ${r.title.slice(0, 60)} — ${why}`;
    });
  } catch {
    return ['unavailable (gh offline or unauthenticated)'];
  }
}

// RELEASE WATCH. Two deterministic lines.
//   1. How many open issues wait for a release: a build carries the fix
//      (`fixed-in:<build>` label or a triage-state ledger row), but production
//      does not yet. These are NOT open work — the digest leaves them out too.
//   2. Each new build in `engagement.buildsToWatch` that no issue names as its
//      fix build. A hand-made build (hotfix, manual publish) skips post-sprint
//      Step 14b, so nothing records what it fixes unless someone runs
//      scripts/stamp-fixed-in.mjs. Build 1975 (PR #451) was the first miss.
// Cost: one listing of the open issues + one REST call per new build.

const RECENT_DAYS = 14;

// When did each build join buildsToWatch? From the git history of the rollout
// file. Returns null when the history is missing (a shallow CI or cloud
// checkout); the caller then uses shallowWatchBuilds().
function buildAddedDates() {
  try {
    if (
      execFileSync('git', ['rev-parse', '--is-shallow-repository'], {
        encoding: 'utf8',
        stdio: ['ignore', 'pipe', 'ignore'],
      }).trim() === 'true'
    )
      return null;
    const log = execFileSync(
      'git',
      ['log', '-p', '--reverse', '--format=@@COMMIT %cI', '--', CONFIG_PATH],
      {encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'], maxBuffer: 64e6},
    );
    const added = new Map();
    let date = null;
    for (const line of log.split('\n')) {
      const c = line.match(/^@@COMMIT (\S+)/);
      if (c) date = new Date(c[1]);
      const b = line.match(/^\+\s*"(\d{3,5})",?\s*$/);
      if (b && date && !added.has(b[1])) added.set(b[1], date);
    }
    return added.size ? added : null;
  } catch {
    return null;
  }
}

function openIssueLabels() {
  return listIssues({state: 'open'}).map(i => [
    i.number,
    i.labels.map(l => l.name),
  ]);
}

function releaseWatchLines(cfg) {
  const L = [];
  let ledger = new Map();
  try {
    ledger = parseTriageState(
      readFileSync('docs/operations/triage-state.md', 'utf8'),
    ).fixedInBuild;
  } catch {
    /* no ledger — the labels alone still count */
  }

  try {
    let waiting = 0;
    let behindFlag = 0;
    for (const [num, labels] of openIssueLabels()) {
      if (!resolveFixedIn(fixedInLabelOf(labels), ledger.get(num) || null))
        continue;
      waiting++;
      if (labels.some(l => l.startsWith('behind-flag:'))) behindFlag++;
    }
    L.push(
      `Waiting for a release: ${waiting} issues (fix built, not yet in production)` +
        (behindFlag ? `, ${behindFlag} of them also wait for a flag` : ''),
    );
  } catch {
    L.push(
      'Waiting for a release: unavailable (gh offline or unauthenticated)',
    );
  }

  const builds = (cfg && cfg.engagement && cfg.engagement.buildsToWatch) || [];
  const prod = Number(cfg && cfg.build) || 0;
  const dates = buildAddedDates();
  const since = Date.now() - RECENT_DAYS * 86_400_000;
  // No git history (a shallow clone, as in Claude Cloud): the rollout file
  // decides (scripts/lib/release-watch.mjs). When it cannot, list no builds.
  const recent = dates
    ? builds.filter(b =>
        dates.has(String(b))
          ? dates.get(String(b)).getTime() >= since
          : Number(b) > prod,
      )
    : shallowWatchBuilds(cfg) || [];
  const ledgerBuilds = new Set([...ledger.values()].map(String));
  // A build recorded in noFixBuilds (owner-actions.json, triage-loop Step 1.6).
  let noFix = new Set();
  try {
    noFix = new Set(noFixBuildsOf(loadOwnerActions()));
  } catch {
    /* a broken list file: the NEEDS YOU section says so */
  }
  for (const b of recent) {
    if (ledgerBuilds.has(String(b)) || noFix.has(String(b))) continue;
    let n;
    try {
      n = fixedInLabelled(b);
    } catch {
      L.push(`Build ${b}: could not check its fixed-in label (gh offline)`);
      continue;
    }
    if (!n)
      L.push(
        `Build ${b} has no fix record yet. Post-sprint Step 14b records it when a sprint closes, and triage-loop Step 1.6 records it by hand.`,
      );
  }
  return L;
}

// INTAKE. Does new work still enter the queue? (scripts/lib/intake.mjs)
// Three REST reads: the last Diagnostics Watch runs, the issues updated in the
// window, and the comments that github-actions[bot] wrote in the window.
function intakeLines() {
  try {
    const now = Date.now();
    const since = new Date(now - INTAKE_WINDOW_HOURS * 3_600_000).toISOString();
    const runs =
      (
        ghApi(`repos/${GH_REPO}/actions/workflows/diagnostics-watch.yml/runs`, {
          query: {per_page: 10},
        }) || {}
      ).workflow_runs || [];
    const issues = listIssues({state: 'all', since});
    const botComments = ghApi(`repos/${GH_REPO}/issues/comments`, {
      query: {since, per_page: 100},
      paginate: true,
    })
      .filter(c => c.user && c.user.login === 'github-actions[bot]')
      .map(c => ({issueNumber: Number(c.issue_url.split('/').pop())}));
    return [classifyIntake({now, runs, issues, botComments}).line];
  } catch (e) {
    return [
      `Intake: unknown — could not read GitHub (${String(e.message).slice(0, 80)})`,
    ];
  }
}

// --sections=all (default) | triage. `triage` leaves out SHIPPED: that section
// reads build/auto-sprint-last.json on the Mac, and the 3pm auto-sprint posts
// its own ship card.
const SECTIONS = String(ARGS.sections || 'all');
if (!['all', 'triage'].includes(SECTIONS)) {
  console.error(`❌ --sections=${SECTIONS}: use all or triage`);
  process.exit(2);
}
if (ARGS['post-issue'] === true || ARGS['post-issue'] === '') {
  console.error(
    "❌ --post-issue needs a title, e.g. --post-issue='Daily card'",
  );
  process.exit(2);
}

// Every line fits the phone width (44): a prose line wraps, and a HELD issue
// title is cut, because its number is what Omar acts on.
const cutTo = (l, w = 44) => (l.length > w ? `${l.slice(0, w - 1)}…` : l);

function opsBlock(cfg) {
  const L = [];
  const section = (title, lines, {cut = false} = {}) => {
    L.push('');
    L.push(title);
    for (const l of lines)
      L.push(...(cut ? [cutTo(`  ${l}`)] : wrap(`  ${l}`, 44, '    ')));
  };
  if (SECTIONS === 'all') section('SHIPPED', shippedLines());
  // The lines start with "Intake:", which the title already says.
  section(
    'INTAKE',
    intakeLines().map(l => l.replace(/^Intake: /, '')),
  );
  section('RELEASE', releaseLines());
  section('HELD (needs your decision)', heldLines(), {cut: true});
  section('BRIEFS', briefsLines());
  section('REPLY DRAFTS', replyDraftLines());
  section('CI FOLLOW-UP', ciFollowUpLines());
  section('RELEASE WATCH', releaseWatchLines(cfg));
  return L;
}

// --post-issue=<title>. One comment for each run, on the open `ops` issue with
// that title. The first line is the marker that scripts/run-health.mjs reads.
const OWNER_TZ = process.env.QARIAH_TZ || 'America/Los_Angeles';
const FENCE = '`'.repeat(3);
function postCard(text) {
  const title = String(ARGS['post-issue']);
  if (isShadowRun() && title !== SHADOW_CARD_TITLE) {
    throw new Error(
      `shadow mode posts the card only to "${SHADOW_CARD_TITLE}", not to "${title}"`,
    );
  }
  const opts = {allowInShadow: title === SHADOW_CARD_TITLE};
  const issue = findOrCreateIssue(
    {
      title,
      label: 'ops',
      body:
        'One comment for each scheduled run: the daily card (`scripts/daily-card.mjs --post-issue`) ' +
        'and the `run-health` lines (`scripts/run-end.sh`). `scripts/run-health.mjs` reads them. ' +
        'See planning/claude-cloud-migration-plan.md §8 and §11.',
    },
    opts,
  );
  if (issue.created)
    console.error(
      `daily-card: created issue #${issue.number} "${title}"${issue.pinned ? ' (pinned)' : ' (could not pin it; pin it by hand)'}`,
    );
  const date = new Date().toLocaleDateString('en-CA', {timeZone: OWNER_TZ});
  const host = isCloudSession() ? 'cloud' : 'mac';
  const body = [
    `<!-- daily-card date=${date} sections=${SECTIONS} host=${host} -->`,
    `**Daily card** · ${date} · ${SECTIONS} · ${host}`,
    '',
    `${FENCE}text`,
    text.split(FENCE).join("'''"),
    FENCE,
  ].join('\n');
  const url = commentOnIssue(issue.number, body, opts);
  console.error(`daily-card: posted on ${url}`);
}

// NEEDS YOU. The owner's next steps of the Claude Cloud migration
// (docs/operations/owner-actions.json, scripts/owner-actions.mjs). Each check
// reads live state, so a prompt appears only on the days Omar must act, and
// it goes away by itself when the step is done. REST reads only.
function ownerActions() {
  try {
    // Omar's `owner-reply:` comments on the card issue apply first
    // (scripts/lib/owner-replies.mjs), so an answered step does not come back.
    const {list, repliesError} = loadOwnerActionsWithReplies();
    if (!list) return {error: 'docs/operations/owner-actions.json is missing'};
    // The owner queue (scripts/owner-queue.mjs): one line for each open
    // decision or action. A queue key that equals an item id owns the line.
    const queue = readOwnerQueue();
    return {
      results: dropOverlap(
        evaluateOwnerActions(list, {
          today: ownerDate(Date.now()),
          cloud: isCloudSession(),
          facts: makeFacts(list),
        }),
        queue.items,
      ),
      queue,
      repliesError,
    };
  } catch (e) {
    return {error: String(e.message || e).slice(0, 120)};
  }
}

function ownerLines(owner) {
  if (!owner) return [];
  // 42 + the 2-space indent the caller adds = the card's 44.
  if (owner.error) return wrap(`unavailable (${owner.error})`, 42);
  const lines = cardSection(owner.results, 42).flatMap(l =>
    l.length > 42 ? wrap(l, 42, '   ') : [l],
  );
  const queued = needsYouLines((owner.queue && owner.queue.items) || []);
  if (queued.length) {
    if (lines[0] === 'none') lines.shift();
    lines.push(...queued.flatMap(l => wrap(`Q ${l}`, 42, '   ')));
  }
  if (owner.queue && owner.queue.error)
    lines.push(...wrap(`owner queue not read (${owner.queue.error})`, 42));
  if (owner.repliesError)
    lines.push(...wrap(`owner replies not read (${owner.repliesError})`, 42));
  return lines;
}

// --- render ------------------------------------------------------------------

// The owner's layout (2026-10-11; FREEZES (ANR) since 2026-10-20), top to
// bottom: the header, people and the journey, ACTIVE, USE, FAILURES, FREEZES
// (ANR), the ops sections, NEEDS YOU.
function render(
  {liveBuilds, peopleWindows, journeyWindows, usage, active, stuck},
  failures,
  crashes,
  cfg,
  anr,
  owner,
) {
  const L = [];

  // The owner's date, not toISOString(): the loop runs in the evening Pacific,
  // which is already tomorrow in UTC, and a card stamped with tomorrow's date
  // reads as stale data from the future.
  const now = new Date();
  const today = now.toLocaleDateString('en-CA', {timeZone: OWNER_TZ});
  const weekday = now.toLocaleDateString('en-US', {
    weekday: 'short',
    timeZone: OWNER_TZ,
  });
  // The rollout lines print only while a rollout is active (owner, 2026-10-30).
  const rollout = !!(cfg && cfg.active === true);
  L.push(
    ...renderHeader({
      date: today,
      weekday,
      windowEnd: AT_LA,
      ios: rollout ? ARGS.ios || cfg._cardIos : null,
      android: rollout ? ARGS.android || cfg._cardAndroid : null,
    }),
  );

  L.push('', ...renderBuilds(liveBuilds, peopleWindows));
  L.push('', ...renderJourneyWindows(journeyWindows));
  L.push('', ...renderActive(active));
  L.push('', ...renderUse(usage));

  // Failures: enumerated when present, one clean line when not. The shape of this
  // block is deliberately allowed to change day to day — a fixed empty table is
  // something the eye learns to skip.
  // The journey lines count the last 7 days (collect(), STUCK_DAYS); the
  // crash lines count 14 days (sentryFailures).
  L.push('');
  const hasAny = failures.length > 0 || (crashes && crashes.length > 0);
  if (!hasAny) {
    L.push('✅ No failures');
  } else {
    L.push('⚠️ FAILURES');
    for (const f of failures) {
      L.push(
        `${String(f.n).padStart(3)} ${f.platform} · ${f.what}, 7d (b${f.build})`,
      );
    }
    for (const c of crashes || []) {
      // The title gives way, so the builds always fit the phone width.
      const tail = ` (b${c.builds.join('/')})`;
      const room = 44 - 4 - tail.length;
      const title =
        c.title.length > room ? `${c.title.slice(0, room - 1)}…` : c.title;
      L.push(`${String(c.users).padStart(3)} ${title}${tail}`);
    }
  }
  // Not a failure: these people left before the 12 s stall timer could fire.
  // One line for each platform, all builds together, to fit 44 columns.
  const left = new Map();
  for (const f of leftDuringSplash(stuck || []))
    left.set(f.platform, (left.get(f.platform) || 0) + f.n);
  for (const [platform, n] of left)
    L.push(`  (${n} ${platform} left at the splash, 7d)`);

  if (anr) L.push('', ...renderAnrCard(anr, anrOptions(cfg)));
  if (!ARGS['no-ops']) L.push(...opsBlock(cfg));
  // NEEDS YOU comes last (owner, 2026-10-11).
  if (owner) {
    L.push('', 'NEEDS YOU');
    for (const l of ownerLines(owner)) L.push(`  ${l}`);
  }
  return L.join('\n');
}

function emit(text) {
  console.log(text);
  if (ARGS['post-issue'] && !ARGS.json) postCard(text);
}

async function main() {
  if ((!PH_TOKEN || !PH_PROJECT) && !ARGS['release-watch']) {
    console.error(
      '❌ POSTHOG_PERSONAL_API_TOKEN + POSTHOG_PROJECT_ID required. Source .env.local.',
    );
    process.exit(1);
  }
  const cfg = loadConfig();

  // `--release-watch` prints only that section. It needs gh, not PostHog.
  if (ARGS['release-watch']) {
    emit(['RELEASE WATCH', ...releaseWatchLines(cfg)].join('\n  '));
    return;
  }

  if (ARGS.anr) {
    const anr = await collectAnr(cfg);
    if (ARGS.json) console.log(JSON.stringify(anr, null, 2));
    else emit(renderAnrCard(anr, anrOptions(cfg)).join('\n'));
    return;
  }

  const [data, anr] = await Promise.all([
    collect(cfg),
    ARGS['no-anr'] ? null : collectAnr(cfg),
  ]);
  const owner = ARGS['no-owner'] ? null : ownerActions();

  const failures = journeyFailures(data.stuck);
  const crashes = await sentryFailures(data.builds, cfg);

  if (ARGS.json) {
    console.log(
      JSON.stringify(
        {
          ...data,
          // The end of the windows (ISO, UTC): the snapshot's header.measuredAt.
          at: AT.toISOString(),
          failures,
          leftDuringSplash: leftDuringSplash(data.stuck),
          crashes,
          crashesFailedRequests: sentryFailedRequests,
          anr,
          owner,
        },
        null,
        2,
      ),
    );
    return;
  }
  emit(render(data, failures, crashes, cfg, anr, owner));
}

main().catch(e => {
  console.error(`❌ ${e.message}`);
  process.exit(1);
});
