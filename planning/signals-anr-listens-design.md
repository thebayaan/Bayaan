# Signals: the clean ANR view, the new focus, and cumulative listens (design)

**Status:** owner decisions of 2026-10-20 (chat). The signals plan's Phases 3–5 are paused; this is a change to
Phases 1 and 2 (the snapshot, the Daily card and the Engagement page).
**Test plan:** `planning/signals-anr-listens-test-plan.md` (an independent agent writes it from this design).

## Owner decisions (2026-10-20)

1. The ANR view is clean and clinical (format below). Approved.
2. The 2027 rollout focus is done (vc2027 completed at 100% on 2026-10-19). The new focus is "Android freezes under
   Google's limit". Approved.
3. Country: the snapshot computes it, and the page hides it until the privacy policy mentions location and IP
   (decision D6). The page has one switch for it, off.
4. v1 history before March 2026 has no dates; no Firebase access for now. The chart starts with the v1 lifetime
   total as one block.

## 1. The ANR view

### Measures (one definition each, everywhere)

- **Users who froze (our measure, Sentry, production):** the distinct users with at least one freeze in the last 7
  complete UTC days, out of the distinct session users of the same releases in the same days. Android freeze =
  `error.type:ApplicationNotResponding`. iOS freeze = `error.type:"App Hanging"` OR `error.type:WatchdogTermination`.
  The releases are the production builds (`active-rollout.json` → `card.builds`). The same for the 7 days before.
- **Verdict (fixed rule):** BETTER when this week's share is at most 80% of last week's, WORSE when it is at least
  120%, else SAME. TOO FEW when both weeks have fewer than 5 users who froze.
- **Google's score (Play, Android only):** the Play user-perceived ANR rate over 7 days, pooled over the production
  versionCodes (today `card.anr.play.d7`), against Google's 0.47% limit: OVER or UNDER, with Play's data date.

### Daily card (phone width, 44 columns)

The block replaces the three sections "ANRs Android · Play", "ANRs iOS · App Store hangs" and "ANRs Sentry", and the
"ANRs <build>" A/B section:

```
FREEZES (ANR) · last 7 days
Android  3 of 707 users froze (0.4%)
         week before 1.4% · BETTER
  Google's score 2.2% · limit 0.47% · OVER
  (a sample of users; data to 10-15)
iOS      fewer than 5 of 441 users froze
         week before: fewer than 5 · TOO FEW
```

- A count from 1 to 4 prints as "fewer than 5", and its share is not printed.
- While a staged rollout runs (`active: true` and two Android production builds), one more line per platform gives
  each build: `  2027 0.4% · 1717 1.4%`.
- The A/B block no longer prints. While `active` is true and a blocking stop condition FAILS, one line prints at the
  top of the block: `⛔ A/B: <condition> FAILED — see the Engagement page`. The routine prompt's copy rule for the
  BLOCKING lines changes to match.
- A source that is not available prints `unavailable` on its own line, never 0.

### Card JSON (`daily-card.mjs --json`), additive

`anr.sentry.week = {android: {users, frozeUsers, prevUsers, prevFrozeUsers}, ios: {...}, from, to, prevFrom, prevTo}`
(exact counts; the snapshot suppresses them). Existing fields stay, so the snapshot's `card` section and the page keep
working. The snapshot's `card` section copies `week` with `cell()` on every count.

### Engagement page (Stability → ANRs and hangs)

- Top: one tile per platform with the same text as the card (count, share, week before, verdict) and Google's score
  with the limit.
- One chart: the last 28 days of Google's score per day (`card.anr.play.series` and the focus series) with the 0.47%
  line.
- A closed "Details" section: the per-build table, the A/B tables with their legend, and the App Store hangs line.

## 2. The new focus

`docs/operations/brief-focus.json`:

```json
{"kind": "metric", "title": "Android freezes under Google's limit", "metric": "playAnrRate", "platform": "Android",
 "limit": 0.0047, "endCondition": "Google's 28-day ANR score under 0.47%", "setBy": "owner", "setAt": "2026-10-20"}
```

The `focus` section supports `kind: "metric"`: for the production versionCodes pooled, Play's day, 7-day and 28-day
rates, the daily rates of the last 28 Play days, Play's data date, our "users who froze" for this week and last week
(Android), and `ended: true` when the 28-day rate is under the limit. The page's focus card shows the 28-day rate
against the limit, the daily chart and "Done" when `ended`.

## 3. Cumulative listens since launch (first chart on Overview)

### Definitions

- **A listen = a recitation started:** a v1 play report (`recitationstatistics`, one document per play since March
  2026) or a v2 `playback_started` event (lab excluded). v1 has no event like v2's "heard properly".
- **v1 before March 2026:** the v1 lifetime total (the sum of `recitations.play_count`, 7.85 million on 2026-10-20)
  minus the dated v1 plays from 2026-03-01 to `dataThrough`. It shows as one block "v1 before March 2026 (no
  dates)". This is an estimate; the card says so.
- **Days:** LA calendar days from 2026-03-01 to `dataThrough`; v2 starts at its first organic event.

### Snapshot section `listens` (new, optional)

```
{definitions, v1Before: {plays, through: "2026-02-28"},
 days: [...],
 total: {v1: [daily plays], v2: [daily plays]},
 splits: {
   platform: {keys, v2: {<key>: [...]}},          // iOS (incl. iPadOS) / Android / unknown
   maker:    {keys, v2: {...}},                    // $device_manufacturer
   model:    {keys, v2: {...}},                    // $device_name, lab devices excluded
   os:       {keys, v2: {...}},                    // OS and major version
   version:  {keys, v2: {...}},                    // app version (v1 = one key "v1")
   country:  {keys, v1: {...}, v2: {...}}          // v1 requestCountry, v2 $geoip_country_name
 }}
```

- Each split keeps the top 12 keys by total plays and puts the rest in `other`.
- A daily count from 1 to 4 is `"<5"` (the event-count rule). v1 has no installs, so its counts follow the same rule.
- Read-only queries: PostHog HogQL with the cut-off `asOf`; the v1 database through `V1_DB_RO_URL` (aggregate only;
  no IP leaves the database).

### Page

- First card on Overview, full width: "Listens since launch (v1 and v2)": a cumulative stacked chart (the v1-before
  block as the starting value, then v1 and v2 by day). The page adds the days (the running-total helper).
- Slice chips: Platform, Device maker, Device model, OS, App version (v2 only; the card says "v1 has no device
  data"), and Country behind one switch `SHOW_GEOGRAPHY = false` (a test proves that no country renders while it is
  false).
- A total that includes a `"<5"` day reads "at least N".

## Test and validation

1. An independent test plan from this design, written before the agent reads the code, then run.
2. Tests: the verdict rule and its boundaries; the card text (golden, 44 columns); "fewer than 5"; the JSON additions;
   the focus `metric` kind; the `listens` shape, the top-12 rule and suppression; the page renders; country hidden.
3. Live: the card from live data (dry), a snapshot run, the page on the fixture and in production, and a recount of
   the v1-before block and three split totals by hand.

## Decisions from the test-plan review (2026-10-20)

These replace any text above that disagrees.

| Gaps | Decision |
|---|---|
| G-C1, G-M1, G-M2 | "Users who froze" = distinct users over the 7 days (one query over all production releases, the union, not a sum). `from`/`to` are UTC dates `YYYY-MM-DD`, both included. A share prints only when the count is 5 or more; 1–4 prints "fewer than 5 of N users froze" with no share; 0 prints "0 of N users froze (0%)" (G-C7). The example numbers above are only an example. |
| G-C2–G-C4, G-R3 | The stop line goes directly under the header, one line per FAILED condition, named by its label, max 44 columns (`⛔ A/B: <label> FAILED · see page`). While `active` is true and the blocking check has NO DATA, it prints `A/B check: no data`. The routine reports the FREEZES block and these lines. |
| G-C5, G-P4 | `week.android.byBuild` (and `week.ios.byBuild`) = `[{build, users, frozeUsers}]`, newest build first. The per-build card line prints only while a staged rollout runs; the "fewer than 5" rule applies. The page's Details table reads it. |
| G-C6, G-J1, G-M3, G-V3 | A source that fails prints `unavailable` in place of its numbers on its own line ("Android  unavailable", "Google's score unavailable"). In JSON: `week.android = {unavailable: true, reason}`. A week where Sentry missed days (the existing observed-days check) or with 0 session users is unavailable. |
| G-C8 | `--ab` still prints the old A/B section (a diagnostic). `--no-ab` stays and does nothing. |
| G-G1–G-G3, G-P3 | Google's score prints with 2 decimals everywhere ("2.19%"), labelled with its window ("7-day", "28-day", "day"). OVER when the rate rounded to 4 decimals is above 0.0047; exactly 0.47% is UNDER. |
| G-G4 | The card's Google line pools the production versionCodes (`card.builds`), not every v2 versionCode. |
| G-G5 | The page's 28-day chart uses the focus `metric` series. |
| G-V1, G-V2 | Exact integer arithmetic: with a/b this week and c/d the week before, BETTER when 5·a·d ≤ 4·c·b, WORSE when 5·a·d ≥ 6·c·b, else SAME. TOO FEW when a < 5 and c < 5. Last week 0 and this week 5 or more → WORSE. |
| G-P1, G-P2 | The verdict is in the JSON (`week.<platform>.verdict`), computed by the script; the page shows it and computes nothing. The tiles show the share with 1 decimal, as the card does (an exception to the page's whole-percent rule, for these tiles only). |
| 2026-10-24 (root cause, `planning/android-anr-boot-stall-rca-2026-10-24.md`) | The releases are the production builds of `card.builds` AND every older build of the same platform with session users in the two weeks (`weekReleases`); a newer build (a beta) stays out. Reason: after the vc2027 rollout completed, `card.builds` named only 2027, and the card compared its first week of early updaters with its second week (WORSE while 1717 + 2027 went from 21 to 14 users). Android freeze = `error.type:ApplicationNotResponding !error.value:"Background ANR"`, the ANRs that the user saw, as in Google's limit; `week.android.backgroundUsers` (this week) prints as `+ N froze in background` and is not in the share or the verdict. Every freeze term has `!device.simulator:True`: an emulator sent 8 "users" on 2026-10-21 (QARIAHV2-43). |
| G-F1–G-F3 | A `metric` focus file needs `kind`, `title`, `metric: "playAnrRate"`, `platform: "Android"`, `limit` (0–1), `endCondition`, `setBy`, `setAt`; the versionCodes come from `card.builds`. `ended` is false when the 28-day rate is null; true when the rate rounded to 4 decimals is below `limit`. The builder documents the field names in the contract file. |
| G-L2, G-L3 | Every array has the length of `days` (zeros before v2's first event). The `version` split is v2 only; the page says "v1 has no device or version data". |
| G-L4, G-L10 | Daily play counts use the cell rule (1–4 → "<5"), not the installs-behind rule. The section also gives **exact cumulative arrays** (`cumulative`), computed in the script, with the cell rule applied to each cumulative value; the page draws them, so no total reads "at least". |
| G-L5–G-L7 | Country picks its top 12 on v1 and v2 together. `other` is always present. A split uses each event's own properties. |
| G-L8, G-L9 | The dated v1 days start at the first dated record (2026-03-10); `v1Before.through` is the day before it; the 2022 documents count inside `v1Before`. `v1Before` = lifetime total − dated plays, both read in the same run; new plays add to both, so a rerun keeps it about the same. |
| G-D6 | Country is computed in the snapshot. While the privacy policy does not cover location and IP, **the API removes `listens.splits.country`** before it sends the file (a server-side switch, default off), and the page hides it. The snapshot's `rules.privacy` text says so. |
| G-R1, G-R2 | `active-rollout.json` is updated (PR #641: `active: false`, 100%). The BLOCKING copy rules in the routine prompt, the triage-loop skill and `rampCheck` change to the new card. |
| G-X1 | `setAt` is 2026-10-19. |

## Where the build is (qariah-v2, 2026-10-20)

| Part | Files |
|---|---|
| FREEZES (ANR) block, verdict, week fetch | `scripts/lib/anr-card.mjs` (`renderAnrCard`, `freezeVerdict`, `freezeOptions`, `fetchSentryWeek`, `fetchPlayAnr` with `codes`), `scripts/daily-card.mjs` |
| Snapshot `card` week | `scripts/signals/sections/card.mjs` (`shapeWeek`) |
| Focus `metric` kind | `scripts/signals/sections/focus.mjs`, `docs/operations/brief-focus.json` |
| `listens` section | `scripts/signals/sections/listens.mjs`; the shared v1 guard `openGuardedDb` in `scripts/signals/lib/v1-db.mjs` |
| Copy rules | `.claude/routines/qariah-daily-triage.md` (step 5), `.claude/skills/qariah-triage-loop/SKILL.md` (Step 1.5 item 9), `docs/operations/active-rollout.json` (`stopConditions`, `rampCheck`) |
| Tests | `scripts/__tests__/anr-card.test.mjs`, `signals-ops.test.mjs`, `signals-listens.test.mjs` |

Two details the table above leaves open, as built:

- The listens v2 queries run in chunks of 16 LA days from 2026-05-01: one query over all the days hit PostHog's
  execution limit (HTTP 504 after about 10 s), because the cut-off on `created_at` makes the scan slow.
- Google's score keeps the design's first line (`Google's score 2.19% · limit 0.47% · OVER`, 43 columns) and
  names its window on the second line (`(7-day; a sample of users; data to 10-15)`): the label does not fit on
  the first line in 44 columns.
