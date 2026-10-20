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

## Decisions from the test-plan review (2026-10-18)

The independent test author listed 34 gaps (G1–G34) in the first version of this design. The build answered most
of them; the decisions:

| Gaps | Decision |
|---|---|
| G1, G2, G24 | An unknown `/api/` path answered 200 with the app page, with a public cache header. A new catch-all `functions/api/[[path]].ts` now answers every unknown `/api/` path and every unserved method with one response: 404, `{"error":"not found"}`, `content-type: application/json`, `cache-control: private, no-store`. A non-viewer gets exactly this response from every engagement path. |
| G3, G34 | A new catch-all route sends an unknown path to `/reciters` after `/api/me` answers; while it loads, nothing shows. The date picker lists the dates from `/dates`; "Latest" names the date of `latest.json`. |
| G4 | `Layout.tsx` changes below `md`: one column, a nav row that scrolls inside itself (the active item stays in view), a 16 px gutter. |
| G5, G6, G19, G33 | The tabs and cards follow the table above. Mockup parts with no source in the file (rollout strip, event markers, computed ratios and percentages, v1 history, setup cards) are left out; the page computes no ratio. The funnel shows every extra row that the file holds. |
| G7, G8 | A rate with `{num, den}` shows a whole percent with its n. Crash-free shares and Play ANR rates (no n in the file) show 2 decimals, with Play's rounded user count as context where the file has one. |
| G9, G10, G11, G21, G22 | A null shows "—" with the reason that its section or field states (immature, under Play's threshold, not published, not measured). `{available: false}`, `{none: true}`, `notMeasurable` and a nested `pending` show their state as text. An `error` section shows its fixed error text and its notes. A missing section shows "not in this file". The page shows only the sections and fields it knows. |
| G12 | `asOf` and `generatedAt` show as UTC text ("… UTC"); the LA dates show as written. No conversion in the browser. |
| G13 | Identifiers (build numbers, versionCodes, issue numbers, page and surah numbers, dates) have no thousands separator. |
| G14 | The About tab counts the card-match streak with the rule of `check.mjs --streak`. This is the one count the page makes, and it only counts files. |
| G15–G18, G23 | `checks?days=` is 1 to 60 (default 14): the newest N check files, newest first. A missing `latest.json` or a non-JSON file answers 502 "unsupported snapshot version"; a bucket error 502 "engagement data unavailable". A bad, impossible, empty or repeated `date` answers 400. The dates list follows the R2 cursor. The viewer check runs first, so a non-viewer never gets a 400 or a 502. |
| G20 | The content card opens on the 30-day window. The "other (not in catalog)" row comes after the ranked rows and does not count in the 50. Surah names come from `shared/surahs.ts`. |
| G25 | `/api/me` has `cache-control: private, no-store`. |
| G26 | Any signed-in Access user can fetch the page chunk by its URL. It holds no data and no viewer list; only the API serves data. Accepted. |
| G27 | Render tests use `react-dom/server` in the node environment; no new test dependency. |
| G28 | The console already loads a web font from a third-party host. The page adds no third-party request. |
| G29 | "Run time" in About is each section's `ms`. |
| G30 | The viewer secret was set on production before the first deploy (2026-10-18). A preview deploy has no viewer list, so nobody sees the page there (fail closed). |
| G31 | The list is split at commas; each entry is trimmed and lowercased. |
| G32 | Information only. |

## Owner review, 2026-10-19

The owner signed in with the work address and saw the page (T-LIVE-05 passes). His changes:

1. **Shares.** The page may now compute the share of two counts that are in the same file (a / b), shown as a
   whole percent with its n. It never computes a share when a side is "<5", null or not a number, or when b is 0.
   One helper holds the rule. This replaces "the page computes no ratio" for shares only.
2. Active: DAU/WAU, DAU/MAU and WAU/MAU, and a DAU/MAU series.
3. Installs and listens since launch: a "running total since launch" mode. A total that includes a "<5" week
   shows as "at least N".
4. Use: plain words for "installs that sent it" (people = distinct installs that did it at least once), and each
   event's share of its base event (heard properly and finished against recitations started; pages read against
   pages opened), with the people share beside it.
5. User funnel: each stage's share of installs.
6. Content: a visible line that says what "opened" and "read" mean (read = 15 seconds or more on the page).
7. Stability: plain headers and a legend for the A/B tables (crash-guard launch, splash stuck, never got past
   the splash, previous runs).

## Out of scope

The brief (Phase 3), email replies (Phase 4), the card stop (Phase 5), the reviews panel (Phase 6), and any change
to the snapshot.
