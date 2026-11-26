#!/usr/bin/env node
// @ai
//
// scripts/asc-submit-release.mjs — send a TestFlight build to App Review as a
// new App Store version, with a phased release (Graph v2 W4, decision D5 A).
// ---------------------------------------------------------------------------
// Each week the last clean public beta starts the 7-day production ramp. The
// public beta is already a build on the production app record, so production on
// iOS needs no new archive. It needs a new App Store version that uses the build.
//
//   node scripts/asc-submit-release.mjs --build=<n> [--version=<x.y.z>]
//        [--whats-new-file=<path>] [--apply] [--json]
//
// With no --apply the script is a DRY RUN: it reads App Store Connect, prints
// each API call that it would make, and changes nothing.
//
// The plan, in order (scripts/lib/asc-submit-release.mjs):
//   1. Find build <n> (CFBundleVersion). It must be VALID and not expired. The
//      marketing version comes from the build; --version must match it.
//   2. Find or create the App Store version (IOS, release type AFTER_APPROVAL).
//      Refuse when another version waits for review or release, or when the
//      version is not higher than the live version.
//   3. Attach the build. 4. Set "What's New" on each localization.
//   5. Create the phased release (ACTIVE) when the version has none.
//   6. Run the check of `asc-phased-release.mjs status --require`.
//   7. Create the review submission, add the version, and submit it.
// Each write is skipped when it is done, so a second run after a failure is safe.
//
// Key settings: as testflight-public-beta.mjs (scripts/lib/asc-client.mjs,
// ascKeySettings). The script finds `.env.local` itself.
//
// The publish guard admits --apply only in a Promoter run that holds a started
// production promotion (docs/operations/graph-v2/W4-asc-submit.md).
//
// Exit 0 = done (or a clean dry run), 1 = API error, 2 = usage error,
// 3 = refused by a rule (the script prints the rule).

import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {IOS_BUNDLE_ID} from './lib/app-ids.mjs';
import {ascGet, ascJwtFromSettings, ascKeySettings} from './lib/asc-client.mjs';
import {errorText, runRequire} from './lib/asc-phased-gate.mjs';
import {
  EXIT,
  USAGE,
  parseCli,
  runSubmit,
  summary,
  whatsNewError,
} from './lib/asc-submit-release.mjs';

const API = 'https://api.appstoreconnect.apple.com';

/** A write. Returns the JSON body; throws with `status` on an HTTP error. */
async function ascSend(method, path, body, jwt) {
  const r = await fetch(`${API}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${jwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
  });
  const text = await r.text();
  let json = {};
  try {
    json = text ? JSON.parse(text) : {};
  } catch {
    json = {};
  }
  if (!r.ok) {
    const e0 = json.errors?.[0];
    const msg = e0
      ? `${e0.title || ''} ${e0.detail || ''}`.trim()
      : `HTTP ${r.status}`;
    const err = new Error(
      `ASC ${r.status} on ${method} ${path}: ${msg.slice(0, 300)}`,
    );
    err.status = r.status;
    throw err;
  }
  return json;
}

async function main() {
  const cli = parseCli(process.argv.slice(2));
  if (cli.help) {
    console.log(USAGE);
    return EXIT.OK;
  }
  if (cli.error) {
    console.error(cli.error);
    return EXIT.USAGE;
  }
  let whatsNew = null;
  if (cli.whatsNewFile) {
    try {
      whatsNew = readFileSync(cli.whatsNewFile, 'utf8').trim();
    } catch (e) {
      console.error(`${USAGE}\ncannot read --whats-new-file: ${errorText(e)}`);
      return EXIT.USAGE;
    }
    const bad = whatsNewError(whatsNew);
    if (bad) {
      console.error(`${USAGE}\n${bad}`);
      return EXIT.USAGE;
    }
  }

  const finish = result => {
    if (result.refusal) {
      console.error(
        `REFUSED (${result.refusal.rule}): ${result.refusal.detail}`,
      );
    } else if (result.error) {
      console.error(`ERROR: ${result.error}`);
    } else if (cli.apply) {
      console.log(
        `DONE: wrote ${result.done.length} step(s): ${
          result.done.join(', ') || 'none'
        }`,
      );
    } else {
      console.log(
        'DRY RUN: nothing changed. Add --apply --whats-new-file=<path> to run the plan.',
      );
    }
    if (cli.json) console.log(summary(result, cli));
    return result.exitCode;
  };

  let jwt;
  try {
    jwt = ascJwtFromSettings(ascKeySettings());
  } catch (e) {
    return finish({
      exitCode: EXIT.API,
      error: errorText(e),
      plan: null,
      done: [],
    });
  }
  const get = path => ascGet(path, jwt);
  // runRequire() reads paths under /v1/ and wants {status, body}, never a throw on HTTP.
  const rawGet = async p => {
    const r = await fetch(`${API}/v1/${p}`, {
      headers: {Authorization: `Bearer ${jwt}`},
    });
    const t = await r.text();
    return {status: r.status, body: t ? JSON.parse(t) : null};
  };

  console.log(
    `${cli.apply ? 'APPLY' : 'DRY RUN'}: build ${
      cli.build
    } of ${IOS_BUNDLE_ID}` + `${cli.version ? `, version ${cli.version}` : ''}`,
  );
  let result;
  try {
    result = await runSubmit({
      get,
      send: (method, path, body) => ascSend(method, path, body, jwt),
      gate: async () => {
        const appId = (
          await get(
            `/v1/apps?filter[bundleId]=${encodeURIComponent(
              IOS_BUNDLE_ID,
            )}&fields[apps]=bundleId&limit=20`,
          )
        ).data?.find(a => a.attributes?.bundleId === IOS_BUNDLE_ID)?.id;
        return runRequire(rawGet, {appId});
      },
      log: line => console.log(line),
      bundleId: IOS_BUNDLE_ID,
      build: cli.build,
      version: cli.version,
      whatsNew,
      apply: cli.apply,
    });
  } catch (e) {
    result = {
      exitCode: EXIT.API,
      error: errorText(e),
      plan: e?.partial?.plan ?? null,
      done: e?.partial?.done ?? [],
    };
  }
  return finish(result);
}

if (import.meta.url === pathToFileURL(process.argv[1] || '').href) {
  main().then(
    code => process.exit(code),
    e => {
      console.error(`ERROR: ${errorText(e)}`);
      process.exit(EXIT.API);
    },
  );
}
