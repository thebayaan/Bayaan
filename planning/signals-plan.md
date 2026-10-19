# Signals plan — engagement page, daily brief, review replies

**Status:** APPROVED by the owner on 2026-10-18 (D1–D10). Phase 0 started on 2026-10-18.
**Readable version:** the plan page (artifact `GrCnfNknmdSYuVEotUBKiv`, v2) and the engagement mockup
(artifact `98RsfMNighhr7opPkpwXTY`, v0.3). This file is the copy that sprint kickoffs read.

## Goal

1. Make the engagement mockup a real page in the ops console.
2. Compute every number once a day, in one deterministic job, so the page and the daily brief cannot disagree.
3. Send the owner a daily brief by email, and let the owner act by replying to it.
4. Stop posting the Daily card to GitHub once the brief works.
5. Post approved review replies without the Mac.

## Decisions (owner, 2026-10-18)

| Id | Decision |
|---|---|
| D1 | Compute in GitHub Actions. Store, serve and email in Cloudflare. The cloud routine keeps triage and reply drafts only. |
| D2 | Stop posting the Daily card to GitHub after one week where the brief and the card both run. |
| D3 | The brief goes to the owner's two addresses and to the operations and info addresses. The list is the `BRIEF_RECIPIENTS` secret, not this file. Send at about 13:20 PT, after the routine. |
| D4 | Accept email replies only from the owner's two addresses (the `REPLY_SENDERS` secret). |
| D5 | The Engagement page is for three addresses only (the owner's work address and the operations and info addresses; the `ENGAGEMENT_VIEWERS` Pages variable). Hide the nav link and the route from everyone else; the API also refuses them. |
| D6 | No geography on the page until the privacy policy mentions location and IP (Q3). |
| D7 | The owner approves every review reply. Reply to praise too, in the review's language. No automatic posting. |
| D8 | The owner sets the brief's focus card by reply ("focus …", "focus off"). The routine may suggest one. |
| D9 | The owner creates each key when its phase starts. No Admin key goes into GitHub. |
| D10 | Start Phase 0 now. |

## Architecture

- **Snapshot job** (GitHub Action, daily 19:30 UTC): runs the existing scripts with `--json` plus new modules, applies lab exclusion and small-cell suppression (under 5 installs = `"<5"`), and writes one dated file and `latest` to the private **signals bucket**. The bucket is not `qariah-backups`: a write key there could overwrite the audit log. Its name lives in the `SIGNALS_R2_BUCKET` secret, never in docs.
- **Cloud routine** (20:07 UTC): triage, investigation and reply drafts on GitHub issues, as today. After Phase 4 it stops posting the card.
- **Brief job** (GitHub Action, after the routine): renders the summary card and the focus card from the snapshot and the GitHub state (reply drafts, held items, `owner-actions.json`), and emails them.
- **Engagement page** (ops console): reads the snapshot files through a read-only binding.
- **Email replies** (Cloudflare Worker): turns an allowed reply into an `owner-reply:` comment on the existing issue.
- **Reply posting** (GitHub Action): runs `review-reply.mjs post` on an owner reply "post replies …".

### Why GitHub Actions computes

The numbers come from about 20 Node scripts. Actions runs them unchanged, so each definition stays in one place. A Cloudflare Worker has no file system and limits CPU time per run, so it would need a port and a second copy of every definition. The cloud routine is an AI run and may vary; the Mac stops when it sleeps (owner rule, 2026-09-27).

## The daily brief

- **Summary card (every day):** the state (OK, WATCH or ACT, from fixed rules), "needs you" with the exact reply for each item, the rollout, v2 installs and v1 still in use for iOS and Android, use with the 7-day change, retention, and health.
  - v2: PostHog installs and 30-day actives by platform (iPadOS counts with iOS).
  - v1 on Android: Play daily users by version. v1 on iOS: the App Store Connect App Sessions report. The v1 backend count (both platforms) from a read-only v1 database user.
- **Focus card (the issue of the moment):** defined in `docs/operations/brief-focus.json` (title, measures, builds, end condition). Three kinds: rollout (old build against new build), incident (one error group), experiment (an A/B flag). The first focus is the Android vc2027 rollout against vc1717 on ANR; it ends when vc2027 is at 100%. The verdict line comes from fixed rules.
- Counts only: no reviewer names, emails or device ids. A "missing" email goes out when an input did not arrive by 22:00 UTC.

## Phases

| # | Phase | Size | Exit criterion |
|---|---|---|---|
| 0 | Save the App Store Connect reports daily (`scripts/signals/asc-reports-copy.mjs`, `.github/workflows/signals-asc-reports.yml`). | S | The bucket holds the first App Sessions, App Crashes and installation reports; a rerun copies nothing twice. |
| 1 | Snapshot job: `scripts/signals/snapshot.mjs` and its modules (active series, use, weekly installs and listens by dimension, retention, funnel, content, restore signal, failures with GitHub status, store reports, v2/v1 per platform, focus measures). Rename the script's "day-2 retention" to "came back on a 2nd day"; define day 7 and day 28 in `rollout-engagement.mjs`. | L | Seven files in a row validate against the schema and match that day's card. |
| 2 | Daily brief: `scripts/signals/brief.mjs`, the focus config, the send workflow, the "missing" email. The card still posts. | M | Five briefs in a row, each within 30 minutes of the routine, match the card. |
| 3 | Email replies: inbound route → Worker → `owner-reply:` comment; DKIM pass, the two allowed senders, the allowed phrases only. | M | A reply from an allowed address reaches the issue; the same text from any other address does nothing. |
| 4 | Stop posting the card: routine prompt, `run-health.yml` checks the snapshot and the brief, `scripts/signals/card.mjs` prints the card text; CLAUDE.md and `docs/operations/cloud-triage.md` in the same PR. | S | A week with no card post and no missed brief. |
| 5 | Engagement page in `qariah-ops-console`: merge its PR #16 first (deploy on merge, CI); `functions/api/engagement.ts`; an allowlist variable; hide the nav link and the route for others; hand-written SVG charts; lazy-loaded route. | L | The page matches that day's brief; other accounts see no link and get no data. |
| 6 | Review replies without the Mac: `docs/operations/feedback-reply-templates.md`, praise in the snapshot, drafts in the brief, the posting workflow with its own keys, the reviews panel. | M | An approved reply is live within 15 minutes and the issue shows `replied`. |

None of the phases changes the app, so no device boot gate applies. The app events TECH_DEBT #296 and #297 are in the Sprint 47 scope.

## Keys (owner creates; names only)

| Key | Used by | Phase |
|---|---|---|
| R2 token, Object Read & Write on the signals bucket only | report copy, snapshot | 0 |
| App Store Connect team key, Sales role | report copy | 0 |
| PostHog, Sentry, Play read keys (separate copies) | snapshot | 1 |
| v1 database read-only user (the current v1 login can write; it never goes to GitHub) | snapshot | 1 |
| Email sending (verified recipients) | brief | 2 |
| GitHub token, issue comments only | email reply Worker | 3 |
| Console binding to the signals bucket; viewer allowlist | page | 5 |
| Play service account with reply permission; App Store Connect reply key | posting workflow | 6 |

## Rules

- Lab devices are out of every number. Cells under 5 installs show `"<5"`; 5 to 29 show "low n". Every rate has its n.
- The three core-value events stay separate. A missing event shows "not instrumented in this build", never zero.
- Numbers come from scripts only. The AI writes triage prose and reply drafts.
- Days end at midnight America/Los_Angeles. Age and gender are not collected and nothing infers them.
- Bucket names, hosts and personal addresses stay in secrets, not in docs.

## Facts this plan depends on (2026-10-18)

- App Store Connect analytics report requests exist for the production app: one ONGOING, one ONE_TIME_SNAPSHOT. The first instances arrive about 2026-10-20. Apple keeps each for 35 days.
- The Daily card posts as the owner's own GitHub user, so GitHub sends the owner no notification.
- `review-reply.mjs post` runs only in an interactive Mac session today.
- The ops console deploys by hand (`npm run deploy`); its PR #16 adds deploy on merge.
