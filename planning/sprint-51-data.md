# Sprint 51 data for GATE 2: D6, #329 and the Cloudflare token (#16)

Read on 2026-10-25 (UTC clock of PostHog: data to 2026-10-26 02:10). Only read calls ran: PostHog HogQL queries and
one `GET` of a flag; Cloudflare `GET` requests. Nothing was created, changed or deleted. No value of a token is
in this file.

1. **Status: DONE for the three reads. None of the three gives the number that the owner decision wants.**
   - D6 (how many people publish a reflection): **not measurable.** The app sends no event for a publish or an edit.
   - #329 (the notifications holdout): **no result yet.** 14 real people carry an arm (2 holdout, 12 notify).
   - #16 (a Pages-only Cloudflare token): **the token in `.env.local` cannot create a token.**
2. **What Omar must do:**
   - D6: decide how to get a number. Option A (recommended): add two events (`reflection_published`,
     `reflection_edited`, no text) in the 3.2.2 candidate, and read them 30 days after the release. Option B: ask
     Quran Foundation for the number of posts of the Qariah client (a request to a third party; Omar decides). Until
     then, the largest honest statement is: at most 1,144 people could have published (see D6).
   - #329: nothing to decide from data. The holdout can reach many people only after the production release of
     3.2.2. Keep the flag as it is (15% holdout, 85% notify).
   - #16: create the narrow token in the Cloudflare dashboard yourself (this is an owner step: an agent cannot, see
     below). Steps are in the description of the pull request: My Profile, API Tokens, Create Token, Custom token,
     one permission: Account, Cloudflare Pages, Edit, for the Qariah account only.
3. **Where each thing is:**
   - This file: `planning/sprint-51-data.md` on branch `s51/lane-u`.
   - The queries and the runner scripts: `~/claude/.scratch/sprint-51/lane-u/` (`ph-query.mjs`, `q-*.sql`,
     `retention.py`, `cf-token-check.mjs`, `cf-reach-check.mjs`, `ph-flag.mjs`). Not part of the repository.
   - The pull request of #16: [omar-zarka/qariah-ops-console#16](https://github.com/omar-zarka/qariah-ops-console/pull/16)
     (open, mergeable, its `check` job passed on 2026-10-08).

**Who counts as a person.** The rule of `scripts/lib/lab-exclusion.mjs` (`labExclusionSQL()`): keep an event when
`properties.$device_name` is null, or is not `Pixel 3` or `OnePlus8Pro`, and does not match `%sdk_gphone%`,
`%simulator%` or `%emulator%`. This is greedy on purpose: it can remove a real owner of a Pixel 3, and it keeps a lab
device with no name. The counts below say "real" for the filtered set. A "person" is a PostHog `person_id`; an
uninstall and a new install can make a new one, so a count of people can be a little high.

The predicate (written `<REAL>` in the queries below):

```sql
(properties.$device_name IS NULL OR (
   properties.$device_name NOT IN ('Pixel 3', 'OnePlus8Pro')
   AND properties.$device_name NOT ILIKE '%sdk_gphone%'
   AND properties.$device_name NOT ILIKE '%simulator%'
   AND properties.$device_name NOT ILIKE '%emulator%'))
```

## D6: QuranReflect "Reflections" publish usage (last 90 days)

**Result: not measurable from PostHog. The app has no event for it.**

The last 90 days hold 75 event names (the data starts 2026-07-28). None names a reflection or a post. The two tracked
screens are only `listen` and `mushaf` (`screen_content_rendered`). The only note events:

| Event | Real people | Events | Note |
|---|---|---|---|
| `verse_note_created` | 1 | 1 | 2026-10-25, a beta build. The event shipped on 2026-10-18 in the beta builds. It is not in production 3.2.1. It counts every note, private or published (`useQariahNoteEditor.ts` sends it for any local create). |
| `verse_note_deleted` | 1 | 1 | 2026-10-25 |

Context (all real people, 90 days; `event = 'app_opened'` for the first row):

| Measure | Real people |
|---|---|
| Opened the app (90 days / 30 days / 7 days) | 13,174 / 8,299 / 3,124 |
| Signed in to Quran Foundation (`sign_in_succeeded`), 90 days | 1,144 (Android 583, iOS 503, iPadOS 58) |
| Started a sign-in (`sign_in_started`) | 2,814 (Android 1,649, iOS 1,068, iPadOS 97) |

How to read it: publishing needs a signed-in user, so **at most 1,144 people could have published** (8.7% of the
13,174). The real number is lower, by an unknown factor: sign-in is also the gate of the v1 restore, and most
people who sign in do it to restore their v1 data (122 `v1_restore_merged` events), not to post. No number
between 0 and 1,144 can be supported from this data.

Queries (run with `ph-query.mjs`):

```sql
-- every event name, 90 days (75 rows; none about reflections)
SELECT event, count() AS n, count(DISTINCT person_id) AS people, min(timestamp), max(timestamp)
FROM events WHERE timestamp > now() - INTERVAL 90 DAY GROUP BY event ORDER BY n DESC LIMIT 150

-- name search (2 rows: verse_note_created, verse_note_deleted)
SELECT event, count() AS n, count(DISTINCT person_id) AS people FROM events
WHERE timestamp > now() - INTERVAL 90 DAY
  AND (event ILIKE '%reflect%' OR event ILIKE '%post%' OR event ILIKE '%quranreflect%' OR event ILIKE '%note%' OR event ILIKE '%qf_%')
GROUP BY event ORDER BY n DESC LIMIT 60

-- sign-in and notes by platform, real people
SELECT event, properties.$os AS os, count(DISTINCT person_id) AS people, count() AS events FROM events
WHERE timestamp > now() - INTERVAL 90 DAY
  AND event IN ('sign_in_started','sign_in_succeeded','sign_in_failed','sign_in_abandoned','verse_note_created','verse_note_deleted')
  AND <REAL> GROUP BY event, os ORDER BY event, os LIMIT 50

-- signed-in people, real: 1,144
SELECT count(DISTINCT person_id) FROM events
WHERE timestamp > now() - INTERVAL 90 DAY AND event = 'sign_in_succeeded' AND <REAL> LIMIT 5

-- people who opened the app, real: 13,174 / 8,299 / 3,124
SELECT count(DISTINCT person_id), count(DISTINCT if(timestamp > now() - INTERVAL 30 DAY, person_id, NULL)),
       count(DISTINCT if(timestamp > now() - INTERVAL 7 DAY, person_id, NULL))
FROM events WHERE timestamp > now() - INTERVAL 90 DAY AND event = 'app_opened' AND <REAL> LIMIT 5
```

**Where the event would go (for option A).** `components/notes/useQariahNoteEditor.ts` knows `publishing` (a Reflection
and a signed-in user) at the save: `pushNewNoteToQf(note, {signedIn, publish}, source)` (line 96) and
`pushNoteEditToQf(...)` (line 103). `services/analytics/verseAnnotationEvents.ts` is the seam for note events: it has no
parameter for note text, so no text can leave. The new events must go after the write, and not from a restore from
Quran Foundation (the same rule as the file header). A `reflection_published` event with `source` and no text is
enough.

## #329: the notifications holdout (`local_notifications_holdout`, flag id 976784)

**Result: no result. The sample is 14 real people. The question "how to end the experiment" has nothing to read yet.**

The flag: active, created 2026-10-20, `holdout` 15% and `notify` 85%, rollout 100% of users (no condition). The arm is
a super property: `properties.notif_holdout` is `holdout`, `notify` or `unenrolled` on each later event.

People with an arm since 2026-10-20:

| Arm | Real people | Lab "people" (excluded) |
|---|---|---|
| `holdout` | 2 | 24 |
| `notify` | 12 | 124 |
| `unenrolled` | 0 | 1 |

Flag evaluations of real people: `holdout` 2, `notify` 10, and 9 evaluations with no variant yet (the flags had not
loaded).

Why so few: the engine is only in the 3.2.2 beta builds. Real people who opened the app in the last 7 days, by build
(`app_opened`):

| Build | People | With an arm |
|---|---|---|
| 1718 (3.2.1, iOS production) | 1,745 | 0 |
| 2027 (3.2.1, Android production) | 1,102 | 0 |
| 1717 (3.2.0) | 315 | 0 |
| 3506, 3371, 3402, 3490, 3358, 3369 (3.2.2 beta builds) | 7, 5, 3, 2, 2, 2 | 6, 5, 3, 2, 2, 1 |
| 3203, 2881, 2019 (3.2.2, older beta builds) | 2, 1, 1 | 0 |
| others (1705, 1713) | 3, 3 | 0 |

So about 3,160 people use production builds that have no engine, and about 21 use beta builds that have it. The experiment
reaches the production users only after the production release of 3.2.2.

What the 14 people did (real people, `notif_holdout` set):

| Arm | Opened the app | Prompted | Permission result | Scheduled | Background run | Opened a notification |
|---|---|---|---|---|---|---|
| `holdout` | 2 | 0 | 0 | 0 | 0 | 0 |
| `notify` | 11 | 2 | 2 | 3 | 2 | 0 |

Return of people (calendar days in UTC, active = `app_opened`, `Application Opened`, `Application Became Active`,
`playback_started` or `mushaf_page_opened`; a person counts only when the day of the check has data; the last day,
2026-10-26, is partial):

| Return | `holdout` | `notify` |
|---|---|---|
| Day 1 | 0 of 1 | 3 of 12 |
| Day 3 | 0 of 1 | 2 of 8 |
| Day 7 | none old enough | none old enough |

A difference between 0 of 1 and 3 of 12 is not a result. The numbers are here to show the size of the sample.

**What the production release gives (arithmetic, not data).** With about 3,100 people a week and the 15% holdout, a
production week gives about 470 holdout people and 2,650 notify people. For a day-7 return of about 30%, that sample
can show a difference of about 6 percentage points with 80% power (standard error 2.3 points; 2.8 times that). Fewer
than that is noise. Only people with consent ON are in the experiment (the others are `unenrolled`), so count on
fewer.

Queries:

```sql
-- people by arm (also lab); real = who 'real'
SELECT properties.notif_holdout AS arm, if(lab,'lab','real') AS who, count(DISTINCT person_id), count(), min(timestamp), max(timestamp)
FROM (SELECT person_id, timestamp, properties, NOT <REAL> AS lab FROM events
      WHERE timestamp > now() - INTERVAL 90 DAY AND properties.notif_holdout IS NOT NULL)
GROUP BY arm, who ORDER BY arm, who LIMIT 50

-- flag evaluations
SELECT properties.$feature_flag_response AS response, if(NOT <REAL>,'lab','real') AS who, count(DISTINCT person_id), count()
FROM events WHERE event = '$feature_flag_called' AND properties.$feature_flag = 'local_notifications_holdout'
  AND timestamp > now() - INTERVAL 90 DAY GROUP BY response, who LIMIT 50

-- funnel by arm, real
SELECT properties.notif_holdout AS arm, event, count(DISTINCT person_id), count() FROM events
WHERE timestamp > now() - INTERVAL 90 DAY AND properties.notif_holdout IS NOT NULL AND <REAL>
  AND (event LIKE 'notification_%' OR event IN ('app_opened','playback_completed','meaningful_listen'))
GROUP BY arm, event ORDER BY arm, event LIMIT 100

-- days of activity of each person, real (the return table: retention.py reads this)
SELECT toString(person_id), properties.notif_holdout AS arm, toString(toDate(timestamp)) AS day, count() FROM events
WHERE timestamp > now() - INTERVAL 30 DAY AND properties.notif_holdout IN ('holdout','notify')
  AND event IN ('app_opened','Application Opened','Application Became Active','playback_started','mushaf_page_opened')
  AND <REAL> GROUP BY person_id, arm, day ORDER BY person_id, day LIMIT 5000

-- people by build, last 7 days, with an arm
SELECT properties.$app_build, properties.$app_version, count(DISTINCT person_id),
       count(DISTINCT if(properties.notif_holdout IS NOT NULL, person_id, NULL))
FROM events WHERE timestamp > now() - INTERVAL 7 DAY AND event = 'app_opened' AND <REAL>
GROUP BY 1, 2 ORDER BY 3 DESC LIMIT 25
```

## The Cloudflare token (ops-console #16)

**Result: the `CLOUDFLARE_API_TOKEN` of `.env.local` cannot create an API token.** Only `GET` requests ran.

| Question | Call | Answer |
|---|---|---|
| What kind of token is it? | `GET /user/tokens/verify`; `GET /accounts/<id>/tokens/verify` | An **account-owned** token: the user call gives 401 "Invalid API Token", the account call gives 200, status `active`, no expiry. |
| What are its permissions? | `GET /accounts/<id>/tokens/<token id>`; `GET /user/tokens/<token id>` | 403 on both (error 9109). It cannot read its own policies. |
| Can it list the permission groups a new token may use? | `GET /accounts/<id>/tokens/permission_groups`; `GET /user/tokens/permission_groups` | 403 on both (9109). A token needs this right to create one. |
| Can it list tokens? | `GET /accounts/<id>/tokens`; `GET /user/tokens` | 403 on both (9109). |

So it has neither "Account, API Tokens, Read" nor "Edit". Creating a token needs Edit, so **it cannot make a Pages-only
token.** The proof is by the missing read right; no write call was made (a create call cannot be tried safely, because
it would make a token if it worked).

What it can read (HTTP status of a read call): Pages projects 200, Workers scripts 200, R2 buckets 200, zones 200,
Access applications 200, account details 200; account members 403. It is a broad token. So **do not use it as the
`CLOUDFLARE_API_TOKEN` secret of the pull request** (#16 asks for one permission only, "Cloudflare Pages: Edit").
A leak of a GitHub secret would give the whole account to the attacker.

The owner step (from the description of #16): My Profile, API Tokens, Create Token, Custom token, one permission
(Account, Cloudflare Pages, Edit) for the Qariah account only. Then two repository secrets: `CLOUDFLARE_API_TOKEN` and
`CLOUDFLARE_ACCOUNT_ID` (the id that `wrangler whoami` shows). The owner step is still needed: `gh secret list -R
omar-zarka/qariah-ops-console` (names only) printed no name on 2026-10-25, so the repository has no Actions secret, and
the first deploy job of the pull request would fail with "Set the repository secrets ..." (as its description says).

## D8: kill dates (Task 38; text for the controller to paste into `TECH_DEBT.md`)

Owner decision D8 (2026-10-25): review-by **2027-01-15** for the boot-splash experiment (#223) and for the three
report-only probes. `TECH_DEBT.md` is not edited in this lane. The controller pastes the text below and assigns the ids
(`#360` to `#379` are reserved for the sprint; the rows use `#36X-a`, `#36X-b` and `#36X-c` as placeholders).

**Which three probes.** The divergence audit means the three flags of `config/qariahFeatureFlags.ts` that carry
`review-by: 2027-01-15` (`seams_qariah_only.md`: "the 3 probes"; `adversarial.md`, D8): `memoryPressureProbe` (line 87),
`mainThreadWatchdog` (line 167) and `playbackHealthTelemetry` (line 180). `shell_boot_obs.md` names no probe by flag; it
calls only the splash watchdog hooks "report-only telemetry". The archived row #234 lists a fourth probe, the init-timing
probe (`AppInitializer.completedTimings`, `services/AppInitializer.ts:77`), and it has the same `review-by` comment. The
audit does not count it. The controller can add a fourth row of the same shape, or leave it out as the audit does.

### Text to append to the status cell of row #223 (the boot-splash experiment)

> **2026-10-25 (Sprint 51, owner decision D8): review-by 2027-01-15.** The root-cause analysis of 2026-10-24
> (`planning/android-anr-boot-stall-rca-2026-10-24.md`) found no difference between vc2027 and vc1717 in the share of users
> with an ANR (1.01% against 0.83%; Fisher exact test p = 0.80). The experiment has no proof of effect. **On 2027-01-15**
> read the two arms of the PostHog flag `nonblocking_splash_v2` (id 914347; `boot_risk` devices): the users with an ANR in
> each arm (Sentry, `error.type:ApplicationNotResponding`, production), `boot_splash_flag_resolved` for each arm, and the
> Play vitals user-perceived ANR rate. **If the treatment arm shows no lower ANR rate than the control arm, delete the
> experiment in one pull request:** `modules/qariah-boot-splash/`, `withNonBlockingSplash.js` and its line in
> `app.config.js`, `services/bootSplash/`, `utils/bootSplash.ts` (its import of `dismissBootOverlay`), the flag
> `nonBlockingSplash` in `config/qariahFeatureFlags.ts`, and the entry in `DIVERGENCE_LEDGER.md`. Set the PostHog flag off
> before the pull request merges. The production hotfix line (`hotfix/3.2.0-anr-splash`) still has the code: the flag
> off is its only switch, and hard-rule #16 does not ask to port the deletion to it. If the treatment arm shows a lower
> rate, item (e) (the Expo issue and the Bayaan pull request) becomes the next step. **No answer on 2027-01-15 is an
> answer: delete.** Do not move the date without a new owner decision.

### Row 1 (`memoryPressureProbe`)

```
| #36X-a | **Review or delete the memory-pressure field probe (`memoryPressureProbe`) by 2027-01-15.** A report-only probe: `services/diagnostics/memoryWatch.ts` and `modules/qariah-memory/` send a Sentry message (`onMemoryPressure`) on a device where the remote key `memoryProbe` is true (it fails closed, and applies on a later cold start). Baseline 2026-10-25 (Sentry, project qariahv2, the issues of that message): QARIAHV2-17 11,732 events, 28 users, last seen 2026-10-16 (1 event in the last 14 days); QARIAHV2-1P 38 events, 2 users; QARIAHV2-1X 128 events, 2 users, last seen 2026-09-13; QARIAHV2-1W 2 events, 1 user. **On 2027-01-15:** count the events of the last 90 days in these issues and list each fix or decision that used them. If none led to a fix or a decision, delete the probe in one pull request: the flag in `config/qariahFeatureFlags.ts`, `services/diagnostics/memoryWatch.ts` and its use in `services/diagnostics/diagnostics.ts`, `modules/qariah-memory/`, their tests, the PostHog key `memoryProbe`, and the `DIVERGENCE_LEDGER.md` entry. No answer is an answer: delete. | Owner decision D8 (2026-10-25); `review-by` comment in `config/qariahFeatureFlags.ts` (archived row #234) | Low — cleanup of Qariah-only code. | N | **OPEN — review-by 2027-01-15.** |
```

### Row 2 (`mainThreadWatchdog`)

```
| #36X-b | **Review or delete the main-thread watchdog (`mainThreadWatchdog`) by 2027-01-15.** A report-only probe: `modules/qariah-anr-watchdog/` (Android, cohort-gated, remote kill switch `{"mainThreadWatchdog": false}`) records a main-thread stall. The last 5 stalls ride on other Sentry events as the `main_thread_stalls` context, and the count rides on the next `cold_start_began` as `prev_process_main_thread_stalls`. Baseline 2026-10-25 (PostHog, real devices, 90 days): 61,046 `cold_start_began` events; 1 has the property `prev_process_watchdog_ran` (2026-10-21, the first one), and 1 (from one person) has stalls greater than 0. So the probe has hardly reported at all: the watchdog runs only for the diagnostics cohort. **On 2027-01-15:** count the `cold_start_began` events with `prev_process_main_thread_stalls > 0`, and the Sentry events with the tag `main_thread_stall_seen:true`, in the last 90 days, and list each fix or decision that used them. If none led to a fix or a decision, delete the probe in one pull request: the flag, `modules/qariah-anr-watchdog/`, `services/diagnostics/mainThreadStallCount.ts`, its use in `services/diagnostics/diagnostics.ts`, the property on `cold_start_began`, their tests and the `DIVERGENCE_LEDGER.md` entry. No answer is an answer: delete. | Owner decision D8 (2026-10-25); `review-by` comment in `config/qariahFeatureFlags.ts` (archived row #234) | Low — cleanup of Qariah-only code. | N | **OPEN — review-by 2027-01-15.** |
```

### Row 3 (`playbackHealthTelemetry`)

```
| #36X-c | **Review or delete the playback-health events (`playbackHealthTelemetry`) by 2027-01-15.** A report-only probe: `services/diagnostics/playbackHealth.ts` sends `playback_health_attempt`, `playback_health_first_audio` and `playback_health_no_audio` when the build flag and the PostHog flag `playback_health` (id 883663, active) are both on. Baseline 2026-10-25 (PostHog, real devices, 90 days): `playback_health_attempt` 68 events from 7 people, `playback_health_first_audio` 63 from 7, `playback_health_no_audio` 3 from 1 person (2026-09-23). **On 2027-01-15:** count the three events in the last 90 days, and list each fix or decision that used them. If none led to a fix or a decision, delete the probe in one pull request: the flag, `services/diagnostics/playbackHealth.ts`, its call sites, their tests, the PostHog flag `playback_health`, and the `DIVERGENCE_LEDGER.md` entry. No answer is an answer: delete. | Owner decision D8 (2026-10-25); `review-by` comment in `config/qariahFeatureFlags.ts` (archived row #234) | Low — cleanup of Qariah-only code. | N | **OPEN — review-by 2027-01-15.** |
```

How the baselines were read (2026-10-25, read only): PostHog with the `<REAL>` rule above (`cold_start_began` with
`toFloat(properties.prev_process_main_thread_stalls) > 0`; the three `playback_health_*` events by name); Sentry with the
read token (`GET /projects/qariah/qariahv2/issues/?query=memory-pressure&statsPeriod=14d`; the issues API accepts no
longer `statsPeriod` than 14 days, so the 90-day count is a task for the review day: use the events API then).
