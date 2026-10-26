# Signals Phase 1 — the snapshot job (design)

**Status:** design for Phase 1 of `planning/signals-plan.md`, written 2026-10-18.
**Test plan:** `planning/signals-phase1-test-plan.md` (written by an independent agent from this design).

## Goal

One deterministic job computes every number of the engagement page and the daily brief once a day.
It writes one JSON file for each day to the private signals bucket. The page (Phase 2) and the brief
(Phase 3) read only this file, so they cannot disagree.

## Files

| Path | Purpose |
|---|---|
| `scripts/signals/snapshot.mjs` | The CLI. Runs the sections, validates the result, writes the file, uploads it. |
| `scripts/signals/lib/rules.mjs` | `cell()`, `rate()`, the LA calendar helpers, the small-cell scan. |
| `scripts/signals/lib/context.mjs` | Builds the clients that the sections share (PostHog, Sentry, Play, GitHub, bucket). |
| `scripts/signals/lib/bucket.mjs` | Read, write and list in the signals bucket (S3 API). |
| `scripts/signals/schema.mjs` | Composes the JSON Schema from the envelope and each section's schema; validates with `ajv`. |
| `scripts/signals/snapshot.schema.json` | The generated schema (`node scripts/signals/schema.mjs --write`). A test fails when it is stale. |
| `scripts/signals/sections/<name>.mjs` | One file for each section (list below). |
| `scripts/signals/check.mjs` | Validates a day's file and compares it with that day's Daily card. Counts the streak. |
| `docs/operations/brief-focus.json` | The focus config (the focus card's measures). |
| `.github/workflows/signals-snapshot.yml` | Daily at 19:30 UTC, and by hand. |
| `scripts/__tests__/signals-*.test.mjs` | `node:test` tests with fixtures in `scripts/__tests__/fixtures/signals/`. |

Changes to existing scripts:

- `scripts/rollout-engagement.mjs`: the "day-2 retention" label becomes "came back on a 2nd day". The JSON keeps
  `retention` and `retentionSample` and adds `retentionD7` and `retentionD28` with their samples (definitions below).
- `scripts/release-health.mjs`: a new `--json` flag prints the evaluation and files nothing (it implies `--dry-run`).
- `scripts/play-vitals.mjs`: a new `--json` flag on `rates` prints the rows as JSON.

## The section interface

Each file in `scripts/signals/sections/` exports:

```js
export const name = 'active';            // the key under snapshot.sections
export const required = true;            // a failure of a required section fails the run
export const schema = {...};             // JSON Schema of `data`
export async function collect(ctx) {     // returns {status, data, notes?, source}
  ...
}
// optional: export const after = ['stores', 'v1Backend']; export function derive(sections, ctx) {...}
```

- `ctx` holds `date` (the LA date of the run), `dataThrough` (the last complete LA day = date − 1), `now`,
  `env`, `cfg` (`docs/operations/active-rollout.json`), and the clients: `hogql(query, {limit|cap})`,
  `sentry`, `playToken()`, `gh(path)`, `bucket`, `runScript(args)`.
- A section never throws to the caller. `snapshot.mjs` catches an error and records
  `{status: 'error', error: <message, max 300 chars, no secrets>}`.
- Status values: `ok`, `partial` (some inputs failed; `notes` says which), `pending` (the source has no data yet,
  for example the App Store reports before the first copy), `not_configured` (a key is missing), `error`.
- A derived section (`platforms`) runs after the sections it names in `after`, and reads their data.

## The file

```json
{
  "schemaVersion": 1,
  "generatedAt": "2026-10-19T19:31:02.114Z",
  "date": "2026-10-19",
  "dataThrough": "2026-10-18",
  "asOf": "2026-10-19T18:00:00.000Z",
  "tz": "America/Los_Angeles",
  "git": {"sha": "<commit>", "ref": "qariah-main"},
  "rules": {"lab": "...", "person": "...", "suppression": "...", "days": "..."},
  "sections": {
    "<name>": {"status": "ok", "source": "PostHog HogQL", "ms": 1234, "notes": [], "data": {}}
  }
}
```

Bucket keys: `snapshots/daily/<date>.json` (a rerun on the same date replaces it), `snapshots/latest.json`,
and `checks/<date>.json` (from `check.mjs`). The local copy goes to `build/signals/snapshot-<date>.json`.
The file stays under 2 MB.

## Rules (applied before the file is written)

1. **Lab devices are out** of every PostHog number (`scripts/lib/lab-exclusion.mjs`).
2. **One person_id is one install.** The app never calls `identify()`.
3. **Small cells.** A count of installs, users or devices from 1 to 4 becomes the string `"<5"`. 0 stays 0.
   An event count is suppressed when the installs behind it are 1 to 4. The schema type `cell` allows only
   0, an integer of 5 or more, or `"<5"`, so a small cell cannot pass validation.
4. **Rates.** A rate is `{num, den, value, lowN}`. `value` is `null` when `num` or `den` is `"<5"`, or when
   `den` is 0. `lowN` is true when `den` is 5 to 29.
5. **Days.** A day is a calendar day in America/Los_Angeles. A week starts on Monday (LA). The calendar
   sections (`active`, `use`, `weekly`, `retention`, `funnel`, `content`, `restore`, and the PostHog query of
   `platforms`) end at `dataThrough` and keep only the events that PostHog received by `asOf` (11:00 LA on the
   run date, or the run time when that is earlier; `created_at <= asOf`). So a rerun of a date gives the same
   numbers. The other sections (`card`, `engagement`, `health`, `failures`, `focus`, `stores`, `v1Backend`)
   measure at run time, and each one states its window or the newest date of its source.
6. **No personal data.** No person id, device id, email, IP address, reviewer name or free text from a user.
   A count of distinct IPs is allowed as a number only.
7. **No geography** until the privacy policy mentions location and IP (D6).
8. **A missing event is not zero.** A section shows `"notInstrumented"` for an event that the build does not
   send (bookmarks and highlights today).

## Sections

| Name | Req. | Source | Content |
|---|---|---|---|
| `card` | yes | `daily-card.mjs --json --sections=triage --no-owner` | People and journey, ACTIVE, USE, FAILURES, crashes, the ANR block (Play rates, Sentry counts), the A/B counts. Small cells suppressed. The anchor for the card match. |
| `active` | yes | PostHog | DAU, WAU and MAU for each LA day, 120 days to `dataThrough`; total, iOS (iPadOS included) and Android. |
| `use` | yes | PostHog | For each LA day (120 days): events and installs for `playback_started`, `meaningful_listen`, `playback_completed`, `mushaf_page_opened`, `mushaf_page_read`. Trailing 30-day totals. |
| `weekly` | no | PostHog | Each LA week since the first organic event: new installs, listeners, listens, pages read, completed, WAU. Splits by platform, OS major, maker and build (top 8 + `other`). |
| `retention` | no | PostHog | Weekly install cohorts: D2, D7, D28 and "came back on a 2nd day" (definitions below), maturity-gated. |
| `funnel` | no | PostHog | Installed, Opened, Past loading, Logged in, Started, Really used, Still monthly active, Churned. For all installs and for installs at least 30 days old; total and by platform. |
| `content` | no | PostHog | Top 50 reciters, surahs, riwayah, Mushaf pages read and opened, for the trailing 30 days and since 2026-08-03. Bookmarks and highlights: `notInstrumented` (TECH_DEBT #297). |
| `restore` | no | PostHog | v1 → v2 restore: `v1_restore_checked/merged/skipped` and the sign-in funnel per day (30 days), totals since 2026-08-12, merges with a non-zero skip counter. |
| `engagement` | no | `rollout-engagement.mjs --json` | For each watched build: users, lab users, activation, retention (all three), core events, `notInstrumented`. No cohort detail. |
| `health` | no | `release-health.mjs --json` | Crash-free sessions and users for each v2 release with 50 or more sessions, 14 days. |
| `failures` | no | `card` + GitHub | Each FAILURES row and crash row with its GitHub issue (number, state, `fixed-in:` builds), and whether the fix build serves users in production. |
| `stores` | no | Play Reporting API; App Store reports in the bucket | Android: distinct users for each day and versionCode (30 days), split v1 (< 1257) and v2. iOS: sessions and unique devices for each day and app version from "App Sessions Standard" (v1 < 3.1.0), installs and deletions. `pending` until the first report arrives. |
| `v1Backend` | no | v1 database, read-only user | Play events and distinct client IPs (est. devices) for 7 and 30 days, accounts updated, favourites added. `not_configured` without `V1_DB_RO_URL`. Refuses a login that has any write action (`connectionStatus` with `showPrivileges`). |
| `platforms` | no | derived | For iOS and Android: v2 installs (all time), v2 30-day actives, v1 still in use (Play v1 users, App Store v1 devices, the backend estimate). |
| `focus` | no | `docs/operations/brief-focus.json` | The measures that the focus names, for each build. First focus: vc2027 against vc1717 on ANR (Play ANR rates, Play users, Sentry ANR users, PostHog users). |

### Retention definitions

Day 0 is the LA day of an install's first organic event.

- **D2:** active on day 1. Mature when the install is at least 48 hours old.
- **D7:** active on any of days 6, 7 or 8. Mature when day 8 is complete.
- **D28:** active on any of days 27, 28 or 29. Mature when day 29 is complete.
- **Came back on a 2nd day:** active on 2 or more distinct days in days 0 to 29 (the old "day-2 retention").

A cohort shows a share only when all its members are mature; else `null`.

## The workflow

`.github/workflows/signals-snapshot.yml`: cron `30 19 * * *` and `workflow_dispatch` (input `date`).
Steps: checkout, Node 24, `npm ci`, `snapshot.mjs --upload`, `check.mjs --date=<yesterday> --upload --allow-missing`
(a missing snapshot counts as an invalid day with a warning, so the first day does not fail), `check.mjs --streak`,
upload the file as a workflow artifact (14 days).

Secrets (all exist except the last): `POSTHOG_HOST`, `POSTHOG_PERSONAL_API_TOKEN`, `POSTHOG_PROJECT_ID`,
`SENTRY_READ_TOKEN`, `GOOGLE_PLAY_SA_JSON`, `APP_STORE_CONNECT_API_KEY_ID`, `APP_STORE_CONNECT_API_KEY_P8_B64`,
`APP_STORE_CONNECT_ISSUER_ID`, `SIGNALS_R2_*` (4), and the optional `V1_DB_RO_URL`. `GH_TOKEN` is the job token
with `issues: read`.

Exit codes: 1 when the file fails the schema or a required section has status `error`. A failed optional
section prints `::warning::` and the run passes. Without the PostHog secrets in CI, the job prints a notice and
passes (as Phase 0 does).

## The card match (`check.mjs`)

`check.mjs --date=D` reads `snapshots/daily/D.json` (or `--file`), validates it, and finds the Daily card
comment for D on the open `ops` issue titled "Daily card" (the `<!-- daily-card date=D -->` marker). It parses
the people line, ACTIVE and USE, and compares them with `sections.card.data`. The card runs about 40 minutes
after the snapshot and uses trailing windows, so a value matches when `|a − b| ≤ max(5, 3% of b)`.
It writes `checks/D.json`: `{date, valid, errors[], match, diffs[], cardFound}`.
`check.mjs --streak` reads the checks and prints the number of days in a row with `valid` and `match`.

**Exit criterion of Phase 1:** `check.mjs --streak` reports 7.

## Decisions from the test-plan review (2026-10-18)

The independent test author listed 20 gaps in the first version of this design. The answers:

| # | Gap | Decision |
|---|---|---|
| 1, 6 | Rule 5 said only `card` uses run-time windows. | Rule 5 now lists the calendar sections and the run-time sections. "Trailing 30 days" means the 30 LA days that end at `dataThrough`. |
| 2 | Late events change past days. | The ingestion cut-off `asOf` (rule 5), recorded in the file. |
| 3 | D2 maturity: from when? | From the end of `dataThrough` (LA midnight), never from the run time. |
| 4 | What is "active"? | Any event of an install (lab excluded). WAU and MAU are rolling 7- and 30-day windows that end on the day. |
| 5 | Platform of an install. | `active`: `min($os_name)` of the day. Other sections: the first non-null `$os_name` of the install. iPadOS is iOS. No OS = `unknown`, never Android. |
| 7 | Funnel steps. | The definitions in the mockup research (`funnel.definitions`), stated in the section's `definitions`. |
| 8 | Content labels can be user text. | Only catalog reciters are named (bundled `assets/data/catalog.json`); every other label goes to one "other (not in catalog)" row. Riwayah names come from the catalog. |
| 9 | Secondary suppression. | Not applied. The counts hold no geography and no personal attribute, and "<5" is a display rule against small, unstable numbers. A reader can find a hidden cell from a total minus its parts; this is accepted and recorded here. |
| 10 | `lowN` when `den` is "<5"; rounding. | `lowN` is false (the value is null). `value` has 4 decimals. |
| 11 | `check.mjs` details. | `b` = the card value. "<5" matches a card value from 1 to 4. A block that the card prints as "unavailable" is not compared. Two cards on one date: the newest counts. Exit codes, the local path and the streak rule are in the header of `check.mjs`. |
| 12 | A late card can miss the 3% tolerance. | Accepted. The check records the card's time; a late card breaks the streak and a person reads the diff. |
| 13 | Workflow details. | `timeout-minutes: 30`, one run at a time. The check and the artifact run after a snapshot failure. The `date` input does not change "yesterday". A file that fails its checks is not uploaded. `latest.json` moves only forward. |
| 14 | Retries. | Each PostHog query retries once after 30 s on a 503, a 504 or a timeout (`retryBusy`). No section-level retry. |
| 15 | Which actions are writes. | An allow-list of read actions (the `read` role, which includes `killCursors`); every other action counts as a write. A refusal is status `error` with "refused: the login can write (n write actions)". |
| 16 | Test hooks. | `--only`, `SIGNALS_FAIL=<section>`, `SIGNALS_INJECT_SMALL=<section>` (header of `snapshot.mjs`). |
| 17 | A required section that is not ok. | A full run fails unless each required section is `ok` or `partial`. A run with `--only` checks only errors. Locally without the PostHog key the run exits 1. |
| 18 | Weekly details. | `partialLastWeek` names the last, incomplete week. The top 8 of a split rank by new installs plus listeners over all weeks. |
| 19 | The card hides a failed Sentry request. | The `card` section is `partial` when its crash or ANR part is missing. |
| 20 | A Play key error can quote part of the key. | The context replaces every Play auth error with a fixed text. No section copies a free-text error from a child script into the data. |

## Out of scope for Phase 1

The page (Phase 2), the brief (Phase 3), and any write to PostHog, Sentry, the stores or the v1 database.
