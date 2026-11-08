// @ai
//
// scripts/signals/lib/context.mjs
// -------------------------------
// The context that snapshot.mjs gives to every section (the section interface
// in planning/signals-phase1-design.md). Each client is made on first use, so a
// section that needs no Play token never mints one.
//
// Tests build a context by hand with fakes; nothing here runs at import time.

import {execFile} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {dirname, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {createPosthogClient, posthogConfig} from '../../lib/posthog-client.mjs';
import {createSentryClient, sentryConfig} from '../../lib/sentry-client.mjs';
import {getPlayAccessToken} from '../../lib/google-play-auth.mjs';
import {retryBusy} from '../../lib/posthog-window.mjs';
import {ghApi} from '../../lib/triage-common.mjs';
import {signalsBucket} from './bucket.mjs';
import {addDays, asOfFor, asOfSQL, laDate} from './rules.mjs';

const pexecFile = promisify(execFile);

export const ROOT = resolve(
  dirname(fileURLToPath(import.meta.url)),
  '../../..',
);
export const ROLLOUT_CONFIG = 'docs/operations/active-rollout.json';

/** The secret values that must never reach a log line or the file. */
export const SECRET_ENV = [
  'POSTHOG_PERSONAL_API_TOKEN',
  'SENTRY_READ_TOKEN',
  'GOOGLE_PLAY_SA_JSON',
  'APP_STORE_CONNECT_API_KEY_P8_B64',
  'ASC_REPORTS_KEY_P8_B64',
  'SIGNALS_R2_ACCESS_KEY_ID',
  'SIGNALS_R2_SECRET_ACCESS_KEY',
  'SIGNALS_R2_BUCKET',
  'SIGNALS_R2_ACCOUNT_ID',
  'V1_DB_RO_URL',
  'GH_TOKEN',
  'GITHUB_TOKEN',
];

/** Replace every secret value in a text with ***. Max 300 characters. */
export function scrub(text, env = process.env) {
  let s = String(text ?? '');
  for (const k of SECRET_ENV) {
    const v = env[k];
    if (v && v.length >= 6) s = s.split(v).join('***');
  }
  // A connection string with a password, whatever its source.
  s = s.replace(/(mongodb(?:\+srv)?:\/\/)[^@\s/]+@/gi, '$1***@');
  return s.slice(0, 300);
}

/** Run `node <args>` in the repo root; resolve to the parsed JSON stdout. */
export async function runScriptJson(
  args,
  {env = process.env, timeoutMs = 600_000, run = pexecFile} = {},
) {
  const script = String(args[0] || '')
    .split('/')
    .pop();
  let stdout;
  try {
    ({stdout} = await run(
      process.execPath,
      ['--dns-result-order=ipv4first', ...args],
      {cwd: ROOT, env, timeout: timeoutMs, maxBuffer: 64 * 1024 * 1024},
    ));
  } catch (e) {
    const why = e?.killed
      ? `was stopped after ${Math.round(timeoutMs / 1000)} s`
      : `exited with code ${e?.code ?? 'unknown'}`;
    throw new Error(`${script} ${why}`);
  }
  try {
    return JSON.parse(stdout);
  } catch {
    throw new Error(`${script} printed no valid JSON`);
  }
}

const lazy = make => {
  let v;
  return () => (v === undefined ? (v = make()) : v);
};

/**
 * @param {{date?:string, env?:object, now?:Date}} o
 *   date — the LA date of the run (default: today in LA)
 */
export function makeContext({date, env = process.env, now = new Date()} = {}) {
  const runDate = date || laDate(now);
  const asOf = asOfFor(runDate, now);
  const cfg = JSON.parse(readFileSync(resolve(ROOT, ROLLOUT_CONFIG), 'utf8'));

  const ph = lazy(() => {
    const c = posthogConfig({env});
    if (!c.token || !c.project) return null;
    return createPosthogClient({...c, timeoutMs: 180_000});
  });
  const sentryFn = lazy(() => {
    const c = sentryConfig({env});
    return c.token ? {...c, call: createSentryClient(c)} : null;
  });
  let playToken = null;

  return {
    date: runDate,
    dataThrough: addDays(runDate, -1),
    now,
    /** The ingestion cut-off (lib/rules.mjs). Put ctx.asOfSQL in EVERY events query. */
    asOf,
    asOfSQL: asOfSQL(asOf),
    env,
    cfg,
    root: ROOT,

    /** HogQL with one retry when PostHog is busy. Throws without a key. */
    hogql(query, opts) {
      const c = ph();
      if (!c)
        throw new Error(
          'PostHog key missing (POSTHOG_PERSONAL_API_TOKEN, POSTHOG_PROJECT_ID)',
        );
      return retryBusy(() => c.hogql(query, opts));
    },
    hasPosthog: () => !!ph(),

    /** Sentry: {org, project, host, call(path)}; null without a key. */
    sentry: () => sentryFn(),

    /**
     * A Play Reporting API token (read-only scope), minted once. The error
     * message is replaced: a JSON parse error of a broken key quotes the first
     * characters of the key, which scrub() cannot recognise.
     */
    async playToken() {
      if (!playToken) {
        try {
          playToken = await getPlayAccessToken({scope: 'reporting', env});
        } catch (e) {
          throw new Error(
            `Play auth failed (${e?.name || 'Error'}${e?.code ? ` ${e.code}` : ''})`,
          );
        }
      }
      return playToken;
    },

    /** GitHub REST through `gh api` (scripts/lib/triage-common.mjs). */
    gh: (path, o) => ghApi(path, o),

    /** The signals bucket; null when a SIGNALS_R2_* key is missing. */
    bucket: lazy(() => signalsBucket(env)),

    /**
     * Run a repo script and parse its JSON stdout. A failure throws a fixed
     * text: the execFile error holds the command line (a home path) and the
     * child's stderr (API error bodies), which must not reach the file (test
     * plan T-ISO-07).
     */
    async runScript(args, {timeoutMs = 600_000} = {}) {
      return runScriptJson(args, {env, timeoutMs});
    },
  };
}
