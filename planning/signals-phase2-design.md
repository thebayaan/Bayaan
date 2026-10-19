# Signals Phase 2 — the Engagement page (design)

**Status:** design for Phase 2 of `planning/signals-plan.md`, written 2026-10-18. The owner moved the page to Phase 2
on 2026-10-18 ("phase 2 to be creating the ops dashboard NOT emails"); the brief is now Phase 3.
**Test plan:** `planning/signals-phase2-test-plan.md` (written by an independent agent from this design).
**Code:** the private repository `qariah-ops-console` (React, Vite, Tailwind, Cloudflare Pages Functions).
**Source of the numbers:** the Phase 1 snapshot (`planning/signals-phase1-design.md`), one JSON file per day in the
private signals bucket. The page computes no number of its own; it formats what the file holds.

## Goal

The mockup v0.3 (artifact `98RsfMNighhr7opPkpwXTY`; source `~/claude/.scratch/engagement-mockup/`) becomes a real
page in the ops console, for three viewers only, with the numbers of the latest snapshot.

## Access (decision D5, owner: "just dont show it for anyone that is logged in without access")

1. **Who:** the addresses in the Pages secret `ENGAGEMENT_VIEWERS` (comma-separated, compared without case and
   without spaces). Today: the owner's work address and the operations and info addresses. The list is never in
   the repository. A missing or empty value means nobody (fail closed).
2. **The sign-in:** the existing Access gate (`functions/_middleware.ts`, `functions/_lib/access.ts`) verifies the
   Cloudflare Access JWT on every request and puts the email in `ctx.data.user.email`. The page adds no other
   sign-in and trusts no other header.
3. **The API:** `GET /api/engagement…` answers **404 with the same body as an unknown API path** for a signed-in
   user who is not on the list. A viewer gets the data. Nothing in a 404 says that the page exists.
4. **The nav link and the route:** `GET /api/me` adds `engagement: true` for a viewer only (the field is absent
   for everyone else). The nav shows "Engagement" only when that field is true. For anyone else, the path
   `/engagement` behaves like an unknown path (the app's normal redirect to `/reciters`), and the page code is not
   downloaded (lazy route, loaded only after `engagement: true`).
5. **Cache:** every engagement response has `cache-control: private, no-store`.

## API

| Request | Answer |
|---|---|
| `GET /api/engagement` | The latest snapshot (`snapshots/latest.json`). |
| `GET /api/engagement?date=YYYY-MM-DD` | That day's snapshot (`snapshots/daily/<date>.json`); 404 when absent; 400 for a bad date. |
| `GET /api/engagement/dates` | `{dates: [...]}`: the dates in `snapshots/daily/`, newest first, max 120. |
| `GET /api/engagement/checks?days=14` | The card-match checks (`checks/<date>.json`) for the streak view: `{checks: [...]}`. |

- The bucket binding is `SIGNALS_R2` in `wrangler.toml` (read only in the code: `get`, `list`; no `put`, no
  `delete`). The handler passes the stored JSON through without changes.
- A snapshot whose `schemaVersion` is not 1 answers 502 with "unsupported snapshot version" (the page shows it).
- A bucket error answers 502 with a fixed text; no bucket name, key or stack trace reaches the response.

## The page

A lazy-loaded route `/engagement` (`React.lazy`). The look follows mockup v0.3: the same tabs, cards and charts,
with hand-written SVG charts (no chart library). At 375 px the page has no horizontal scroll (16 px gutter).

**Header:** the snapshot date, "data through" (`dataThrough`), "events received by" (`asOf`), a date picker (from
`/api/engagement/dates`), and a status row: one chip for each section that is not `ok` (`partial`, `pending`,
`not_configured`, `error`) with its notes on tap.

| Tab | Cards | Snapshot sections |
|---|---|---|
| Overview | People and the journey (the card numbers); Active (DAU / WAU / MAU toggle, total / iOS / Android, 120 days; the largest card); Installs and listens since launch (weekly, full width, chip filters: platform, OS major, maker, build; no country); Use (event toggles, chart and table); User funnel (Installed, Opened, Past loading, Logged in, MAU, Churned; Started and Really used as extra rows); What people listen to and read (full width; top 10 with "show all" up to 50: reciters, surahs, riwayah, Mushaf pages read and opened; bookmarks and highlights "not instrumented"); the focus card | `card`, `active`, `weekly`, `use`, `funnel`, `content`, `focus` |
| Who uses Qariah | Weekly installs and listeners by platform, OS major, maker and build, with the table under the chart; v2 installs and v1 still in use, for iOS and Android | `weekly`, `platforms` |
| Value and retention | Cohorts: D2, D7, D28, "came back on a 2nd day" (a share only for mature cohorts); per build: activation and retention labelled "stayed on this build" | `retention`, `engagement` |
| Stability | Failures with their GitHub issue and fix state; crash-free sessions and users per release; Play ANR rates; App Store reports (`pending` until they exist) | `failures`, `health`, `card.anr`, `stores` |
| v1 restore | Restore and sign-in per day (30 days) and totals; merges with a non-zero skip counter | `restore` |
| v1 | v1 still in use: Play daily users by version, the v1 backend counts (7 and 30 days), the estimated devices; the shutdown checks stay an owner track (a note at the bottom, no numbers) | `stores`, `v1Backend`, `platforms` |
| About | The rules (`rules` of the file), each section's definition, status, source and run time; the card-match streak (`/api/engagement/checks`) | all, `checks` |

### Display rules

- `"<5"` shows as "<5", never as a number and never in a chart value (a chart draws it as a gap with a marker).
- A rate shows its value as a percentage with its n ("37% of 1,219"). `lowN: true` adds "low n". `value: null`
  shows "—" with the reason (immature, small cell or no data).
- `"notInstrumented"` shows "not instrumented in this build", never 0.
- `null` shows "—" with "not measured", never 0.
- A section whose status is not `ok` shows its status and notes on its card; `pending`, `not_configured` and
  `error` cards show no numbers.
- The page shows the definitions from the file (each section's `definition` or `definitions`) behind an info icon
  on its card. It does not restate them in code.
- No geography anywhere (D6), even if a future file holds it.
- Numbers use thousands separators; dates are the LA dates of the file; no time zone conversion in the browser.

## Files (qariah-ops-console)

| Path | Purpose |
|---|---|
| `functions/_lib/engagement.ts` | `isViewer(email, env)`, the key helpers, the 404 body, the schema-version check. Pure and tested. |
| `functions/api/engagement.ts`, `functions/api/engagement/dates.ts`, `functions/api/engagement/checks.ts` | The handlers. |
| `functions/api/me.ts` | Adds `engagement: true` for a viewer. |
| `functions/_middleware.ts` | `Env` gains `SIGNALS_R2: R2Bucket` and `ENGAGEMENT_VIEWERS?: string`. |
| `wrangler.toml` | The `SIGNALS_R2` binding. |
| `src/pages/engagement/*` | The page, its tabs and cards; `src/lib/charts/*` the SVG chart helpers; `src/lib/snapshot.ts` the snapshot types and formatters. |
| `src/App.tsx`, `src/components/Layout.tsx` | The lazy route and the conditional nav link. |
| Tests (Vitest) | `functions/_lib/__tests__/engagement.test.ts`, handler tests with a fake bucket and a fake user, formatter and chart tests, a render test of each tab with the fixture snapshot. |
| `src/pages/engagement/__fixtures__/snapshot.json` | A real snapshot (counts only, already suppressed) for tests and local work. |

## Deploy

- Locally: `npm run dev:full` (or `wrangler pages dev`) with `ALLOW_DEV_AUTH` and a fake user, the fixture in a
  local R2 bucket.
- Production: `npm run deploy` from the Mac (the owner's Cloudflare token with Pages Edit). When console PR #16
  merges (deploy on merge), a merged PR deploys itself.
- The `ENGAGEMENT_VIEWERS` secret is set on the Pages project (production) before the first deploy of the page.

## Exit criterion

The page matches that day's snapshot, for each tab; the owner sees it; a signed-in account that is not on the list
sees no link, and `/api/engagement` answers it 404.

## Test and validation

1. An independent test plan from this design, written before the agent reads the code, then run against the code.
2. Vitest in CI (console PR #16 adds CI): access, handlers, formatters, charts, a render of each tab.
3. A live validation: a browser check at 375 px and on desktop with the fixture locally; in production, the owner
   opens the page; the "not on the list" case runs locally with a fake signed-in user and in production with a
   second account when the owner can sign in with one.

## Out of scope

The brief (Phase 3), email replies (Phase 4), the card stop (Phase 5), the reviews panel (Phase 6), and any change
to the snapshot.
