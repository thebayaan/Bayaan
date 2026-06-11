#!/usr/bin/env node
// @ai
//
// scripts/appstore-reviews-triage.mjs
// -----------------------------------
// App Store customer-reviews → GitHub issue triage for Qariah v2 (iOS).
//
// Pulls the most recent App Store customer reviews via the App Store Connect
// API and files a deduplicated GitHub issue for each one that reads like a USER
// ISSUE — a low-star review with text, or any review with an explicit feature
// ask. Pure praise (4–5★ with no ask) is ignored. File-only: root-causing is
// the local /loop's job, not this bot's.
//
// Auth: the same ASC API key the release pipeline uses (see lib/asc-client.mjs).
//
// Run:
//   set -a && source .env.local && set +a   # ASC key id/issuer (+ local .p8)
//   node scripts/appstore-reviews-triage.mjs --dry-run     # preview, files nothing
//   node scripts/appstore-reviews-triage.mjs               # file issues
//
// Flags: --dry-run, --max=15 (cap per run), --help
// Env:   ASC_APP_ID (default 1594917787 = com.qariah.app, the released app)

import {ascJwt, ascGet} from './lib/asc-client.mjs';
import {
  existingMarkers,
  fileIssues,
  emitOutput,
  parseArgs,
  ghTitle,
  firstWords,
  looksLikeFeatureRequest,
  severityForRating,
} from './lib/triage-common.mjs';

const args = parseArgs(process.argv);
if (args.help) {
  console.log(
    'Usage: node scripts/appstore-reviews-triage.mjs [--dry-run] [--max=15]',
  );
  process.exit(0);
}

const APP_ID = process.env.ASC_APP_ID || '1594917787';
const MARKER = 'appstore-review-id:';
const LABEL = 'app-store';
const REVIEWS_URL = `https://appstoreconnect.apple.com/apps/${APP_ID}/distribution/reviews`;

// Legacy-v1 guard. The public App Store build of com.qariah.app is still
// Qariah v1 (Flutter); v2 (the codebase in THIS repo) has only ever shipped to
// TestFlight, with 4.0.0 pending public release. So every App Store *review*
// today is a review of v1 — filing them as v2 issues manufactures phantom bugs
// (#118/#121/#124/#126/#127 were all 2025-era v1 reviews mis-filed against v2).
// Skip anything created before v2's public App Store launch. The customerReviews
// API carries no app-version field, so a createdDate cutoff is the only lever.
// Mirrors the Play-vitals lane's versionCode<500 legacy filter.
//
// Default sentinel ('2099-01-01') PAUSES the lane until v2 is public — set
// V2_APPSTORE_LAUNCH_DATE (ISO date) to 4.0.0's App Store release date to
// resume. Reviews before that date stay v1-attributed forever.
const V2_APPSTORE_LAUNCH_DATE =
  process.env.V2_APPSTORE_LAUNCH_DATE || '2099-01-01';

function classify(rating, title, body) {
  const text = `${title || ''} ${body || ''}`.trim();
  const hasText = text.length > 0;
  const feature = looksLikeFeatureRequest(text);
  // File rule: any low-star (≤3) review with text, OR any rating with an
  // explicit feature ask. 4–5★ pure praise is skipped.
  const file = hasText && (rating <= 3 || feature);
  return {file, feature, severity: severityForRating(rating)};
}

function fmtBody({
  id,
  rating,
  title,
  body,
  nickname,
  territory,
  created,
  severity,
  feature,
}) {
  return `**App Store customer review** — auto-filed by \`appstore-reviews-triage\`.

- **Rating:** ${'★'.repeat(rating)}${'☆'.repeat(5 - rating)} (${rating}/5)
- **Territory:** ${territory || 'unknown'}
- **Reviewer:** ${nickname || 'anonymous'}
- **Date:** ${created || 'unknown'}
- **Type:** ${
    feature ? 'feature request' : 'problem report'
  }  ·  **Severity:** ${severity}

> ${title ? `**${title}**\n> \n> ` : ''}${(body || '(no text)').replace(
    /\n/g,
    '\n> ',
  )}

### Triage
- [ ] Confirm whether this is a real bug, a UX gap, or a feature ask
- [ ] Reproduce on a release build / link any matching Sentry or TestFlight signal
- [ ] Reply in App Store Connect if a response helps the user
- [ ] Fix (or convert to a tracked enhancement), then resolve

[Open in App Store Connect → Ratings & Reviews](${REVIEWS_URL})

<!-- ${MARKER}${id} -->`;
}

async function main() {
  console.log(
    `▶ appstore-reviews  app=${APP_ID} max=${args.max}${
      args.dryRun ? '  (DRY RUN)' : ''
    }`,
  );
  const jwt = ascJwt();

  // Most-recent reviews (one page of 100 is ample for a twice-daily cadence).
  const resp = await ascGet(
    `/v1/apps/${APP_ID}/customerReviews?limit=100&sort=-createdDate` +
      `&fields[customerReviews]=rating,title,body,reviewerNickname,createdDate,territory`,
    jwt,
  );
  const reviews = resp.data || [];
  console.log(`  fetched: ${reviews.length} recent review(s)`);

  const cutoff = Date.parse(V2_APPSTORE_LAUNCH_DATE);
  if (V2_APPSTORE_LAUNCH_DATE === '2099-01-01') {
    console.log(
      '  ⚠ lane PAUSED — v2 is not yet public on the App Store, so every App Store review is legacy v1.\n' +
        '    Set V2_APPSTORE_LAUNCH_DATE to 4.0.0’s release date to resume filing.',
    );
  } else {
    console.log(
      `  v1/v2 cutoff: skipping reviews before ${V2_APPSTORE_LAUNCH_DATE}`,
    );
  }

  const already = existingMarkers(LABEL, MARKER, {dryRun: args.dryRun});
  console.log(`  already filed: ${already.size}`);

  const candidates = [];
  let skippedV1 = 0;
  for (const r of reviews) {
    const a = r.attributes || {};
    // Legacy-v1 date guard — drop reviews of the pre-v2 public App Store app.
    const created = Date.parse(a.createdDate || '');
    if (
      Number.isFinite(cutoff) &&
      Number.isFinite(created) &&
      created < cutoff
    ) {
      skippedV1++;
      continue;
    }
    const rating = Number(a.rating) || 0;
    const c = classify(rating, a.title, a.body);
    if (!c.file) continue;
    if (already.has(r.id)) continue;
    candidates.push({
      id: r.id,
      rating,
      title: a.title,
      body: a.body,
      nickname: a.reviewerNickname,
      territory: a.territory,
      created: a.createdDate,
      ...c,
    });
  }
  // Worst ratings first.
  candidates.sort((x, y) => x.rating - y.rating);
  const fresh = candidates.length;
  const toFile = candidates.slice(0, args.max);
  const deferred = fresh - toFile.length;
  console.log(
    `  new user-issue reviews: ${fresh}${
      deferred > 0 ? ` (capping at ${args.max}, +${deferred} next run)` : ''
    }${skippedV1 > 0 ? `  ·  skipped ${skippedV1} legacy-v1 review(s)` : ''}`,
  );

  const items = toFile.map(c => ({
    id: c.id,
    title: ghTitle(
      `[App Store ★${c.rating}] ${c.title || firstWords(c.body)}${
        c.territory ? ` (${c.territory})` : ''
      }`,
    ),
    labels: [
      'app-store',
      'user-review',
      c.feature ? 'enhancement' : 'bug',
      `severity:${c.severity}`,
      'ios',
    ],
    body: fmtBody(c),
  }));

  const filed = fileIssues(items, {dryRun: args.dryRun});
  console.log(
    `\n▶ done — ${reviews.length} fetched, ${fresh} new, ${
      args.dryRun ? 'would file' : 'filed'
    } ${filed}${deferred > 0 ? ` (+${deferred} deferred)` : ''}.`,
  );
  emitOutput({filed, fresh, deferred, dryRun: args.dryRun});
}

main().catch(e => {
  console.error(`✖ ${e.message}`);
  process.exit(1);
});
