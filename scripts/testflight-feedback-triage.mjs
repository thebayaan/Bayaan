#!/usr/bin/env node
// @ai
//
// scripts/testflight-feedback-triage.mjs
// --------------------------------------
// TestFlight tester feedback → GitHub issue triage for Qariah v2 (iOS).
//
// Pulls beta-tester feedback (screenshot submissions + crash submissions) via
// the App Store Connect API and files a deduplicated GitHub issue for each.
// Unlike reviews, EVERY submission is filed: a tester explicitly chose to send
// it, so it is all signal and low-volume. File-only — the local /loop triages.
//
// Covers BOTH app records that ship TestFlight builds:
//   1594917787  com.qariah.app       (public-beta + prod TestFlight)
//   6770301971  com.qariah.app.beta  (internal beta)
//
// Auth: the same ASC API key the release pipeline uses (see lib/asc-client.mjs).
//
// Run:
//   set -a && source .env.local && set +a
//   node scripts/testflight-feedback-triage.mjs --dry-run
//   node scripts/testflight-feedback-triage.mjs
//
// Flags: --dry-run, --max=20, --help
// Env:   ASC_TF_APP_IDS (default "1594917787,6770301971")

import {ascJwt, ascGet} from './lib/asc-client.mjs';
import {
  existingMarkers,
  fileIssues,
  emitOutput,
  parseArgs,
  ghTitle,
  firstWords,
} from './lib/triage-common.mjs';

const args = parseArgs(process.argv);
if (args.help) {
  console.log(
    'Usage: node scripts/testflight-feedback-triage.mjs [--dry-run] [--max=20]',
  );
  process.exit(0);
}

const APP_IDS = (process.env.ASC_TF_APP_IDS || '1594917787,6770301971')
  .split(',')
  .map(s => s.trim())
  .filter(Boolean);
const MARKER = 'testflight-feedback-id:';
const LABEL = 'testflight';

// Resolve a related build version / tester name from the JSON:API `included` set.
function relName(included, rel) {
  const ref = rel?.data;
  if (!ref) return null;
  const inc = included.find(i => i.type === ref.type && i.id === ref.id);
  if (!inc) return null;
  if (ref.type === 'builds') return inc.attributes?.version || null;
  if (ref.type === 'betaTesters') {
    return (
      [inc.attributes?.firstName, inc.attributes?.lastName]
        .filter(Boolean)
        .join(' ') || null
    );
  }
  return null;
}

function fmtBody({
  kind,
  appId,
  comment,
  device,
  os,
  locale,
  uptime,
  build,
  tester,
  created,
  screenshots,
  id,
}) {
  const tfUrl = `https://appstoreconnect.apple.com/apps/${appId}/testflight/feedback`;
  const shots = (screenshots || []).length
    ? '\n' +
      screenshots
        .map(
          (u, i) =>
            `- [Screenshot ${
              i + 1
            }](${u})  _(Apple link — expires; canonical copy is in App Store Connect)_`,
        )
        .join('\n')
    : '';
  return `**TestFlight ${kind} submission** — auto-filed by \`testflight-feedback-triage\`.

- **App record:** ${appId}
- **Build:** ${build || 'unknown'}
- **Device:** ${device || 'unknown'} · **iOS:** ${os || 'unknown'}${
    locale ? ` · ${locale}` : ''
  }
- **Tester:** ${tester || 'anonymous'}
- **Submitted:** ${created || 'unknown'}${
    uptime != null ? ` · app uptime ${Math.round(uptime / 1000)}s` : ''
  }

> ${(comment || '(no comment)').replace(/\n/g, '\n> ')}
${shots}

### Triage
- [ ] Reproduce on a release build / link any matching Sentry crash for the same build
- [ ] ${
    kind === 'crash'
      ? 'Symbolicate + identify the failing frame'
      : 'Confirm the issue shown in the screenshot'
  }
- [ ] Fix, then resolve and (optionally) reply to the tester

[Open in App Store Connect → TestFlight Feedback](${tfUrl})

<!-- ${MARKER}${id} -->`;
}

async function fetchKind(appId, kind, jwt) {
  // kind: 'screenshot' | 'crash'
  const path =
    kind === 'screenshot'
      ? `/v1/apps/${appId}/betaFeedbackScreenshotSubmissions?limit=50&sort=-createdDate&include=build,tester` +
        `&fields[betaFeedbackScreenshotSubmissions]=comment,createdDate,deviceModel,osVersion,locale,appUptimeInMilliseconds,screenshots,build,tester` +
        `&fields[builds]=version&fields[betaTesters]=firstName,lastName`
      : `/v1/apps/${appId}/betaFeedbackCrashSubmissions?limit=50&sort=-createdDate&include=build,tester` +
        `&fields[betaFeedbackCrashSubmissions]=comment,createdDate,deviceModel,osVersion,locale,appUptimeInMilliseconds,build,tester` +
        `&fields[builds]=version&fields[betaTesters]=firstName,lastName`;
  const resp = await ascGet(path, jwt);
  const included = resp.included || [];
  return (resp.data || []).map(d => {
    const a = d.attributes || {};
    const shots = Array.isArray(a.screenshots)
      ? a.screenshots.map(s => s.url).filter(Boolean)
      : [];
    return {
      id: d.id,
      kind,
      appId,
      comment: a.comment,
      device: a.deviceModel,
      os: a.osVersion,
      locale: a.locale,
      uptime: a.appUptimeInMilliseconds,
      created: a.createdDate,
      screenshots: shots,
      build: relName(included, d.relationships?.build),
      tester: relName(included, d.relationships?.tester),
    };
  });
}

async function main() {
  console.log(
    `▶ testflight-feedback  apps=[${APP_IDS.join(',')}] max=${args.max}${
      args.dryRun ? '  (DRY RUN)' : ''
    }`,
  );
  const jwt = ascJwt();

  let all = [];
  for (const appId of APP_IDS) {
    for (const kind of ['crash', 'screenshot']) {
      try {
        const rows = await fetchKind(appId, kind, jwt);
        console.log(`  app ${appId} ${kind}: ${rows.length}`);
        all = all.concat(rows);
      } catch (e) {
        console.warn(`  ⚠ app ${appId} ${kind}: ${e.message}`);
      }
    }
  }

  const already = existingMarkers(LABEL, MARKER, {dryRun: args.dryRun});
  console.log(`  already filed: ${already.size}`);

  // crash submissions first (higher severity), then newest.
  const fresh = all
    .filter(r => !already.has(r.id))
    .sort(
      (a, b) =>
        (b.kind === 'crash') - (a.kind === 'crash') ||
        String(b.created).localeCompare(String(a.created)),
    );
  const toFile = fresh.slice(0, args.max);
  const deferred = fresh.length - toFile.length;
  console.log(
    `  new submissions: ${fresh.length}${
      deferred > 0 ? ` (capping at ${args.max}, +${deferred} next run)` : ''
    }`,
  );

  const items = toFile.map(r => ({
    id: r.id,
    title: ghTitle(
      `[TestFlight ${r.kind}] ${
        r.comment
          ? firstWords(r.comment)
          : r.kind === 'crash'
          ? 'Crash submission'
          : 'Screenshot feedback'
      } — ${r.device || 'device'} ${r.os || ''}`,
    ),
    labels: [
      'testflight',
      r.kind === 'crash' ? 'crash' : 'feedback',
      r.kind === 'crash' ? 'bug' : 'feedback',
      r.kind === 'crash' ? 'severity:high' : 'severity:medium',
      'ios',
    ].filter((v, i, a2) => a2.indexOf(v) === i),
    body: fmtBody(r),
  }));

  const filed = fileIssues(items, {dryRun: args.dryRun});
  console.log(
    `\n▶ done — ${all.length} fetched, ${fresh.length} new, ${
      args.dryRun ? 'would file' : 'filed'
    } ${filed}${deferred > 0 ? ` (+${deferred} deferred)` : ''}.`,
  );
  emitOutput({filed, fresh: fresh.length, deferred, dryRun: args.dryRun});
}

main().catch(e => {
  console.error(`✖ ${e.message}`);
  process.exit(1);
});
