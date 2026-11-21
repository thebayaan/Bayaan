// @ai
//
// scripts/lib/play-rollout-mirror.mjs
// -----------------------------------
// The pure rules of scripts/play-rollout-mirror.mjs: no network, no file
// access, so scripts/__tests__/play-rollout-mirror.test.mjs runs them as is.
//
// The mirror gives the Android production release the same reach as the iOS
// phased release of the same version. Apple advances its phased release one
// rung each day (1, 2, 5, 10, 20, 50, 100%) and Play holds a staged rollout at
// the fraction that was last set. So the Android fraction follows the iOS rung:
//   - iOS ACTIVE, day d  → Android at the rung of day d;
//   - iOS COMPLETE       → Android completed (100%);
//   - iOS PAUSED, INACTIVE, no phased release, any other state → Android holds;
//   - a newer iOS version is live → Android holds, whatever the state says.
// The mirror only raises the fraction. It never lowers it, and it never changes
// a halted, draft or completed release. A pause on iOS
// (`node scripts/asc-phased-release.mjs pause`) therefore holds both platforms.
//
// Why the last rule: when Apple releases a newer version, it ends the phased
// release of the older one, and that state then reads COMPLETE although the
// older version never reached 100%. On 2026-11-08 at 02:20Z the release of the
// iOS hotfix 3.2.4 turned the PAUSED 3.2.3 (day 6) into COMPLETE, and the mirror
// moved Android vc3763 from 50% to completed (100%) with no owner decision.
//
// A release with no iOS release beside it uses the calendar mode instead
// (calendarTarget() below): the same ladder, counted in days from the date on
// which Play published the release.

// Apple's fixed ladder, by day index (the same table as asc-phased-release.mjs).
export const LADDER = [1, 2, 5, 10, 20, 50, 100];

// App Store states of a version that is live, or that Apple is about to make
// live. Both the old `appStoreState` and the new `appVersionState` names.
const LIVE_STATES = new Set([
  'READY_FOR_SALE',
  'PROCESSING_FOR_APP_STORE',
  'PENDING_APPLE_RELEASE',
  'READY_FOR_DISTRIBUTION',
  'PROCESSING_FOR_DISTRIBUTION',
]);

// Compare two dotted version strings as numbers ("3.2.10" > "3.2.9").
export function compareVersions(a, b) {
  const pa = String(a).split('.').map(Number);
  const pb = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const d = (pa[i] || 0) - (pb[i] || 0);
    if (d) return d;
  }
  return 0;
}

// The newest iOS version that supersedes `tracked`, or null.
// `versions` is a list of appStoreVersions attributes ({versionString,
// appStoreState, appVersionState}). A newer version in a live state supersedes
// the tracked one; so does a tracked state of REPLACED_WITH_NEW_VERSION.
export function supersededBy(versions, tracked) {
  const states = v => [v?.appStoreState, v?.appVersionState].filter(Boolean);
  const newer = (versions ?? [])
    .filter(
      v =>
        compareVersions(v.versionString, tracked) > 0 &&
        states(v).some(s => LIVE_STATES.has(s)),
    )
    .map(v => v.versionString)
    .sort(compareVersions);
  if (newer.length) return newer[newer.length - 1];
  const me = (versions ?? []).find(v => v.versionString === tracked);
  if (states(me).includes('REPLACED_WITH_NEW_VERSION'))
    return 'a newer version';
  return null;
}

// The Android target for an iOS phased-release state.
// Returns {fraction, complete, reason}: `fraction` is a number in (0, 1], or
// null for "hold"; `complete` is true when Android goes to 100%.
// `opts.supersededBy` (from supersededBy()) makes the mirror hold.
export function iosTarget(phased, opts = {}) {
  if (opts.supersededBy) {
    return {
      fraction: null,
      complete: false,
      reason: `iOS superseded by ${opts.supersededBy}: its phased release ended early, so the owner sets the Android target`,
    };
  }
  if (!phased) {
    return {
      fraction: null,
      complete: false,
      reason: 'iOS has no phased release',
    };
  }
  const st = phased.phasedReleaseState;
  const day = phased.currentDayNumber;
  if (st === 'COMPLETE') {
    return {fraction: 1, complete: true, reason: 'iOS phased release COMPLETE'};
  }
  if (st === 'ACTIVE') {
    if (typeof day !== 'number' || day < 1) {
      return {
        fraction: null,
        complete: false,
        reason: 'iOS ACTIVE with no day counter yet',
      };
    }
    const rung = LADDER[Math.min(day, LADDER.length) - 1];
    return {
      fraction: rung / 100,
      complete: rung === 100,
      reason: `iOS ACTIVE, day ${day} (${rung}%)`,
    };
  }
  if (st === 'PAUSED') {
    return {
      fraction: null,
      complete: false,
      reason: `iOS PAUSED at day ${day ?? '?'}`,
    };
  }
  if (st === 'INACTIVE') {
    return {
      fraction: null,
      complete: false,
      reason: 'iOS phased release not started',
    };
  }
  return {
    fraction: null,
    complete: false,
    reason: `iOS state ${st} is unknown here`,
  };
}

// The calendar mode (owner, 2026-11-21: an Android production release with no
// iOS release beside it). `androidMirror` has "schedule": "calendar" and
// "day1": "<YYYY-MM-DD>", the UTC date on which Play showed the release
// PUBLISHED. Day d after day1 (day1 is day 1) takes the rung of day d of the
// same ladder: 1, 2, 5, 10, 20, 50, 100%. The mirror holds while the release
// is not PUBLISHED (in review, or approved and not published), and before
// day1. planAndroid() keeps the other rules: only up, and never a halted,
// draft or completed release.

const DATE_RE = /^(\d{4})-(\d{2})-(\d{2})$/;

// Milliseconds of the UTC midnight of a YYYY-MM-DD date, or null.
function utcDay(date) {
  const m = DATE_RE.exec(String(date ?? ''));
  if (!m) return null;
  const ms = Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
  // Date.UTC rolls 2026-02-30 over to March: refuse a date that is not real.
  return new Date(ms).toISOString().slice(0, 10) === m[0] ? ms : null;
}

// The YYYY-MM-DD date of `now` in UTC.
export function utcDate(now = new Date()) {
  return new Date(now).toISOString().slice(0, 10);
}

// The day number of `today` in a ramp that starts on `day1` (day1 is 1), or
// null when a date is not a real YYYY-MM-DD date.
export function calendarDay(day1, today) {
  const a = utcDay(day1);
  const b = utcDay(today);
  if (a == null || b == null) return null;
  return Math.round((b - a) / 86_400_000) + 1;
}

// The Android target in calendar mode. Same shape as iosTarget():
// {fraction, complete, reason}; fraction null = hold.
// `lifecycle` is the release state from play-release-state.mjs (PUBLISHED,
// IN_REVIEW, APPROVED_NOT_PUBLISHED, ...), or null when Play lists no state.
export function calendarTarget({day1, today, lifecycle}) {
  if (lifecycle !== 'PUBLISHED') {
    return {
      fraction: null,
      complete: false,
      reason: `release is ${
        lifecycle ?? 'not listed'
      }, not PUBLISHED: the calendar waits`,
    };
  }
  if (!day1) {
    return {
      fraction: null,
      complete: false,
      reason: 'androidMirror has no day1 date',
    };
  }
  const day = calendarDay(day1, today);
  if (day == null) {
    return {
      fraction: null,
      complete: false,
      reason: `day1 "${day1}" or today "${today}" is not a YYYY-MM-DD date`,
    };
  }
  if (day < 1) {
    return {
      fraction: null,
      complete: false,
      reason: `today (${today}) is before day1 (${day1})`,
    };
  }
  const rung = LADDER[Math.min(day, LADDER.length) - 1];
  return {
    fraction: rung / 100,
    complete: rung === 100,
    reason: `calendar day ${day} from ${day1} (${rung}%)`,
  };
}

// The day1 date that calendar mode uses (owner, 2026-11-21: nobody must type
// day1 by hand). `configured` is androidMirror.day1 from
// active-rollout.json; `recorded` is the date that an earlier run on this Mac
// wrote when it first saw the release PUBLISHED (the ramp folder, day1.json).
// A configured date wins. With none, the first run that sees PUBLISHED records
// today. Returns {day1, record}: record = true tells the caller to write day1
// (only with --apply).
export function resolveDay1({configured, recorded, lifecycle, today}) {
  if (configured) return {day1: configured, record: false};
  if (recorded) return {day1: recorded, record: false};
  if (lifecycle === 'PUBLISHED') return {day1: today, record: true};
  return {day1: null, record: false};
}

// The lifecycle state of `versionCode` in the rows of releaseStates()
// (scripts/lib/play-release-state.mjs), or null.
export function lifecycleOf(rows, versionCode) {
  const vc = String(versionCode);
  const row = (rows ?? []).find(r => (r.versionCodes ?? []).includes(vc));
  return row ? row.state : null;
}

// The release of `versionCode` on a track, or null.
export function findRelease(track, versionCode) {
  const vc = String(versionCode);
  return (
    (track?.releases ?? []).find(r =>
      (r.versionCodes ?? []).map(String).includes(vc),
    ) ?? null
  );
}

// What to do on Android. Returns {action, fraction, reason}, where action is
// 'none' (nothing to change), 'set' (raise the fraction), 'complete', or
// 'done' (the release is completed: the mirror has nothing more to do).
export function planAndroid(target, release) {
  if (!release) {
    return {
      action: 'none',
      fraction: null,
      reason: 'the version code is not on the production track',
    };
  }
  if (release.status === 'completed') {
    return {
      action: 'done',
      fraction: 1,
      reason: 'Android release completed (100%)',
    };
  }
  if (release.status !== 'inProgress') {
    return {
      action: 'none',
      fraction: null,
      reason: `Android release is ${release.status}; the mirror changes only a staged (inProgress) release`,
    };
  }
  const now = Number(release.userFraction);
  if (target.fraction == null) {
    return {action: 'none', fraction: now, reason: `hold: ${target.reason}`};
  }
  if (target.complete) {
    return {action: 'complete', fraction: 1, reason: target.reason};
  }
  // A small margin, because Play returns the fraction as a float.
  if (target.fraction > now + 1e-9) {
    return {action: 'set', fraction: target.fraction, reason: target.reason};
  }
  return {
    action: 'none',
    fraction: now,
    reason: `Android already at ${pct(now)}; ${target.reason}`,
  };
}

// The new production track for a plan. `set` changes only the fraction of the
// matching release and keeps every other release (the completed one that Play
// serves to the rest). `complete` leaves only the matching release, completed.
// `halt` marks the matching staged release halted and keeps the rest: Play then
// serves the completed release to every new install (the rollback path,
// docs/operations/feedback-graph.md "Rollback and hotfix").
export function trackForPlan(track, versionCode, plan) {
  const vc = String(versionCode);
  const match = r => (r.versionCodes ?? []).map(String).includes(vc);
  if (plan.action === 'halt') {
    const rel = track.releases.find(match);
    if (!rel || rel.status !== 'inProgress')
      throw new Error(
        `halt: vc ${vc} is ${rel ? rel.status : 'not on the production track'}; only a staged (inProgress) release halts`,
      );
    return {
      track: track.track,
      releases: track.releases.map(r =>
        match(r) ? {...r, status: 'halted'} : r,
      ),
    };
  }
  if (plan.action === 'set') {
    return {
      track: track.track,
      releases: track.releases.map(r =>
        match(r) ? {...r, userFraction: plan.fraction} : r,
      ),
    };
  }
  if (plan.action === 'complete') {
    const done = {...track.releases.find(match), status: 'completed'};
    delete done.userFraction;
    return {track: track.track, releases: [done]};
  }
  throw new Error(`no track change for action ${plan.action}`);
}

// The production track after a promotion of `versionCode` from another track
// at `fraction`. It keeps the completed production release, so that Play goes
// on serving it to the users outside the fraction. It refuses while a staged
// rollout is live, because the new release list would end it.
export function promoteTrack({
  production,
  source,
  versionCode,
  fraction,
  notes,
}) {
  if (!(fraction > 0 && fraction < 1)) {
    throw new Error(
      `a staged rollout needs a fraction strictly between 0 and 1, got ${fraction}`,
    );
  }
  const from = findRelease(source, versionCode);
  if (!from)
    throw new Error(
      `version code ${versionCode} is not on the ${source?.track ?? 'source'} track`,
    );
  if (findRelease(production, versionCode)) {
    throw new Error(
      `version code ${versionCode} is already on the production track`,
    );
  }
  const live = (production?.releases ?? []).filter(
    r => r.status === 'inProgress',
  );
  if (live.length) {
    throw new Error(
      `a staged rollout is live on production (${live.map(r => (r.versionCodes ?? []).join(',')).join('; ')}); complete or halt it first`,
    );
  }
  const releaseNotes = notes
    ? [{language: 'en-US', text: notes}]
    : from.releaseNotes;
  const release = {
    name: from.name ?? String(versionCode),
    versionCodes: [String(versionCode)],
    status: 'inProgress',
    userFraction: fraction,
    ...(releaseNotes ? {releaseNotes} : {}),
  };
  const kept = (production?.releases ?? []).filter(
    r => r.status === 'completed',
  );
  return {track: 'production', releases: [release, ...kept]};
}

export function pct(fraction) {
  return fraction == null || Number.isNaN(fraction)
    ? '—'
    : `${Math.round(fraction * 1000) / 10}%`;
}
