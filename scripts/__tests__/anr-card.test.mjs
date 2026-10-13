#!/usr/bin/env node
// @ai
//
// scripts/__tests__/anr-card.test.mjs
// -----------------------------------
// Pure-function tests for scripts/lib/anr-card.mjs.
//
// Run:  node --test scripts/__tests__/anr-card.test.mjs

import {describe, it, after, before} from 'node:test';
import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {mkdtempSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {
  PLAY_BAD_BAR,
  buildOfRelease,
  compareVersions,
  fetchPlayAnr,
  latestV2Hang,
  markObserved,
  pooledRate,
  renderAnrCard,
  v2VersionCodes,
} from '../lib/anr-card.mjs';

describe('v2VersionCodes', () => {
  it('drops the v1 Flutter codes 35 and 1255', () => {
    assert.deepEqual(
      v2VersionCodes(['35', '1255', '1717', '1712']),
      [1712, 1717],
    );
  });
  it('dedupes and ignores non-numbers', () => {
    assert.deepEqual(v2VersionCodes(['1717', 1717, undefined, 'x']), [1717]);
  });
});

describe('compareVersions', () => {
  it('orders numerically, not as strings', () => {
    assert.ok(compareVersions('3.10.0', '3.2.1') > 0);
    assert.equal(compareVersions('3.1', '3.1.0'), 0);
    assert.ok(compareVersions('3.0.1', '3.1.0') < 0);
  });
});

describe('buildOfRelease', () => {
  it('reads the build suffix', () => {
    assert.equal(buildOfRelease('com.qariah.app@3.2.0+1717'), '1717');
    assert.equal(buildOfRelease('com.qariah.app@3.2.0'), undefined);
  });
});

describe('pooledRate', () => {
  const day = (hit, active, observed = true) => ({hit, active, observed});

  it('weights by user-days, not by averaging daily rates', () => {
    // 1/10 and 0/90: mean of rates is 5%, pooled is 1%.
    assert.equal(pooledRate([day(1, 10), day(0, 90)], 2), 0.01);
  });
  it('uses only the last `len` days', () => {
    assert.equal(pooledRate([day(50, 50), day(1, 100)], 1), 0.01);
  });
  it('leaves unobserved days out of both sides', () => {
    assert.equal(pooledRate([day(0, 500, false), day(2, 100)], 2), 0.02);
  });
  it('returns null when fewer than half the days were observed', () => {
    const days = [day(1, 100), day(0, 5, false), day(0, 5, false)];
    assert.equal(pooledRate(days, 3), null);
  });
  it('returns null with no active users', () => {
    assert.equal(pooledRate([day(0, 0)], 1), null);
  });
});

describe('markObserved', () => {
  it('flags the 2026-08-26 quota-blackout days, keeps normal low days', () => {
    const totals = {
      '08-24': 60,
      '08-25': 30,
      '08-26': 3,
      '08-27': 4,
      '08-28': 8,
      '08-31': 11,
      '09-01': 70,
      '09-02': 70,
      '09-03': 72,
      '09-04': 59,
      '09-05': 60,
    };
    const o = markObserved(totals);
    assert.equal(o['08-25'], true);
    assert.equal(o['08-26'], false);
    assert.equal(o['08-28'], false);
    assert.equal(o['08-31'], false);
    assert.equal(o['09-01'], true);
  });
  it('treats an empty input as no days', () => {
    assert.deepEqual(markObserved({}), {});
  });
});

describe('latestV2Hang', () => {
  const ds = (percentile, device, points) => ({
    filterCriteria: {percentile, device},
    points,
  });
  const body = datasets => ({
    productData: [
      {metricCategories: [{identifier: 'HANG', metrics: [{datasets}]}]},
    ],
  });

  it('ignores v1 versions and reports the newest v2 version', () => {
    const r = latestV2Hang(
      body([
        ds('percentile.fifty', 'all_iphones', [
          {version: '3.0.1', value: 0},
          {version: '3.2.0', value: 0.1},
          {version: '3.2.1', value: 0.2},
        ]),
        ds('percentile.ninety', 'all_iphones', [
          {version: '3.2.1', value: 2.5},
        ]),
        ds('percentile.ninety', 'iPhone12,1', [{version: '3.2.1', value: 9}]),
      ]),
    );
    assert.deepEqual(r, {version: '3.2.1', p50: 0.2, p90: 2.5});
  });
  it('says so when only v1 has data', () => {
    const r = latestV2Hang(
      body([
        ds('percentile.fifty', 'all_iphones', [{version: '3.0.1', value: 0}]),
      ]),
    );
    assert.deepEqual(r, {none: true, newestAny: '3.0.1'});
  });
});

describe('renderAnrCard', () => {
  const sentry = {
    date: '2026-09-15',
    observed28: 22,
    android: {day: 0.016, d7: 0.0127, d28: null, active: 188},
    hangs: {day: 0.0041, d7: 0.0011, d28: null, active: 242},
    killed: {day: 0, d7: 0.0011, d28: null, active: 242},
  };
  const play = {
    date: '2026-09-14',
    day: 0.0428,
    d7: 0.0217,
    d28: 0.0214,
    users: '200',
    series: [
      {date: '2026-09-13', rate: 0.0179},
      {date: '2026-09-14', rate: 0.0428},
    ],
  };
  const text = m => renderAnrCard(m).join('\n');

  it('prints one section for each source', () => {
    const t = text({play, sentry, appStore: {none: true}});
    assert.match(t, /^⚠️ ANRs Android · Play$/m);
    assert.match(t, /^⚠️ ANRs iOS · App Store hangs$/m);
    assert.match(t, /^⚠️ ANRs Sentry$/m);
  });
  it('renders all three windows and the bad-bar verdict', () => {
    const t = text({play, sentry, appStore: {none: true}});
    assert.match(t, /seen {12}4\.28 {3}2\.17 {3}2\.14/);
    assert.match(t, /bad bar 0\.47 · ⛔ 7d is 4\.6× over/);
    assert.match(t, /last 7 days 1\.8 4\.3/);
    assert.match(t, /Android {9}1\.60 {3}1\.27 {6}—/);
    assert.match(t, /Sentry saw 22 of 28 days/);
    assert.match(t, /users\/day: Android 188 · iOS 242/);
    assert.match(t, /v2: no data yet/);
  });
  it('prints unavailable and errors, never a zero', () => {
    const t = text({play: null, sentry: {error: 'Sentry 401'}, appStore: null});
    assert.match(t, /Play\n {2}unavailable/);
    assert.match(t, /error: Sentry 401/);
    assert.doesNotMatch(t, /last 7 days/);
    assert.doesNotMatch(t, /0\.00/);
  });
  it('marks a 7d rate under the bar as under', () => {
    const t = text({
      play: {...play, d7: PLAY_BAD_BAR / 2},
      sentry: null,
      appStore: {version: '3.2.1', p50: 0.1, p90: 1},
    });
    assert.match(t, /✅ 7d under/);
    assert.match(t, /3\.2\.1: 1 s\/h p90/);
  });
  it('keeps every line phone-narrow', () => {
    const t = text({
      play,
      sentry,
      appStore: {version: '3.2.1', p50: 0.12, p90: 2.25},
    });
    for (const line of t.split('\n')) assert.ok([...line].length <= 44, line);
  });
});

describe('fetchPlayAnr (Google token step)', () => {
  // The token comes from scripts/lib/google-play-auth.mjs (TECH_DEBT #234).
  // Both Google calls go to a stub fetch; the key is a throwaway RSA key.
  let dir;
  let saFile;
  const realFetch = globalThis.fetch;
  before(() => {
    dir = mkdtempSync(join(process.env.TMPDIR || tmpdir(), 'anr-card-test-'));
    const {privateKey} = generateKeyPairSync('rsa', {
      modulusLength: 2048,
      privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
      publicKeyEncoding: {type: 'spki', format: 'pem'},
    });
    saFile = join(dir, 'sa.json');
    writeFileSync(
      saFile,
      JSON.stringify({
        client_email: 'bot@example.com',
        private_key: privateKey,
      }),
    );
  });
  after(() => {
    globalThis.fetch = realFetch;
    rmSync(dir, {recursive: true, force: true});
  });

  it('returns null, and calls no API, when no service-account file exists', async () => {
    let calls = 0;
    globalThis.fetch = async () => {
      calls++;
      throw new Error('must not be called');
    };
    assert.equal(await fetchPlayAnr({saPath: join(dir, 'absent.json')}), null);
    assert.equal(calls, 0);
  });

  it('reports a plain error, with no secret, when Google refuses the token', async () => {
    globalThis.fetch = async () =>
      new Response(JSON.stringify({error: 'invalid_grant'}), {status: 400});
    assert.deepEqual(await fetchPlayAnr({saPath: saFile}), {
      error: 'Play token mint failed',
    });
  });

  it('mints a reporting-scope token and sends it to the ANR query', async () => {
    const seen = [];
    globalThis.fetch = async (url, init) => {
      seen.push({url: String(url), init});
      if (String(url).includes('oauth2.googleapis.com'))
        return new Response(JSON.stringify({access_token: 'tok-anr'}), {
          status: 200,
        });
      // No rows: the card gets {error: 'no v2 versionCode in Play data'}.
      return new Response(JSON.stringify({rows: []}), {status: 200});
    };
    const out = await fetchPlayAnr({saPath: saFile, pkg: 'com.example.app'});
    assert.deepEqual(out, {error: 'no v2 versionCode in Play data'});

    const claim = JSON.parse(
      Buffer.from(
        new URLSearchParams(String(seen[0].init.body))
          .get('assertion')
          .split('.')[1],
        'base64url',
      ).toString('utf8'),
    );
    assert.equal(
      claim.scope,
      'https://www.googleapis.com/auth/playdeveloperreporting',
    );
    assert.match(
      seen[1].url,
      /apps\/com\.example\.app\/anrRateMetricSet:query$/,
    );
    assert.equal(seen[1].init.headers.Authorization, 'Bearer tok-anr');
  });
});
