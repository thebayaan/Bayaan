// @ai
//
// scripts/lib/asc-submit-release.mjs
// ----------------------------------
// The rules behind `scripts/asc-submit-release.mjs` (Graph v2 W4, decision D5 A).
//
// A public beta is already a build on the production app record, so production
// on iOS needs no new archive. It needs a new App Store version that uses that
// build, with a phased release, sent to App Review. This file reads the state
// of App Store Connect, makes the plan of API calls, and runs the plan.
//
// The plan is pure: planRelease() takes a snapshot and returns the steps.
// readSnapshot() and runSubmit() take the API calls as arguments, so a test
// gives them fake answers. This file has no network and no process exit.
//
// Each run reads the state again before each write and does only the first step
// that is not done. So a second run after a partial run skips the done steps.
//
// iOS phased release is per version and is not inherited
// (docs/operations/standing-rules/versioning-publishing.md). The plan creates a
// phased release on each new version, and the submit runs only after the check
// of `asc-phased-release.mjs status --require` passes (runRequire()).

/** The exit codes of the script. */
export const EXIT = Object.freeze({
  OK: 0,
  API: 1,
  USAGE: 2,
  REFUSED: 3,
});

/** Version states that are already out. */
export const LIVE_STATES = new Set([
  'READY_FOR_SALE',
  'READY_FOR_DISTRIBUTION',
]);

/** Version states that a new version cannot pass: Apple has it, or it waits to go out. */
export const BLOCKING_STATES = new Set([
  'WAITING_FOR_REVIEW',
  'IN_REVIEW',
  'PENDING_DEVELOPER_RELEASE',
  'PENDING_APPLE_RELEASE',
  'PROCESSING_FOR_APP_STORE',
  'PROCESSING_FOR_DISTRIBUTION',
  'ACCEPTED',
]);

/** Version states in which this script can change the version. */
export const EDITABLE_STATES = new Set([
  'PREPARE_FOR_SUBMISSION',
  'READY_FOR_REVIEW',
]);

/** Version states that Apple can edit again only after a person looks. */
export const OPEN_OTHER_STATES = new Set([
  'PREPARE_FOR_SUBMISSION',
  'READY_FOR_REVIEW',
  'REJECTED',
  'METADATA_REJECTED',
  'DEVELOPER_REJECTED',
  'INVALID_BINARY',
  'WAITING_FOR_EXPORT_COMPLIANCE',
]);

/** Review submission states that this script reads. */
export const OPEN_SUBMISSION_STATES = [
  'READY_FOR_REVIEW',
  'WAITING_FOR_REVIEW',
  'IN_REVIEW',
  'UNRESOLVED_ISSUES',
];

/** Review submission states after the submit. */
export const SENT_SUBMISSION_STATES = new Set([
  'WAITING_FOR_REVIEW',
  'IN_REVIEW',
]);

/** Apple's limit for the "What's New" text. */
export const WHATS_NEW_MAX = 4000;

export const RELEASE_TYPE = 'AFTER_APPROVAL';

export const USAGE =
  'usage: node scripts/asc-submit-release.mjs --build=<n> [--version=<x.y.z>] ' +
  '[--whats-new-file=<path>] [--apply] [--json]';

const KNOWN_FLAGS = new Set([
  'build',
  'version',
  'whats-new-file',
  'apply',
  'json',
  'help',
]);

/**
 * Read the command line (without `node` and the script path).
 * Returns {build, version, whatsNewFile, apply, json, help, error}.
 * `error` is a usage message or null.
 */
export function parseCli(argv) {
  const out = {
    build: null,
    version: null,
    whatsNewFile: null,
    apply: false,
    json: false,
    help: false,
    error: null,
  };
  const fail = why => ({...out, error: `${USAGE}\n${why}`});
  for (const a of argv) {
    const m = a.match(/^--([a-z-]+)(?:=(.*))?$/);
    if (!m) return fail(`unexpected argument: ${a}`);
    const [, name, value] = m;
    if (!KNOWN_FLAGS.has(name)) return fail(`unknown option: --${name}`);
    if (name === 'apply' || name === 'json' || name === 'help') {
      if (value !== undefined) return fail(`--${name} takes no value`);
      out[name] = true;
    } else if (value === undefined || value === '') {
      return fail(`--${name} needs a value (--${name}=<value>)`);
    } else if (name === 'build') {
      out.build = value;
    } else if (name === 'version') {
      out.version = value;
    } else {
      out.whatsNewFile = value;
    }
  }
  if (out.help) return out;
  if (!out.build || !/^\d+$/.test(out.build)) {
    return fail(
      '--build=<n> is required. <n> is the build number (CFBundleVersion).',
    );
  }
  if (out.version && !/^\d+(\.\d+){0,2}$/.test(out.version)) {
    return fail(`--version must look like 3.2.5, not "${out.version}"`);
  }
  if (out.apply && !out.whatsNewFile) {
    return fail(
      '--apply needs --whats-new-file=<path>: each localization gets that "What\'s New" text.',
    );
  }
  return out;
}

/** Check the "What's New" text. Returns a usage message or null. */
export function whatsNewError(text) {
  if (!text || !text.trim()) return 'the --whats-new-file is empty';
  if (text.length > WHATS_NEW_MAX) {
    return `the --whats-new-file has ${text.length} characters. Apple accepts ${WHATS_NEW_MAX} at most.`;
  }
  return null;
}

/** Compare two version strings by number. Returns <0, 0 or >0. */
export function compareVersions(a, b) {
  const pa = String(a).split('.').map(Number);
  const pb = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const d = (pa[i] || 0) - (pb[i] || 0);
    if (d !== 0) return d;
  }
  return 0;
}

const enc = encodeURIComponent;
const versionState = attrs =>
  attrs?.appStoreState ?? attrs?.appVersionState ?? null;

/** Call `get` and give null for a 404. Other errors go up. */
async function getOrNull(get, path) {
  try {
    return await get(path);
  } catch (e) {
    if (e && e.status === 404) return null;
    throw e;
  }
}

/**
 * Read what the plan needs from App Store Connect. Read only.
 *
 * `get(path)` returns the JSON body for a path such as `/v1/apps?...`. It
 * throws on an HTTP error, with `status` on the error (scripts/lib/asc-client.mjs,
 * ascGet).
 */
export async function readSnapshot(get, {bundleId, build, version = null}) {
  const apps = await get(
    `/v1/apps?filter[bundleId]=${enc(bundleId)}&fields[apps]=bundleId&limit=20`,
  );
  const app = (apps.data || []).find(a => a.attributes?.bundleId === bundleId);
  if (!app) return {bundleId, appId: null};
  const appId = app.id;

  const b = await get(
    `/v1/builds?filter[app]=${enc(appId)}&filter[version]=${enc(build)}` +
      '&include=preReleaseVersion&limit=10',
  );
  const trains = new Map(
    (b.included || [])
      .filter(x => x.type === 'preReleaseVersions')
      .map(x => [x.id, x.attributes || {}]),
  );
  const builds = (b.data || []).map(x => {
    const train =
      trains.get(x.relationships?.preReleaseVersion?.data?.id) || {};
    return {
      id: x.id,
      number: x.attributes?.version,
      processingState: x.attributes?.processingState ?? null,
      expired: Boolean(x.attributes?.expired),
      marketingVersion: train.version ?? null,
      platform: train.platform ?? null,
    };
  });

  const vs = await get(
    `/v1/apps/${enc(appId)}/appStoreVersions?filter[platform]=IOS&limit=200`,
  );
  const versions = (vs.data || []).map(v => ({
    id: v.id,
    versionString: v.attributes?.versionString,
    state: versionState(v.attributes),
    releaseType: v.attributes?.releaseType ?? null,
  }));

  // The target version string: --version, or the one marketing version of the build.
  const marketing = [
    ...new Set(builds.map(x => x.marketingVersion).filter(Boolean)),
  ];
  const targetString =
    version || (marketing.length === 1 ? marketing[0] : null);

  let target = null;
  const record = versions.find(v => v.versionString === targetString);
  if (record) {
    const vb = await getOrNull(
      get,
      `/v1/appStoreVersions/${enc(record.id)}/build`,
    );
    const ph = await getOrNull(
      get,
      `/v1/appStoreVersions/${enc(record.id)}/appStoreVersionPhasedRelease`,
    );
    const loc = await get(
      `/v1/appStoreVersions/${enc(
        record.id,
      )}/appStoreVersionLocalizations?limit=50`,
    );
    target = {
      ...record,
      buildId: vb?.data?.id ?? null,
      phased: ph?.data
        ? {
            id: ph.data.id,
            state: ph.data.attributes?.phasedReleaseState ?? null,
          }
        : null,
      localizations: (loc.data || []).map(l => ({
        id: l.id,
        locale: l.attributes?.locale,
        whatsNew: l.attributes?.whatsNew ?? null,
      })),
    };
  }

  const rs = await get(
    `/v1/reviewSubmissions?filter[app]=${enc(appId)}&filter[platform]=IOS` +
      `&filter[state]=${OPEN_SUBMISSION_STATES.join(',')}&limit=20`,
  );
  const submissions = [];
  for (const s of rs.data || []) {
    const items = await get(
      `/v1/reviewSubmissions/${enc(
        s.id,
      )}/items?include=appStoreVersion&limit=50`,
    );
    submissions.push({
      id: s.id,
      state: s.attributes?.state ?? null,
      items: (items.data || []).map(i => ({
        id: i.id,
        state: i.attributes?.state ?? null,
        versionId: i.relationships?.appStoreVersion?.data?.id ?? null,
      })),
    });
  }

  return {
    bundleId,
    appId,
    builds,
    versions,
    versionsComplete: !vs.links?.next,
    targetString,
    target,
    submissions,
  };
}

const refuse = (rule, detail) => ({
  refusal: {rule, detail},
  steps: [],
  target: null,
});

/**
 * Make the plan. Pure.
 *
 * Returns {refusal, target, steps}. `refusal` is {rule, detail} or null. Each
 * step is {id, kind: 'write'|'check', status: 'todo'|'done', what, method,
 * path, body}. A `todo` write that needs an id that does not exist yet has a
 * `<...>` mark in its path: runSubmit() never runs such a step, because the
 * step that makes the id comes first.
 */
export function planRelease(
  snap,
  {build, version = null, whatsNew = null} = {},
) {
  if (!snap.appId) {
    return refuse(
      'no-app',
      `App Store Connect has no app with the bundle id ${snap.bundleId}.`,
    );
  }

  // The build.
  let builds = snap.builds.filter(
    b => b.platform == null || b.platform === 'IOS',
  );
  if (version) builds = builds.filter(b => b.marketingVersion === version);
  if (builds.length === 0) {
    if (version && snap.builds.length > 0) {
      const have = snap.builds.map(b => b.marketingVersion).join(', ');
      return refuse(
        'version-mismatch',
        `--version=${version} does not match build ${build}: its marketing version is ${have}. They must match.`,
      );
    }
    return refuse(
      'build-not-found',
      `build ${build} is not on App Store Connect for ${snap.bundleId}.`,
    );
  }
  if (builds.length > 1) {
    const have = builds.map(b => b.marketingVersion).join(', ');
    return refuse(
      'build-ambiguous',
      `build ${build} exists in more than one marketing version (${have}). Give --version=<x.y.z>.`,
    );
  }
  const b = builds[0];
  if (b.processingState !== 'VALID') {
    return refuse(
      'build-not-valid',
      `build ${build} is ${
        b.processingState ?? 'in an unknown state'
      }, not VALID. Apple must finish the processing first.`,
    );
  }
  if (b.expired) {
    return refuse(
      'build-expired',
      `build ${build} has expired in TestFlight. Apple does not accept it for review.`,
    );
  }
  const vstr = b.marketingVersion;
  if (!vstr) {
    return refuse(
      'build-no-version',
      `App Store Connect gives no marketing version for build ${build}.`,
    );
  }

  // The other versions.
  const others = snap.versions.filter(v => v.versionString !== vstr);
  const busy = others.find(v => BLOCKING_STATES.has(v.state));
  if (busy) {
    return refuse(
      'other-version-in-review',
      `iOS ${busy.versionString} is ${busy.state}. Only one version can go to review at a time. ` +
        'Wait until Apple releases it, or remove it from review in App Store Connect.',
    );
  }
  const live = snap.versions
    .filter(v => LIVE_STATES.has(v.state))
    .sort((x, y) => compareVersions(y.versionString, x.versionString))[0];
  if (!live && !snap.versionsComplete) {
    return refuse(
      'versions-unread',
      'the first page of App Store versions has no live version and more pages exist, so the live version is not known.',
    );
  }
  if (live && compareVersions(vstr, live.versionString) <= 0) {
    return refuse(
      'not-higher-than-live',
      `version ${vstr} is not higher than the live version ${live.versionString} (${live.state}). ` +
        'Apple accepts only a higher version string. Ship a build of a higher marketing version.',
    );
  }
  const open = others.find(v => OPEN_OTHER_STATES.has(v.state));
  if (open) {
    return refuse(
      'other-version-open',
      `iOS ${open.versionString} is ${open.state}. Apple keeps one open version for each platform. ` +
        'Submit or delete that version in App Store Connect first.',
    );
  }

  // The target version.
  const t =
    snap.target && snap.target.versionString === vstr ? snap.target : null;
  const sent = t && BLOCKING_STATES.has(t.state);
  if (t && !sent && !EDITABLE_STATES.has(t.state)) {
    return refuse(
      'version-state',
      `iOS ${vstr} is ${t.state}. This script changes a version only in PREPARE_FOR_SUBMISSION. A person must look at it.`,
    );
  }
  if (t && t.buildId && t.buildId !== b.id && sent) {
    return refuse(
      'sent-with-other-build',
      `iOS ${vstr} is ${t.state} with a different build. Remove it from review before you send build ${build}.`,
    );
  }

  // The review submissions.
  const hasVersion = s =>
    t && s.items.some(i => i.versionId === t.id && i.state !== 'REMOVED');
  const mine = snap.submissions.find(hasVersion) || null;
  if (mine && mine.state === 'UNRESOLVED_ISSUES') {
    return refuse(
      'review-unresolved',
      `the review submission of iOS ${vstr} has unresolved issues (Apple rejected it). A person must answer App Review.`,
    );
  }
  const draft =
    mine && mine.state === 'READY_FOR_REVIEW'
      ? mine
      : snap.submissions.find(s => s.state === 'READY_FOR_REVIEW') || null;
  const foreign = snap.submissions.find(
    s => s !== mine && s.state !== 'READY_FOR_REVIEW',
  );
  if (foreign && !sent) {
    return refuse(
      'other-submission-open',
      `an iOS review submission is ${foreign.state} and does not hold iOS ${vstr}. Wait until Apple finishes it.`,
    );
  }
  if (draft && !hasVersion(draft)) {
    const extra = draft.items.filter(i => i.state !== 'REMOVED');
    if (extra.length > 0) {
      return refuse(
        'draft-has-other-items',
        `the draft review submission ${draft.id} holds ${extra.length} other item(s). The submit would send them too. Clear it in App Store Connect first.`,
      );
    }
  }
  const submitted = Boolean(
    sent || (mine && SENT_SUBMISSION_STATES.has(mine.state)),
  );

  const vid = t ? t.id : '<new version id>';
  const steps = [];
  const step = (id, done, what, method, path, body, kind = 'write') =>
    steps.push({
      id,
      kind,
      status: done ? 'done' : 'todo',
      what,
      method,
      path,
      body,
    });

  step(
    'create-version',
    Boolean(t),
    t
      ? `iOS ${vstr} exists (${t.state})`
      : `create iOS ${vstr} (${RELEASE_TYPE}) with build ${build}`,
    'POST',
    '/v1/appStoreVersions',
    {
      data: {
        type: 'appStoreVersions',
        attributes: {
          platform: 'IOS',
          versionString: vstr,
          releaseType: RELEASE_TYPE,
        },
        relationships: {
          app: {data: {type: 'apps', id: snap.appId}},
          build: {data: {type: 'builds', id: b.id}},
        },
      },
    },
  );
  step(
    'release-type',
    !t || t.releaseType === RELEASE_TYPE || submitted,
    t
      ? `release type ${RELEASE_TYPE}${
          t.releaseType && t.releaseType !== RELEASE_TYPE
            ? ` (now ${t.releaseType})`
            : ''
        }`
      : `release type ${RELEASE_TYPE}: the create step sets it`,
    'PATCH',
    `/v1/appStoreVersions/${vid}`,
    {
      data: {
        type: 'appStoreVersions',
        id: vid,
        attributes: {releaseType: RELEASE_TYPE},
      },
    },
  );
  step(
    'attach-build',
    !t || t.buildId === b.id || submitted,
    t
      ? `attach build ${build} to iOS ${vstr}`
      : `attach build ${build}: the create step sets it`,
    'PATCH',
    `/v1/appStoreVersions/${vid}/relationships/build`,
    {data: {type: 'builds', id: b.id}},
  );

  const text = whatsNew == null ? '<the text of --whats-new-file>' : whatsNew;
  if (!t) {
    step(
      'whats-new',
      false,
      'set "What\'s New" on each localization that Apple copies to the new version',
      'PATCH',
      '/v1/appStoreVersionLocalizations/<each localization id>',
      {
        data: {
          type: 'appStoreVersionLocalizations',
          id: '<id>',
          attributes: {whatsNew: text},
        },
      },
    );
  } else {
    if (t.localizations.length === 0 && !submitted) {
      return refuse(
        'no-localization',
        `iOS ${vstr} has no localization. Apple needs one before review.`,
      );
    }
    for (const l of t.localizations) {
      step(
        `whats-new:${l.locale}`,
        submitted || (whatsNew != null && l.whatsNew === whatsNew),
        `set "What's New" (${l.locale})`,
        'PATCH',
        `/v1/appStoreVersionLocalizations/${l.id}`,
        {
          data: {
            type: 'appStoreVersionLocalizations',
            id: l.id,
            attributes: {whatsNew: text},
          },
        },
      );
    }
  }

  step(
    'phased-release',
    Boolean(t && t.phased),
    t && t.phased
      ? `phased release exists (${t.phased.state})`
      : `create the phased release of iOS ${vstr} (ACTIVE)`,
    'POST',
    '/v1/appStoreVersionPhasedReleases',
    {
      data: {
        type: 'appStoreVersionPhasedReleases',
        attributes: {phasedReleaseState: 'ACTIVE'},
        relationships: {
          appStoreVersion: {data: {type: 'appStoreVersions', id: vid}},
        },
      },
    },
  );
  step(
    'phased-gate',
    submitted,
    'check: node scripts/asc-phased-release.mjs status --require',
    'GET',
    null,
    null,
    'check',
  );

  const sid = draft ? draft.id : mine ? mine.id : '<new review submission id>';
  step(
    'create-review-submission',
    Boolean(draft || mine),
    draft || mine
      ? `review submission ${sid} exists (${(draft || mine).state})`
      : 'create an iOS review submission',
    'POST',
    '/v1/reviewSubmissions',
    {
      data: {
        type: 'reviewSubmissions',
        attributes: {platform: 'IOS'},
        relationships: {app: {data: {type: 'apps', id: snap.appId}}},
      },
    },
  );
  step(
    'add-review-item',
    Boolean(mine) || submitted,
    `add iOS ${vstr} to the review submission`,
    'POST',
    '/v1/reviewSubmissionItems',
    {
      data: {
        type: 'reviewSubmissionItems',
        relationships: {
          reviewSubmission: {data: {type: 'reviewSubmissions', id: sid}},
          appStoreVersion: {data: {type: 'appStoreVersions', id: vid}},
        },
      },
    },
  );
  step(
    'submit',
    submitted,
    submitted
      ? `iOS ${vstr} is sent to App Review`
      : `submit iOS ${vstr} for review`,
    'PATCH',
    `/v1/reviewSubmissions/${sid}`,
    {data: {type: 'reviewSubmissions', id: sid, attributes: {submitted: true}}},
  );

  return {
    refusal: null,
    target: {
      versionString: vstr,
      versionId: t ? t.id : null,
      buildId: b.id,
      state: t ? t.state : null,
    },
    steps,
  };
}

/** One line for a step, for the printed plan. */
export function stepLine(s) {
  const mark =
    s.status === 'done' ? 'SKIP ' : s.kind === 'check' ? 'CHECK' : 'PLAN ';
  const call = s.kind === 'check' ? '' : `  ${s.method} ${s.path}`;
  return `${mark} ${s.id}${call}  — ${s.what}${
    s.status === 'done' ? ' (done)' : ''
  }`;
}

/**
 * Read, plan and (with `apply`) run the plan, one write at a time.
 *
 *   get(path)               → JSON body; throws on an HTTP error (ascGet).
 *   send(method, path, body)→ JSON body; throws on an HTTP error.
 *   gate()                  → the verdict of runRequire() in
 *                             scripts/lib/asc-phased-gate.mjs: {exitCode, lines}.
 *   log(line)               → prints a line.
 *
 * Returns {exitCode, refusal, plan, done, gate}. `plan` is the first plan (the
 * dry run prints it). `done` lists the step ids that this run wrote. A thrown
 * error goes up: the caller makes it exit 1.
 */
export async function runSubmit({
  get,
  send,
  gate,
  log = () => undefined,
  bundleId,
  build,
  version = null,
  whatsNew = null,
  apply = false,
  maxRounds = 20,
}) {
  const state = {first: null, done: []};
  try {
    return await rounds(state, {
      get,
      send,
      gate,
      log,
      bundleId,
      build,
      version,
      whatsNew,
      apply,
      maxRounds,
    });
  } catch (e) {
    // Keep what the run did: the caller prints the plan and the done writes.
    e.partial = {plan: state.first, done: state.done};
    throw e;
  }
}

async function rounds(
  state,
  {get, send, gate, log, bundleId, build, version, whatsNew, apply, maxRounds},
) {
  const done = state.done;
  let first = null;
  let gateVerdict = null;
  let last = null;
  for (let round = 0; round < maxRounds; round++) {
    const snap = await readSnapshot(get, {bundleId, build, version});
    const plan = planRelease(snap, {build, version, whatsNew});
    if (!first) {
      first = plan;
      state.first = plan;
      for (const s of plan.steps) log(stepLine(s));
    }
    const result = extra => ({plan: first, done, gate: gateVerdict, ...extra});
    if (plan.refusal) {
      return result({exitCode: EXIT.REFUSED, refusal: plan.refusal});
    }
    const todo = plan.steps.filter(s => s.status === 'todo');

    if (!apply) {
      // A dry run runs the check only when no write comes before it: the check
      // reads the state that the writes above it would make.
      if (todo[0] && todo[0].kind === 'check') {
        gateVerdict = await gate();
        const r = gateResult(gateVerdict);
        if (r) return result(r);
      }
      return result({exitCode: EXIT.OK, refusal: null});
    }

    let next = todo[0];
    if (!next) return result({exitCode: EXIT.OK, refusal: null});
    if (next.kind === 'check') {
      gateVerdict = await gate();
      for (const line of gateVerdict.lines) log(`  ${line}`);
      const r = gateResult(gateVerdict);
      if (r) return result(r);
      next = todo[1];
      if (!next) return result({exitCode: EXIT.OK, refusal: null});
    }
    if (/</.test(next.path)) {
      throw new Error(`the step ${next.id} has no id yet (${next.path})`);
    }
    // The same write twice in a row: Apple took it, but the read does not show it.
    if (last === `${next.id} ${next.path}`) {
      throw new Error(
        `the step ${next.id} did not take effect: the read after the write still shows it as todo`,
      );
    }
    last = `${next.id} ${next.path}`;
    log(`WRITE ${next.id}  ${next.method} ${next.path}`);
    await send(next.method, next.path, next.body);
    done.push(next.id);
  }
  throw new Error(`the plan did not finish after ${maxRounds} rounds`);
}

/** The result of a failed check, or null when it passed. */
function gateResult(verdict) {
  if (verdict.exitCode === 0) return null;
  if (verdict.exitCode === 1) {
    return {
      exitCode: EXIT.REFUSED,
      refusal: {
        rule: 'phased-release-required',
        detail: `asc-phased-release.mjs status --require refused: ${verdict.lines.join(
          ' ',
        )}`,
      },
    };
  }
  return {
    exitCode: EXIT.API,
    refusal: null,
    error: `asc-phased-release.mjs status --require did not run: ${verdict.lines.join(
      ' ',
    )}`,
  };
}

/** The one-line JSON summary for --json. */
export function summary(result, {build, apply}) {
  const plan = result.plan;
  return JSON.stringify({
    ok: result.exitCode === EXIT.OK,
    exit: result.exitCode,
    mode: apply ? 'apply' : 'dry-run',
    build: String(build),
    version: plan?.target?.versionString ?? null,
    versionState: plan?.target?.state ?? null,
    refused: result.refusal ? result.refusal.rule : null,
    error: result.error ?? null,
    gate: result.gate ? result.gate.exitCode : null,
    steps: (plan?.steps || []).map(s => ({id: s.id, status: s.status})),
    wrote: result.done || [],
  });
}
