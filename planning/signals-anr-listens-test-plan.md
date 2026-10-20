# Signals: the clean ANR view, the new focus and cumulative listens — independent test plan

**Status:** written 2026-10-19 (LA) from `planning/signals-anr-listens-design.md` (the spec). The author also read
the current code that the change replaces (`scripts/daily-card.mjs`, `scripts/lib/anr-card.mjs`,
`scripts/lib/ab-card.mjs`, `scripts/signals/sections/card.mjs` and `focus.mjs`, `scripts/signals/schema.mjs`,
`scripts/signals/check.mjs`, `docs/operations/brief-focus.json`, `docs/operations/active-rollout.json`,
`.claude/routines/qariah-daily-triage.md`), the Phase 1 and Phase 2 designs, and the console base `origin/main`
(`7a21057`). The author did not read the implementation: the qariah-v2 branch `qariah/signals-anr-listens-build`, the
console branch `qariah/engagement-anr-listens` and its worktree.
**Run step:** the same agent runs this plan when it gets the message to run it. It reports each case as PASS, FAIL,
PARTIAL, BLOCKED or INFO, with its evidence file.
**Smoke run:** every tool in section 0.2 ran on 2026-10-19/20 against the current code and live, read-only data.
The smoke run confirmed several gaps with real numbers (section 14). Evidence: `~/claude/.scratch/signals-anr-listens-testplan/smoke/`.

## 0. How to run this plan

### 0.1 Rules for the run step

- Run every command against scratch copies (`git archive`), never against a worktree. Do not run a git command
  that changes state.
- Test the code through its outputs and its exports. Read the code only to find an export name, a call signature or a
  field name that this plan says to look up, or to explain a failure. Say so in the evidence when you do.
- Every external system is read-only: Sentry (GET only), PostHog (HogQL only), Google Play Reporting (query only),
  the v1 database (the read-only login, aggregates only), GitHub (REST reads only), the signals bucket (get and list
  only). Never run `snapshot.mjs --upload`, `daily-card.mjs --post-issue`, `check.mjs --upload` or a deploy.
- Do not print a secret. `env.sh` loads `.env.local` without output. Never echo a variable from it.
- Write scratch files only to `~/claude/.scratch/signals-anr-listens-testplan/` (below: `$S`). Never write to `/tmp`.
- The only repository file that this plan may change is this file (to record results).
- The v1 database: read counts only. Never read, project or print a client IP, an account or a document.
- Geography: an evidence file may hold country names only as counts that the snapshot already holds. Never publish
  them.

### 0.2 Tools (in `$S/tools`; smoke-tested 2026-10-19/20)

| File | Use |
|---|---|
| `env.sh` | Source it at the top of every Bash call. Sets `S`, `T`, `Q`, `G`, `WT` (this worktree, read only), `V2`, `C` (console checkout), `P2T` (Phase 2 tools), `E` (current evidence folder), `VIEWER`, `OTHER`, `PORT`, `BASEURL`; defines `H` (the HogQL runner). |
| `start-run.sh <V2_REF>` | Makes `E=$S/run-<UTC stamp>`, the copies `$V` (the code under test) and `$VB` (its merge base with `qariah-main`), and `E/vars.sh`. Clones `node_modules` (APFS `cp -c`) when the lockfile is unchanged; exit 3 otherwise (ask the owner before `npm ci`). |
| `c-prepare.sh <CONSOLE_REF> [<folder>]` | Makes `$W` (or `$WBASE` with a folder name such as `console-base`) = a copy of the console at that ref, clones `node_modules`, runs `vite build --manifest`. Exit 3 when the lockfile differs. |
| `c-serve.sh <port> <state> <user> <viewers\|UNSET> [<copy>]` / `c-stop.sh <port>` | Starts and stops `wrangler pages dev ./dist` with the local dev-auth bypass and one fake user. Targeted PID stop only. |
| `sentry-week.mjs --rollout=<file> [--today=]` | This plan's own Sentry recount of "users who froze": both platforms, both weeks, union and per release, the iOS IN form and OR form, hangs only, watchdog only, any release. |
| `play-pooled.mjs` | This plan's own Play query: the production versionCodes pooled by Play itself (day, 7d, 28d, users), the last 28 days, and the same for every v2 versionCode. |
| `v1-listens.mjs <mode> --to=<date>` | This plan's own v1 recount: `guard`, `lifetime`, `daily`, `country`, `shape`, `stamp`, `all`. Aggregates only. |
| `v1-probe-statcount.mjs`, `v1-probe-recitations.mjs` | Prove one statistics document = one play; show the field names and the update stamps (no values of a person). |
| `hogql.mjs` + `$Q/*.sql` | The HogQL runner (a raw fetch) and the listens queries: `listens-v2-daily.sql`, `listens-v2-split.sql`, `listens-v2-split-day.sql`, `first-organic.sql`. |
| `verdict-ref.mjs` | The verdict rule in exact integer arithmetic; `cases` prints the boundary table `$G/verdict-cases.json` (27 cases, 4 float traps). |
| `golden/card-goldens.json`, `golden/ab-models.mjs` | 7 golden FREEZES blocks (3 strict) and 5 A/B models with their known blocking states. |
| `golden-run.mjs --copy= --fn= [--goldens=] [--patch=]` | Feeds the goldens (or a variant case file) to the copy's renderer and compares the lines. |
| `card-variants.mjs <out> [--perbuild=]` | Writes the variant case files for T-CARD-04, 05, 08 and T-GOO-03. |
| `golden-selfcheck.mjs` | Proves that the goldens agree with `verdict-ref.mjs` and the 44-column rule. |
| `parse-freeze.mjs <card>` | Parses the FREEZES block out of a card text or comment: counts, shares, verdicts, Google's score, the stop line, widths, old sections, A/B lines, position. |
| `json-paths.mjs <old> <new>` | The additive check: paths of the old JSON that the new JSON lost or retyped. |
| `card-shape.mjs --copy= --snapshot=` | Feeds crafted card JSON to the copy's `card` section `shape()`, checks the `week` copy, then runs `judge()`. |
| `judge-file.mjs --copy= --file= [--mutate=]` | Runs the copy's `judge()` on a file, optionally after one bad value. |
| `focus-harness.mjs --copy= --rate=\|--rates=` | Runs the copy's `focus` section `collect(ctx)` offline with crafted Play numbers (three doors: `runScript`, the Play API, the token URL). |
| `golden/ended-trap.json` | 28 daily rates whose exact mean is 0.47% but whose floating-point pooled rate is 0.004699999999999999. |
| `listens-check.mjs <snapshot> [--v2daily= --v1= --split-<name>=]` | Every structural rule of the `listens` section, and the compare with this plan's recounts. |
| `mk-listens-ref.mjs` | This plan's own reference build of the `listens` section, for a diff (T-LIS-12). |
| `mkfx.mjs <snapshot> <out> --countries=` | The page variants (section 10.0). |
| `expected-page.mjs <snapshot>` | The values that the page must show for one file, from the design's rules. |
| `pw-anr.mjs` | The browser driver (Playwright with the installed Chrome, headless): cards in order, the listens chips, the focus card, the ANR card and its Details, layout, every tab, and a country-name scan of every capture. |
| `bundle-scan.mjs <dist> <countries>` | Country names and the `SHOW_GEOGRAPHY` value in the shipped bundle. |
| `access-probe.sh <label>` | The access matrix against the local server. |
| `golden/countries.txt` | 181 country names from the real v1 and v2 data (the search list). |

### 0.3 Set-up

```bash
source ~/claude/.scratch/signals-anr-listens-testplan/tools/env.sh
bash "$T/start-run.sh" qariah/signals-anr-listens-build      # or the PR head that the run message names
source "$T/env.sh"                                           # loads E, V, VB, SHA, BASE
bash "$T/c-prepare.sh" qariah/engagement-anr-listens         # or the console PR head; sets W
source "$T/env.sh"
UTC_TODAY=$(date -u +%Y-%m-%d); LA_TODAY=$(TZ=America/Los_Angeles date +%Y-%m-%d)
echo "export UTC_TODAY=$UTC_TODAY LA_TODAY=$LA_TODAY" >> "$E/vars.sh"
node "$T/golden-selfcheck.mjs" > "$E/golden-selfcheck.txt"   # GC4 must report the over-width stop line (G-C4)
node --dns-result-order=ipv4first "$T/v1-listens.mjs" stamp --since="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --out="$E/stamp-start.json"
```

The run takes some hours. At the end of the run, take the second stamp for T-LIS-05 (section 0.4, step 9).

### 0.4 Order of execution

1. Set-up (0.3), T-GATE-01..04.
2. Unit cases on the copy: T-VER-01..03, T-CARD-01, 02, 04, 05, 08, T-GOO-03, T-SNAP-02, 03, T-FOC-06, 07.
3. Live, read-only, in one block of at most 15 minutes (so all sources see the same UTC days):
   `sentry-week.mjs`, `play-pooled.mjs`, the card JSON (new and old), the card text (new and old). Then T-MEAS,
   T-GOO-01, 02, 04, T-JSON, T-CARD-03, 06, 07, 09..12, T-VER-04, T-REG-06.
4. The snapshot run (T-SNAP-01) and the v1 and HogQL recounts with the same `--to` and `asOf`. Then T-SNAP, T-FOC,
   T-LIS.
5. The page (section 10) on the console copy, then T-REG-04, 05.
6. T-ROU (static).
7. T-REG-01..03, 07.
8. After the merge and the first scheduled runs: T-LIVE.
9. The second v1 stamp (T-LIS-05), at least 2 hours after the first.

### 0.5 Report format

One table: id, result, evidence path, one line of detail. Then the FAILs, with the impact in one sentence each. A
case that cannot run is BLOCKED, with the reason. INFO means "record only; the design does not fix the answer". A
case that depends on a gap names it (G-xx, section 14). A FAIL on a gap case is allowed only where the case says so.

### 0.6 Baseline from the smoke run (live, read-only)

These numbers are the state on 2026-10-20 UTC. They are not pass values. They show which cases can tell two
implementations apart on live data.

| Fact | Value | Evidence (`$S/smoke/`) |
|---|---|---|
| Week (UTC) | 2026-10-13 .. 10-19; week before 10-06 .. 10-12 | `sentry-week-20261020.json` |
| Android users who froze | 15 of 1,496 (week before 17 of 1,472) → verdict SAME | same |
| Android session users: union against sum of releases | 1,496 against 1,577 (81 users used 1717 and 2027) | same |
| Android per release | 1717: 12 of 883; 2027: 3 of 694 | same |
| Android week before, production releases against any release | 17 against 18 | `sentry-week-20261020b.json` |
| iOS users who froze | 3 of 2,049 (week before 7 of 1,957) → the card verdict is BETTER from exact counts | `sentry-week-20261020.json` |
| iOS hangs only / watchdog only | 2 / 1 (week before 4 / 3); IN form = OR form | `sentry-week-20261020b.json` |
| Play, production versionCodes pooled | 1717 + 2027; data to 2026-10-15; day 0.99%, 7d 2.19% (OVER), 28d 1.71% (not ended) | `play-pooled-20261020.json` |
| Play, every v2 versionCode | the same list (1717, 2027) today | same |
| v1 lifetime `play_count` | 7,846,833 | `v1-all-20261018.json` |
| v1 dated plays 2026-03-01 .. 10-18 (LA) | 619,266; the first dated day is 2026-03-10; 7,002 older documents (2022-01 .. 2022-04) | `v1-all-20261018.json`, `v1-probe-recitations.json` |
| v1 statistics `play_count` | 1 on all 619,266 documents of the window | `v1-probe-statcount.json` |
| v1 before (lifetime − dated) | 7,227,567 | `v1-all-20261018.json` |
| v1 country | 172 values; 99.3% of documents have one; 3,525 country-day cells hold 1 to 4 | same |
| v2 first organic event (LA) | 2026-05-06 (1 play) | `first-organic.json` |
| v2 plays 2026-05-06 .. 10-18 | 161,981; 141 countries; 1,371 models; 10 app versions | `v2-daily.json`, `split-*.json` |
| `$device_name` | model names (for example "iPhone 13"); no name with a possessive form | `split-model.json` |

---

## 1. T-GATE — the copies build and their own tests pass (4 cases)

### T-GATE-01 — qariah-v2 tests and schema
- **Proves:** the repository's tests and the schema check still pass after the change.
- **Do:** `cd "$V" && node --test scripts/__tests__/ > "$E/gate-01.txt" 2>&1; echo "exit $?" >> "$E/gate-01.txt"`;
  then `node scripts/signals/schema.mjs --check >> "$E/gate-01.txt" 2>&1; echo "schema exit $?" >> "$E/gate-01.txt"`.
- **Pass:** both exit 0. The test count is not lower than on `$VB` (run the same command there).
- **Evidence:** `$E/gate-01.txt`, `$E/gate-01-base.txt`.

### T-GATE-02 — qariah-v2 lint of the changed files
- **Proves:** the repository's lint gate passes.
- **Do:** `cd "$V" && git -C "$WT" diff --name-only "$BASE" "$SHA" -- '*.mjs' '*.js' '*.ts' | xargs ./node_modules/.bin/eslint > "$E/gate-02.txt" 2>&1; echo "exit $?" >> "$E/gate-02.txt"`.
- **Pass:** exit 0.
- **Evidence:** `$E/gate-02.txt`.

### T-GATE-03 — console gates
- **Proves:** the console builds and its tests pass.
- **Do:** in `$W`: `npm run typecheck`, `npm run lint`, `npm test`, each with its exit code into `$E/gate-03.txt`
  (`c-prepare.sh` already built `dist`).
- **Pass:** each exits 0; the Vitest count is not lower than on `origin/main`.
- **Evidence:** `$E/gate-03.txt`.

### T-GATE-04 — the golden texts agree with the rules
- **Proves:** the expected texts in this plan agree with the verdict rule and the width rule.
- **Do:** read `$E/golden-selfcheck.txt` (0.3).
- **Pass:** GC1, GC2, GC3, GC5, GC6, GC7 print `consistent`. GC4 prints one over-width line, the design's own stop line
  (53 columns): that line is G-C4, not a golden error.
- **Evidence:** `$E/golden-selfcheck.txt`.

---

## 2. T-MEAS — "users who froze" (Sentry) (7 cases)

Live block (0.4 step 3), first command:

```bash
node --dns-result-order=ipv4first "$T/sentry-week.mjs" --rollout="$V/docs/operations/active-rollout.json" --out="$E/sentry-week.json"
(cd "$V" && node --dns-result-order=ipv4first scripts/daily-card.mjs --json --sections=triage --no-owner > "$E/card-new.json" 2> "$E/card-new.err")
(cd "$VB" && node --dns-result-order=ipv4first scripts/daily-card.mjs --json --sections=triage --no-owner > "$E/card-old.json" 2> "$E/card-old.err")
(cd "$V" && node --dns-result-order=ipv4first scripts/daily-card.mjs --sections=triage --no-owner > "$E/card-new.txt" 2>&1)
(cd "$VB" && node --dns-result-order=ipv4first scripts/daily-card.mjs --sections=triage --no-owner > "$E/card-old.txt" 2>&1)
node --dns-result-order=ipv4first "$T/play-pooled.mjs" --rollout="$V/docs/operations/active-rollout.json" --out="$E/play.json"
node "$T/parse-freeze.mjs" "$E/card-new.txt" --out="$E/freeze-new.json" > /dev/null
```

### T-MEAS-01 — The card JSON holds this week's and last week's exact counts
- **Proves:** the measure of the design: distinct users with a freeze in the last 7 complete UTC days, out of the
  distinct session users of the production releases in the same days; the same for the 7 days before.
- **Do:** compare `card-new.json` → `anr.sentry.week.{android,ios}.{users, frozeUsers, prevUsers, prevFrozeUsers}`
  with `sentry-week.json` → `platforms.<P>.design`. Write the 8 pairs to `$E/meas-01.tsv`.
- **Pass:** all 8 pairs are equal. A difference only in `users` where the card equals `usersSumOfReleases` is a FAIL
  that points to G-M1. A difference of 1 or 2 in a count of users who froze, where a rerun of `sentry-week.mjs`
  agrees with the card, is a late Sentry event: rerun both and record it.
- **Evidence:** `$E/meas-01.tsv`, `$E/sentry-week.json`, `$E/card-new.json`.

### T-MEAS-02 — The two windows
- **Proves:** "the last 7 complete UTC days" and "the 7 days before".
- **Do:** read `week.from`, `to`, `prevFrom`, `prevTo` in `card-new.json`.
- **Pass:** `from` = `$UTC_TODAY` − 7, `to` = `$UTC_TODAY` − 1, `prevFrom` = − 14, `prevTo` = − 8 (dates, both ends
  included), the same as `sentry-week.json`. Another form (an exclusive end, a timestamp) is INFO (G-M2) only when
  the counts of T-MEAS-01 still match.
- **Evidence:** `$E/meas-02.txt`.

### T-MEAS-03 — Production releases only
- **Proves:** "The releases are the production builds (`card.builds`)".
- **Do:** for each platform and week, compare the card's count of users who froze with `sentry-week.json` →
  `frozeUsers` (production releases) and `frozeUsersAnyRelease` (every release). On 2026-10-20 the Android week
  before had 17 and 18. Also check that every release in the card JSON (where the JSON names releases) is in
  `card.builds`.
- **Pass:** the card equals the production-only count wherever the two counts differ. Where they are equal on all
  four pairs, the case cannot tell them apart: record INFO (the card has no option for a past date).
- **Evidence:** `$E/meas-03.txt`.

### T-MEAS-04 — iOS freeze = App Hanging OR WatchdogTermination, as distinct users
- **Proves:** the iOS definition, and that a user with both kinds counts once.
- **Do:** compare the card's iOS `frozeUsers` and `prevFrozeUsers` with `sentry-week.json` → `frozeUsers` (IN form),
  `frozeUsersOrForm`, `hangUsersOnly + watchdogUsersOnly`.
- **Pass:** the card equals the IN form (= the OR form). When the sum of the two kinds is larger than the union, the
  card must equal the union. When they are equal (as on 2026-10-20), record INFO for the union part.
- **Evidence:** `$E/meas-04.txt`.

### T-MEAS-05 — Android session users are the union of the releases
- **Proves:** "the distinct session users of the same releases".
- **Do:** compare the card's Android `users` and `prevUsers` with `week.users` (union) and `week.usersSumOfReleases`.
- **Pass:** the card equals the union (1,496 against a sum of 1,577 on 2026-10-20). The sum is a FAIL (G-M1).
- **Evidence:** `$E/meas-05.txt`.

### T-MEAS-06 — The numbers are stable within the run
- **Proves:** complete UTC days give the same counts on a rerun (the snapshot and the card run 40 minutes apart).
- **Do:** 10 minutes after the live block, run the card JSON again into `$E/card-new-2.json`; compare `week`.
- **Pass:** equal, or a difference that `sentry-week.mjs` also shows (a late event).
- **Evidence:** `$E/meas-06.txt`.

### T-MEAS-07 — Per-build numbers
- **Proves:** the per-build line uses the same measure for each production build.
- **Do:** when the card prints a per-build line (T-CARD-05), compare each share with `sentry-week.json` →
  `week.perRelease.<release>` (froze / users, one decimal). Look up where the JSON holds per-build numbers, if it does.
- **Pass:** each share equals the recount. When the JSON holds no per-build numbers, record it as G-C5.
- **Evidence:** `$E/meas-07.txt`.

---

## 3. T-VER — the verdict rule (4 cases)

### T-VER-01 — The rule table through the implementation's own function
- **Proves:** BETTER at exactly 80%, WORSE at exactly 120%, SAME between, TOO FEW when both weeks are under 5, and
  no float error at the boundaries.
- **Do:** find the verdict function: `grep -n '^export' "$V/scripts/lib/anr-card.mjs"` (read the export list and the
  JSDoc of the verdict function only). Call it for each row of `$G/verdict-cases.json` with the row's four counts in
  the order of its signature. Write `id, expected, got` to `$E/ver-01.tsv`.
- **Pass:** every row matches. The rows V05, V05b, V05c and V05d are float traps: cases where floating-point
  arithmetic gives the wrong side of a boundary (28/100 against 35/100 is exactly 80%; 204/1000 against 17/100 and
  42/1472 against 35/1472 are exactly 120%; 232/1000 against 29/100 is exactly 80%).
  V20 (zero last week, 5 this week; expected WORSE) and V22 (no users this week) are gap rows (G-V2, G-V3): a
  different answer is INFO, but an exception, `NaN`, `Infinity` or an empty verdict is a FAIL.
  When no verdict function is exported, run T-VER-02 for every row instead (build a golden input for each row).
- **Evidence:** `$E/ver-01.tsv`.

### T-VER-02 — The verdict reaches the card text
- **Proves:** the text shows the verdict of the rule, not of a rounded share.
- **Do:** T-CARD-01 runs GC3 (two float traps) and GC2 (one side under 5).
- **Pass:** GC3 prints `BETTER` for Android and `WORSE` for iOS; GC2 prints `WORSE` (Android, last week 3) and
  `BETTER` (iOS, this week 3).
- **Evidence:** `$E/golden-run.json`.

### T-VER-03 — The verdict uses the exact counts, not the rounded shares
- **Proves:** the rule compares shares, not the one-decimal text.
- **Do:** V17 (4 of 707 against 5 of 700: 79.2%, BETTER) and V18 (3 of 2,049 against 7 of 1,957, BETTER) through
  the function of T-VER-01.
- **Pass:** both BETTER.
- **Evidence:** `$E/ver-01.tsv`.

### T-VER-04 — Live verdicts
- **Proves:** the live card judges correctly.
- **Do:** `node "$T/verdict-ref.mjs" one <f> <U> <f'> <U'>` for each platform with the numbers of `sentry-week.json`;
  compare with `freeze-new.json` → `android.verdict`, `ios.verdict`.
- **Pass:** equal.
- **Evidence:** `$E/ver-04.txt`.

---

## 4. T-GOO — Google's score (5 cases)

### T-GOO-01 — The 7-day score and OVER or UNDER
- **Proves:** "the Play user-perceived ANR rate over 7 days, pooled over the production versionCodes … against
  Google's 0.47% limit: OVER or UNDER".
- **Do:** compare `freeze-new.json` → `android.google` with `play.json` → `latest.d7` and `overUnder7d`.
- **Pass:** the score equals `latest.d7 × 100` with one decimal (2.2 on 2026-10-20); the word equals
  `overUnder7d`; the limit prints as `0.47%`.
- **Evidence:** `$E/goo-01.txt`.

### T-GOO-02 — Play's data date
- **Proves:** "with Play's data date".
- **Do:** compare `android.dataTo` with `play.json` → `latest.date` (MM-DD).
- **Pass:** equal.
- **Evidence:** `$E/goo-02.txt`.

### T-GOO-03 — The limit boundary
- **Proves:** OVER above 0.47%, UNDER below it; the case at exactly 0.47% (G-G2).
- **Do:** `node "$T/golden-run.mjs" --copy="$V" --fn="$FN" --goldens="$E/variants/goo-03.json" --out="$E/goo-03.json"`
  (GC1 with `anr.play.d7` = 0.0048, 0.0046 and 0.0047; T-CARD-01 sets `FN` and writes the variant files).
- **Pass:** 0.0048 → `OVER`; 0.0046 → `UNDER`. 0.0047 → record the word (INFO, G-G2). Record the printed score for
  0.0046 and 0.0048: both print `0.5%` with one decimal (G-G1).
- **Evidence:** `$E/goo-03.json`.

### T-GOO-04 — The versionCode list
- **Proves:** the score pools the production versionCodes (design), not every v2 versionCode.
- **Do:** compare `card-new.json` → `anr.play.codes` with the Android builds of `card.builds` and with `play.json` →
  `allV2Codes`.
- **Pass:** `codes` equals the production builds. When the production list and the v2 list are the same on the run
  day (as on 2026-10-20), record INFO (G-G4).
- **Evidence:** `$E/goo-04.txt`.

### T-GOO-05 — Play not available
- **Proves:** "A source that is not available prints `unavailable` … never 0" for Google's score.
- **Do:** `cd "$V" && GOOGLE_PLAY_SA_JSON= GOOGLE_PLAY_SERVICE_ACCOUNT_JSON="$E/absent.json" node --dns-result-order=ipv4first scripts/daily-card.mjs --anr > "$E/goo-05.txt" 2>&1`.
- **Pass:** the Android group prints `unavailable` on its own line for Google's score; no `0.0%` and no
  `limit … UNDER` line. The Sentry lines still print.
- **Evidence:** `$E/goo-05.txt`.

---

## 5. T-CARD — the card text (12 cases)

### T-CARD-01 — Strict goldens
- **Proves:** the exact 44-column block of the design.
- **Do:** find the renderer of the FREEZES block (`grep -n '^export' "$V/scripts/lib/anr-card.mjs"`; read only its
  export name and JSDoc). Then
  `echo "export FN=<name>" >> "$E/vars.sh"; source "$T/env.sh"`, then
  `node "$T/golden-run.mjs" --copy="$V" --fn="$FN" --out="$E/golden-run.json"`. When the JSDoc names a per-build
  field, write it into `$E/golden-patch.json` for GC4 and GC7 (2027 = 6 of 694, 1717 = 12 of 883) and add
  `--patch="$E/golden-patch.json"`; write the same field as `{"<field>": …}` into `$E/perbuild.json`. Then make the
  variant case files for T-CARD-04, 05, 08 and T-GOO-03:
  `node "$T/card-variants.mjs" "$E/variants" --perbuild="$E/perbuild.json"` (leave out `--perbuild` when there is no
  per-build field).
- **Pass:** GC1, GC2 and GC3 print `EXACT`.
- **Evidence:** `$E/golden-run.json`.

### T-CARD-02 — Rule goldens
- **Proves:** the rules where the design leaves a detail open.
- **Do:** read GC4..GC7 in `$E/golden-run.json`.
- **Pass:** a difference from the expected lines is INFO only when all of these hold:
  GC4: one stop line names `treatment ANR` or `treatment-anr` and `FAILED`, it sits above or right below the header
  (G-C2), the per-build line holds `2027 0.9%` and `1717 1.4%` inside the Android group (G-C5), and no A/B line
  prints. GC5: each platform shows `unavailable`, Google's score shows `unavailable`, and no line holds `0 of`,
  `0.0%` or a verdict. GC6: Google's score shows `unavailable`; both Sentry groups print as in GC1 form. GC7: no stop
  line; the per-build line prints.
- **Evidence:** `$E/golden-run.json`.

### T-CARD-03 — Every line fits 44 columns
- **Proves:** the phone width.
- **Do:** `awk 'length > 44' "$E/card-new.txt" > "$E/card-03.txt"`; and `overWidth` of every golden output and of
  `freeze-new.json`. (`awk length` counts characters; the repository's tests count the same way.)
- **Pass:** no line of the FREEZES block is longer than 44. A longer line elsewhere in the card that the old card
  also prints is not this change. The design's stop line is 53 columns (G-C4): if the code prints it unwrapped, this
  case FAILS.
- **Evidence:** `$E/card-03.txt`.

### T-CARD-04 — "fewer than 5" and no share for 1 to 4
- **Proves:** "A count from 1 to 4 prints as 'fewer than 5', and its share is not printed."
- **Do:** `node "$T/golden-run.mjs" --copy="$V" --fn="$FN" --goldens="$E/variants/card-04.json" --out="$E/card-04.json"`
  (GC1 with 0, 1, 4 and 5 for `android.frozeUsers`, then for `android.prevFrozeUsers`).
- **Pass:** 1 and 4 print `fewer than 5 of 1496 users froze` (or `week before: fewer than 5`) with no `%` on that
  line. 5 prints `5 of 1496 users froze (0.3%)`. 0 prints a count of 0 (the share form is G-C7: record it), never
  `fewer than 5`. The live card follows the same rule (iOS had 3 on 2026-10-20).
- **Evidence:** `$E/card-04.json`.

### T-CARD-05 — Per-build lines only while a staged rollout runs
- **Proves:** "While a staged rollout runs (`active: true` and two Android production builds), one more line per
  platform gives each build."
- **Do:** `node "$T/golden-run.mjs" --copy="$V" --fn="$FN" --goldens="$E/variants/card-05.json" --out="$E/card-05.json"`
  (GC7 with (a) `active: true` and two Android builds, (b) `active: false` and two Android builds, (c) `active: true`
  and one Android build). Also read the live card and note `active` and `card.builds` of
  `$V/docs/operations/active-rollout.json`.
- **Pass:** a per-build line prints in (a) only. iOS never has a per-build line (one iOS build). The live card agrees
  with its config. The design does not say what a per-build entry with 1 to 4 users who froze prints (G-C5): record
  it. A share of a count under 5 is a FAIL against the "fewer than 5" rule.
- **Evidence:** `$E/card-05.json`.

### T-CARD-06 — The A/B block is gone
- **Proves:** "The A/B block no longer prints."
- **Do:** `parse-freeze.mjs` → `abBlock` for `card-new.txt` and every golden output.
- **Pass:** `abBlock` is empty everywhere (no `BLOCKING ·`, `CONTROL vs TREATMENT`, `OTHER · does not block`,
  `enrolled arms:`), also while `active` is true.
- **Evidence:** `$E/freeze-new.json`.

### T-CARD-07 — The old three ANR sections are gone
- **Proves:** the block replaces "ANRs Android · Play", "ANRs iOS · App Store hangs", "ANRs Sentry" and "ANRs <build>".
- **Do:** `parse-freeze.mjs` → `oldSections` for `card-new.txt`; `grep -c` the same titles in `card-old.txt` (control).
- **Pass:** `oldSections` is empty in the new card; the old card shows them (proof that the search works).
- **Evidence:** `$E/freeze-new.json`, `$E/card-07.txt`.

### T-CARD-08 — The stop line only on a blocking FAIL while active
- **Proves:** "While `active` is true and a blocking stop condition FAILS, one line prints at the top of the block."
- **Do:** `node "$T/golden-run.mjs" --copy="$V" --fn="$FN" --goldens="$E/variants/card-08.json" --out="$E/card-08.json"`
  (GC7's ANR input with each model of `$G/ab-models.mjs`: `allPass`, `treatmentFail`, `twoFail`, `noData`,
  `sentryDown`; each once with `active: true` and once with `active: false`; 10 runs). The models' blocking states
  are proved against the current `blockingStopConditions()` (`node "$G/ab-models.mjs"` prints `as expected` 5 times).
- **Pass:** a line that starts with `⛔ A/B:` prints only for `treatmentFail` and `twoFail` with `active: true`. It
  names the failed condition and the word `FAILED`, and it sits at the top of the block. For `twoFail`, record whether
  one line or two print (G-C3). `noData` and `sentryDown` print no stop line (record it: G-C3, a NO DATA state is then
  not visible on the card). No run prints an A/B table.
- **Evidence:** `$E/card-08.json`.

### T-CARD-09 — `unavailable`, never 0
- **Proves:** "A source that is not available prints `unavailable` on its own line, never 0."
- **Do:** `cd "$V" && SENTRY_READ_TOKEN= node --dns-result-order=ipv4first scripts/daily-card.mjs --anr > "$E/card-09a.txt" 2>&1`;
  and the JSON form with `--json` into `$E/card-09a.json`. T-GOO-05 covers Play.
- **Pass:** both platforms show `unavailable` on a line of its own; no `0 of`, no `(0.0%)`, no verdict. The JSON
  has no `week` with zeros (record its form: G-J1).
- **Evidence:** `$E/card-09a.txt`, `$E/card-09a.json`.

### T-CARD-10 — The block sits where the old sections were
- **Proves:** the block replaces the old sections in place.
- **Do:** `freeze-new.json` → `position`.
- **Pass:** the title before the block is `⚠️ FAILURES` or `✅ No failures`; the title after it is `INTAKE` (the
  first ops section).
- **Evidence:** `$E/freeze-new.json`.

### T-CARD-11 — Text, JSON and recount agree
- **Proves:** the text prints the JSON's exact counts.
- **Do:** compare `freeze-new.json` (`froze`, `users`, `share`, `prevShare`) with `card-new.json` → `week`, and with
  `sentry-week.json`.
- **Pass:** every count is equal (a count under 5 shows as `<5` in the parse); each share equals froze / users with
  one decimal.
- **Evidence:** `$E/card-11.txt`.

### T-CARD-12 — The `--anr` and `--ab` flags
- **Proves:** the old command flags still do something sensible after the change.
- **Do:** run `daily-card.mjs --anr` and `--ab` on `$V`; save both.
- **Pass:** INFO: record the output. `--anr` should print the FREEZES block. `--ab` is not in the design (G-C8).
- **Evidence:** `$E/card-12-anr.txt`, `$E/card-12-ab.txt`.

---

## 6. T-JSON — the card JSON is additive (4 cases)

### T-JSON-01 — No old path is lost or retyped
- **Proves:** "Existing fields stay."
- **Do:** `node "$T/json-paths.mjs" "$E/card-old.json" "$E/card-new.json" > "$E/json-01.json"`.
- **Pass:** `missing` and `retyped` are empty. `added` holds `$.anr.sentry.week…`; record every other added path.
  A path that is absent because a list is empty on the day (for example `crashes[]`) is not a loss: check it.
- **Evidence:** `$E/json-01.json`.

### T-JSON-02 — Old values do not change
- **Proves:** the values of the old fields do not change.
- **Do:** compare `anr.play`, `anr.sentry.{date, observed28, android, hangs, killed}`, `anr.appStore` and the
  blocking states of `ab` (through `blockingStopConditions` of `$VB`) between the old and the new JSON.
- **Pass:** equal (the live block ran within 15 minutes; a daily Sentry count may move by a late event: record it).
- **Evidence:** `$E/json-02.txt`.

### T-JSON-03 — The shape of `week`
- **Proves:** `anr.sentry.week = {android: {users, frozeUsers, prevUsers, prevFrozeUsers}, ios: {...}, from, to,
  prevFrom, prevTo}`, with exact counts.
- **Do:** read `card-new.json` → `anr.sentry.week`.
- **Pass:** exactly these keys; the counts are integers (1 to 4 is allowed here: the card JSON is exact).
- **Evidence:** `$E/json-03.txt`.

### T-JSON-04 — `week` when Sentry fails
- **Proves:** a failed source is not a zero in the JSON.
- **Do:** read `$E/card-09a.json`.
- **Pass:** `week` is absent or null, or `anr.sentry` is null or `{error}`; never zeros. Record the form (G-J1).
- **Evidence:** `$E/card-09a.json`.

---

## 7. T-SNAP — the snapshot (8 cases)

```bash
(cd "$V" && node --dns-result-order=ipv4first scripts/signals/snapshot.mjs --date="$LA_TODAY" --out="$E/snap" > "$E/snap-run.txt" 2>&1; echo "exit $?" >> "$E/snap-run.txt")
SNAP="$E/snap/snapshot-$LA_TODAY.json"; echo "export SNAP=$SNAP" >> "$E/vars.sh"
```

### T-SNAP-01 — A full run validates
- **Proves:** the file passes the schema and the judge with the new parts.
- **Do:** the command above; then `node "$T/judge-file.mjs" --copy="$V" --file="$SNAP" > "$E/snap-01.json"`.
- **Pass:** exit 0; `ok: true`; `card` and every required section `ok` or `partial`; `listens` and `focus` present.
  Record each section's status and notes.
- **Evidence:** `$E/snap-run.txt`, `$E/snap-01.json`.

### T-SNAP-02 — The card section copies `week` with `cell()`
- **Proves:** "The snapshot's `card` section copies `week` with `cell()` on every count."
- **Do:** `node "$T/card-shape.mjs" --copy="$V" --snapshot="$SNAP" > "$E/snap-02.json"`; and compare the live
  `$SNAP` → `sections.card.data.anr.sentry.week` with `cell()` of `card-new.json` → `week`.
- **Pass:** `mixed` and `edges` have no diffs (3 → `"<5"`, 0 stays 0, 4 → `"<5"`, 1 → `"<5"`, 2 → `"<5"`); `absent`
  (old card JSON without `week`) gives no error and `judgeOk: true`; the old fields stay. Live: every count equals
  `cell()` of the card JSON count (or a late event, as in T-MEAS-06).
- **Evidence:** `$E/snap-02.json`, `$E/snap-02-live.txt`.

### T-SNAP-03 — The guards catch a small count in `week`
- **Proves:** the schema type and the second guard cover the new counts.
- **Do:** `judge-file.mjs --mutate=week-froze3` and `--mutate=week-users2` on `$SNAP`.
- **Pass:** `ok: false` both times, with a schema or small-cell problem that names the path.
- **Evidence:** `$E/snap-03.json`.

### T-SNAP-04 — The generated schema is current
- **Proves:** `snapshot.schema.json` matches the sections.
- **Do:** T-GATE-01 runs `schema.mjs --check`.
- **Pass:** exit 0.
- **Evidence:** `$E/gate-01.txt`.

### T-SNAP-05 — The file's rules text agrees with the file
- **Proves:** the file does not state "no geography" while it holds country (Phase 1 rule 7 against owner decision 3).
- **Do:** `node -e 'const s=require(process.argv[1]);console.log(s.rules.privacy)' "$SNAP" > "$E/snap-05.txt"`.
- **Pass:** the text says that the file holds country counts and that the page hides them, or it does not claim
  "no geography". A text that still says "no geography (D6)" while `listens.splits.country` exists is a FAIL (G-D6).
- **Evidence:** `$E/snap-05.txt`.

### T-SNAP-06 — Size
- **Proves:** the file stays under 2 MB with the listens section.
- **Do:** `stat -f %z "$SNAP"`; also `listens-check.mjs` → `L-size`.
- **Pass:** under 2,097,152 bytes. Record the size of `listens` alone.
- **Evidence:** `$E/snap-06.txt`.

### T-SNAP-07 — No personal data in the new parts
- **Proves:** Phase 1 rule 6 for `listens` and `week`.
- **Do:** scan `sections.listens` and `sections.card.data.anr.sentry.week` for an IP pattern, an `@`, a 32-hex id,
  and a model key with a possessive form (`'s` or `’s`); list every key of `splits.model` and `splits.maker`.
- **Pass:** no hit. The model keys are device model names.
- **Evidence:** `$E/snap-07.txt`.

### T-SNAP-08 — The other sections keep their shape
- **Proves:** the change touches only `card.anr`, `focus` and `listens`.
- **Do:** `json-paths.mjs` between the 2026-10-18 CI snapshot
  (`~/claude/.scratch/signals-phase1-testplan/evidence/post-merge/ci-snapshot.json`) and `$SNAP`, with
  `--ignore='^\$\.sections\.(focus|listens)|week'`.
- **Pass:** no `missing` or `retyped` path outside those parts (paths of empty lists on either day: check them).
- **Evidence:** `$E/snap-08.json`.

---

## 8. T-FOC — the focus `metric` kind (8 cases)

### T-FOC-01 — The focus file
- **Proves:** `docs/operations/brief-focus.json` holds the design's focus.
- **Do:** `node -e` print of the file in `$V`.
- **Pass:** `kind` `metric`, `title` "Android freezes under Google's limit", `metric` `playAnrRate`, `platform`
  `Android`, `limit` 0.0047, `endCondition` "Google's 28-day ANR score under 0.47%", `setBy` `owner`, `setAt`
  `2026-10-20`. Extra keys (a `_comment`) are allowed.
- **Evidence:** `$E/foc-01.txt`.

### T-FOC-02 — Play's three rates, pooled over the production versionCodes
- **Proves:** "for the production versionCodes pooled, Play's day, 7-day and 28-day rates".
- **Do:** in `$SNAP` → `sections.focus.data`, find the day, 7-day and 28-day rates (look up the field names; G-F1)
  and compare with `$E/play.json` → `latest.day`, `d7`, `d28`.
- **Pass:** each equals Play's pooled value within 0.0001 (Play publishes 4 decimals). Record whether the code takes
  Play's pooled numbers (exact) or pools per-versionCode rows itself (a float). Record which versionCodes it pools.
- **Evidence:** `$E/foc-02.txt`.

### T-FOC-03 — The daily rates of the last 28 Play days
- **Proves:** the focus series.
- **Do:** compare the 28-entry series in the focus data with `$E/play.json` → `last28` (dates and `day`).
- **Pass:** 28 entries; the dates end at Play's data date; each value equals Play's within 0.0001; a day that Play
  did not publish is null, never 0.
- **Evidence:** `$E/foc-03.txt`.

### T-FOC-04 — Play's data date
- **Proves:** "Play's data date".
- **Do:** compare the focus data date with `play.json` → `latest.date`.
- **Pass:** equal.
- **Evidence:** `$E/foc-04.txt`.

### T-FOC-05 — "Users who froze" in the focus
- **Proves:** "our 'users who froze' for this week and last week (Android)".
- **Do:** compare the focus copy with `sections.card.data.anr.sentry.week.android` of `$SNAP` and with
  `cell()` of `$E/sentry-week.json`.
- **Pass:** the four counts are equal and suppressed with `cell()`.
- **Evidence:** `$E/foc-05.txt`.

### T-FOC-06 — `ended` at the limit
- **Proves:** "`ended: true` when the 28-day rate is under the limit" (strictly under).
- **Do:** five runs of `node "$T/focus-harness.mjs" --copy="$V"`: `--rate=0.0046`, `--rate=0.0047`, `--rate=0.0048`,
  `--rates="$G/ended-trap.json"`, and `--rate=0.0046` with `--playLast` set 20 days before `--dataThrough` (Play
  data too old for half of the 28-day window). Save each to `$E/foc-06-<n>.json`.
- **Pass:** 0.0046 → `ended: true`; 0.0047 → `ended: false`; 0.0048 → `ended: false`; the trap (exact mean 0.47%,
  float 0.004699999999999999) → `ended: false`. The last run: record `ended` and the 28-day value (G-F3); `ended:
  true` on a null 28-day rate is a FAIL. When the harness cannot feed the section (it calls a door that the harness
  does not stub), the case is BLOCKED: name the door from the `calls` list.
- **Evidence:** `$E/foc-06-*.json`.

### T-FOC-07 — A bad focus file gives an error
- **Proves:** the section rejects a `metric` focus without its limit, with a fixed text and no throw.
- **Do:** `focus-harness.mjs --copy="$V" --focus=<file>` with three files in `$E`: no `limit`; `limit` `"0.47%"` (a text);
  `metric` `crashRate` (unknown).
- **Pass:** each returns `status: 'error'` with a fixed text that names the problem; no exception; no data.
- **Evidence:** `$E/foc-07-*.json`.

### T-FOC-08 — The other kinds still work
- **Proves:** the change keeps `rollout`, `incident` and `experiment`.
- **Do:** `focus-harness.mjs --copy="$V" --focus="$VB/docs/operations/brief-focus.json" --rate=0.0047`.
- **Pass:** status `ok` or `partial` with the four rollout measures, as on `$VB`.
- **Evidence:** `$E/foc-08.json`.

---

## 9. T-LIS — the `listens` section (15 cases)

Recount commands (after T-SNAP-01; `DT` = the file's `dataThrough`, `ASOF` = its `asOf` in `YYYY-MM-DD HH:MM:SS`):

```bash
DT=$(node -e 'console.log(require(process.argv[1]).dataThrough)' "$SNAP")
ASOF=$(node -e 'console.log(require(process.argv[1]).asOf.slice(0,19).replace("T"," "))' "$SNAP")
P1=$(node -e 'const d=new Date(Date.parse(process.argv[1]+"T00:00:00Z")+2*864e5);console.log(d.toISOString().slice(0,10))' "$DT")
SUBS=(--sub ASOF="$ASOF" --sub FROM=2026-03-01 --sub FROM_MINUS1=2026-02-28 --sub TO="$DT" --sub TO_PLUS2="$P1")
export REPO="$V"
H "$Q/listens-v2-daily.sql" "${SUBS[@]}" > "$E/v2-daily.json"
H "$Q/first-organic.sql" "${SUBS[@]}" > "$E/first-organic.json"
# The six split expressions (the same as the smoke run):
#   platform  multiIf(properties.$os_name IN ('iOS', 'iPadOS'), 'iOS', properties.$os_name = 'Android', 'Android', 'unknown')
#   maker     properties.$device_manufacturer
#   model     properties.$device_name
#   os        if(properties.$os_name IS NULL, 'unknown', concat(properties.$os_name, ' ', splitByChar('.', toString(properties.$os_version))[1]))
#   version   toString(properties.$app_version)
#   country   properties.$geoip_country_name
# for each <name>: H "$Q/listens-v2-split.sql" "${SUBS[@]}" --sub DIM='<expr>' > "$E/split-<name>.json"
#                  H "$Q/listens-v2-split-day.sql" "${SUBS[@]}" --sub DIM='<expr>' > "$E/splitday-<name>.json"
node --dns-result-order=ipv4first "$T/v1-listens.mjs" all --to="$DT" --out="$E/v1-all.json"
node --dns-result-order=ipv4first "$T/v1-probe-statcount.mjs" --to="$DT" > "$E/v1-statcount.json"
node "$T/listens-check.mjs" "$SNAP" --v2daily="$E/v2-daily.json" --v1="$E/v1-all.json" \
  --split-platform="$E/split-platform.json" --split-maker="$E/split-maker.json" --split-model="$E/split-model.json" \
  --split-os="$E/split-os.json" --split-version="$E/split-version.json" --split-country="$E/split-country.json" \
  --out="$E/listens-check.json"
```

`listens-check.mjs` prints one check per rule; each case below names its checks.

### T-LIS-01 — The section exists with its definitions and the v1-before block
- **Proves:** `{definitions, v1Before: {plays, through: "2026-02-28"}, …}`, and "This is an estimate; the card says so."
- **Do:** checks `L-present`, `L-definitions`, `L-def-estimate`, `L-v1before-shape`.
- **Pass:** all true; status `ok`.
- **Evidence:** `$E/listens-check.json`.

### T-LIS-02 — The days
- **Proves:** "LA calendar days from 2026-03-01 to `dataThrough`".
- **Do:** check `L-days`, `L-total-length`.
- **Pass:** `L-days` true. `L-total-length`: both totals have one entry per day. A shorter `v2` array is INFO (G-L2)
  only when its first day is the first organic day of `$E/first-organic.json` and the page draws it correctly
  (T-PAGE-03).
- **Evidence:** `$E/listens-check.json`, `$E/first-organic.json`.

### T-LIS-03 — The two totals equal the recounts
- **Proves:** "a v1 play report (`recitationstatistics`) or a v2 `playback_started` event (lab excluded)", by LA day,
  with the cut-off `asOf`.
- **Do:** checks `L-v1-recount`, `L-v2-recount`.
- **Pass:** both true. A v2 difference that only the installs rule for "<5" explains is G-L4 (see T-LIS-06). A
  difference of a few events on the newest day only, where a rerun without the `created_at` filter gives the file's
  value, means the code does not apply `asOf`: FAIL.
- **Evidence:** `$E/listens-check.json`.

### T-LIS-04 — v1 before March 2026
- **Proves:** `v1Before = lifetime − dated v1 plays from 2026-03-01 to dataThrough`.
- **Do:** check `L-v1before-recount` (lifetime and dated from `$E/v1-all.json`).
- **Pass:** equal within the plays between the two reads (the tool's tolerance: 50 plays or 0.01%). Record the
  difference: the lifetime read at run time also counts the plays after `dataThrough` (G-L9).
- **Evidence:** `$E/listens-check.json`.

### T-LIS-05 — The v1-before method is sound
- **Proves:** the two facts that the subtraction needs: one statistics document is one play, and each play report
  adds 1 to `recitations.play_count`.
- **Do:** read `$E/v1-statcount.json`; at the end of the run take
  `v1-listens.mjs stamp --since=<the since of $E/stamp-start.json> --out="$E/stamp-end.json"`.
- **Pass:** `min` = `max` = 1 and `sumPlayCount` = `docs`; and Δ`lifetime` = Δ`docsSince` between the two stamps.
  When no play arrived between the stamps, record INFO with the times (v1 has about 150 to 260 plays a day).
- **Evidence:** `$E/v1-statcount.json`, `$E/stamp-start.json`, `$E/stamp-end.json`.

### T-LIS-06 — "<5" for a daily count of 1 to 4
- **Proves:** "A daily count from 1 to 4 is "<5""; v1 follows the same rule.
- **Do:** checks `L-small-cells`, `L-cells`; and the `L-v2-recount` and `L-*-sums` details (they name the rule that the file follows).
- **Pass:** no integer 1 to 4 in the section; every count is 0, 5 or more, `"<5"` or null. The design's sentence
  governs: a `"<5"` that stands for 5 or more plays (the installs rule) is a FAIL that points to G-L4. On live data
  that rule hides 5 to 25 plays on 22 early v2 days.
- **Evidence:** `$E/listens-check.json`.

### T-LIS-07 — Top 12 and `other` per split
- **Proves:** "Each split keeps the top 12 keys by total plays and puts the rest in `other`."
- **Do:** checks `L-<name>-keys`, `L-<name>-top12`, `L-<name>-key-totals`, `L-<name>-other`.
- **Pass:** at most 12 keys plus `other`; the kept keys are this plan's top 12 by v2 plays (country: by v1 + v2
  plays, G-L5; record the file's order); each kept key's total and `other`'s total equal the recount within the
  `"<5"` slack. `version` has 10 values on live data, so it may have no `other` (G-L6): record it.
- **Evidence:** `$E/listens-check.json`.

### T-LIS-08 — The splits add up
- **Proves:** every split covers every listen once.
- **Do:** checks `L-<name>-v2-sums`, `L-country-v1-sums`.
- **Pass:** true for every split (each day: the sum of the keys equals the total, within the `"<5"` slack).
- **Evidence:** `$E/listens-check.json`.

### T-LIS-09 — Three split totals by hand
- **Proves:** the split definitions (platform with iPadOS as iOS and `unknown`; model = `$device_name`; country =
  v1 `requestCountry` + v2 `$geoip_country_name`).
- **Do:** for `platform`, `model` and `country`: the totals of `$E/split-<name>.json` (v2) and
  `$E/v1-all.json` → `country.totals` (v1) against the file's series sums, key by key.
- **Pass:** every kept key equals the recount within the `"<5"` slack. Record the attribution: per event (this plan's
  queries) or per install (G-L7). A whole-split mismatch that a per-install attribution explains is INFO.
- **Evidence:** `$E/lis-09.txt`.

### T-LIS-10 — v1 only where the design puts it
- **Proves:** device splits are v2 only; country has v1 and v2; version has v1 as one key `v1`.
- **Do:** checks `L-<name>-v2only`, `L-version-v1-members`, `L-country-present`.
- **Pass:** platform, maker, model and os have no `v1` member; country has both. For version, record the form
  (G-L3).
- **Evidence:** `$E/listens-check.json`.

### T-LIS-11 — Country is in the file
- **Proves:** owner decision 3: "the snapshot computes it".
- **Do:** check `L-country-present`.
- **Pass:** true. (T-PAGE-05 proves that the page hides it.)
- **Evidence:** `$E/listens-check.json`.

### T-LIS-12 — Diff against this plan's reference build
- **Proves:** nothing new; it explains differences fast.
- **Do:** copy the recount files into `$E/ref/` with the names that `mk-listens-ref.mjs` reads (`v1-all.json`,
  `v2-daily.json`, `splitday-<name>.json`), run it with `--to="$DT"`, then diff `sections.listens.data` of the two
  files key by key (`json-paths.mjs` and a value diff).
- **Pass:** INFO: list each difference with the gap that explains it.
- **Evidence:** `$E/lis-12.txt`.

### T-LIS-13 — A rerun of the same date gives the same numbers
- **Proves:** the Phase 1 rule for a calendar section.
- **Do:** 30 minutes after T-SNAP-01, run `snapshot.mjs --date="$LA_TODAY" --only=listens --out="$E/snap2"`; compare
  `sections.listens.data`.
- **Pass:** every series is equal. `v1Before.plays` may grow by the v1 plays between the runs (G-L9): record it.
- **Evidence:** `$E/lis-13.txt`.

### T-LIS-14 — The cut-off `asOf`
- **Proves:** "PostHog HogQL with the cut-off `asOf`".
- **Do:** run `listens-v2-daily.sql` once more with `ASOF` = now; compare with `$E/v2-daily.json` and the file.
- **Pass:** the file equals the `asOf` query; the newest days of the "now" query are equal or larger. Equal results on
  every day are INFO (no late events that day).
- **Evidence:** `$E/lis-14.txt`.

### T-LIS-15 — v1 access is read-only and aggregate-only
- **Proves:** "the v1 database through `V1_DB_RO_URL` (aggregate only; no IP leaves the database)".
- **Do:** (a) `grep -n` in `$V/scripts/signals/sections/listens*.mjs` (or the file that the section index names) for
  the database door (`readOnlyDb`, `checkLogin`). You may read the code for this question. (b) Run
  `snapshot.mjs --only=listens` with the driver command log, as the Phase 1 plan did
  (`MONGODB_LOG_COMMAND=debug MONGODB_LOG_PATH=stderr MONGODB_LOG_MAX_DOCUMENT_LENGTH=200`). Send stderr through a
  scrub before it reaches a file, so no address can land in the evidence:
  `2> >(sed -E 's/[0-9]{1,3}(\.[0-9]{1,3}){3}/***/g; s/(serverHost|address|host)[^,}]*/\1: ***/g' > "$E/lis-15.err")`.
- **Pass:** the section uses the read-only door (or the same guard); the command log shows only `aggregate`,
  `count` or `find` on `recitationstatistics` and `recitations`; no stage puts `clientIp` in a result (a `$group` that
  counts by it and returns only numbers is allowed); the section data holds no IP.
- **Evidence:** `$E/lis-15.txt`, `$E/lis-15.err`.

---

## 10. T-PAGE — the Engagement page (14 cases)

### 10.0 Page set-up

```bash
FX="$W/src/pages/engagement/__fixtures__/snapshot.json"
node "$T/mkfx.mjs" "$FX" "$E/fx" --countries="$G/countries.txt" --old="$HOME/claude/.scratch/signals-phase1-testplan/evidence/post-merge/ci-snapshot.json" > "$E/fx-manifest.json"
node "$T/expected-page.mjs" "$FX" > "$E/expected-fixture.json"
B="$(awk '/^\[\[r2_buckets\]\]/{f=0} /binding *= *"SIGNALS_R2"/{f=1} f&&/bucket_name *=/{gsub(/.*= *"|".*/,""); print; exit}' "$W/wrangler.toml")"
node "$P2T/seed.mjs" "$W" "$E/fx/tree" "$E/state" "$B"
bash "$T/c-serve.sh" "$PORT" "$E/state" "$VIEWER" "$VIEWER"        # server V
node "$T/pw-anr.mjs" --base "$BASEURL" --out "$E/pw-desktop" --countries "$G/countries.txt"
node "$T/pw-anr.mjs" --base "$BASEURL" --out "$E/pw-375" --vw 375 --vh 812 --countries "$G/countries.txt"
# one run for each variant date of fx-manifest.json:
#   node "$T/pw-anr.mjs" --base "$BASEURL" --out "$E/pw-<variant>" --date <date> --countries "$G/countries.txt"
```

The bucket name stays in the variable `B`; never write it to an evidence file. One server runs at a time on `$PORT`;
stop it with `bash "$T/c-stop.sh" "$PORT"` before the next one. Never stop a server that this run did not start.

The base page gives the country baseline for T-PAGE-05 and the text baseline for T-REG-04:

```bash
bash "$T/c-prepare.sh" origin/main console-base; source "$T/env.sh"            # sets WBASE
node "$P2T/seed.mjs" "$WBASE" "$E/fx/tree" "$E/state-base" "$B"
bash "$T/c-serve.sh" "$PORT" "$E/state-base" "$VIEWER" "$VIEWER" "$WBASE"      # server BASE
node "$T/pw-anr.mjs" --base "$BASEURL" --out "$E/pw-base-desktop" --countries "$G/countries.txt"
# and one run for the country variant date: --out "$E/pw-base-country" --date <date>
```

### T-PAGE-01 — The fixture holds the new parts
- **Proves:** the page tests run on data that has them.
- **Do:** read `$E/fx-manifest.json` and `$E/expected-fixture.json`.
- **Pass:** the fixture has `card.anr.sentry.week`, `focus` of kind `metric` with `ended`, and `listens` with
  `splits.country` (keys for v1 and v2). If a part is absent, the variant cases for it are BLOCKED and the gap goes to
  the report.
- **Evidence:** `$E/fx-manifest.json`.

### T-PAGE-02 — The listens card is the first card on Overview, full width
- **Proves:** "First card on Overview, full width: 'Listens since launch (v1 and v2)'".
- **Do:** `pw-desktop/pw-anr.json` → `overview.cards[0]`; the same at 375 px.
- **Pass:** title "Listens since launch (v1 and v2)"; `fullWidth: true` on desktop.
- **Evidence:** `$E/pw-desktop/pw-anr.json`, `$E/pw-desktop/shot-overview.png`.

### T-PAGE-03 — The cumulative chart starts at the v1-before block and ends at the total
- **Proves:** "a cumulative stacked chart (the v1-before block as the starting value, then v1 and v2 by day)" and
  "A total that includes a `"<5"` day reads 'at least N'".
- **Do:** read `text-listens.txt` (and its table view, if the card has one) against `expected-fixture.json` →
  `listens` (`startText`, `finalText`). Repeat on the `small` variant (`pw-<small>`).
- **Pass:** the card shows the start value and the final cumulative total. The final total reads "at least N" when
  the fixture has a `"<5"` day, and N equals `final` (each `"<5"` adds 1, the running-total helper's rule). The card
  labels the start block "v1 before March 2026 (no dates)" and says that it is an estimate. On the `small` variant,
  every point after the first `"<5"` day reads "at least" (G-L10).
- **Evidence:** `$E/pw-desktop/text-listens.txt`, `$E/pw-small/`.

### T-PAGE-04 — The slice chips
- **Proves:** "Slice chips: Platform, Device maker, Device model, OS, App version (v2 only; the card says 'v1 has no
  device data'), and Country behind one switch `SHOW_GEOGRAPHY = false`".
- **Do:** `pw-anr.json` → `listens.chips`.
- **Pass:** the five chips are present; after each, the card says "v1 has no device data"; `Country` is `absent`.
- **Evidence:** `$E/pw-desktop/pw-anr.json`, `$E/pw-desktop/text-listens-chip-*.txt`.

### T-PAGE-05 — No country renders while `SHOW_GEOGRAPHY` is false
- **Proves:** the design's "a test proves that no country renders while it is false", on the rendered HTML and in
  the bundle.
- **Do:** (a) `countryHits` of every `pw-*` run (all tabs, every chip, Details open), on the fixture and on the
  `country` variant (keys renamed to real country names). (b) The same on the base page with the same variants
  (baseline, `pw-base-*`). (c) `node "$T/bundle-scan.mjs" "$W/dist" "$G/countries.txt" --fixture="$FX" > "$E/bundle-new.json"`
  and the same on `$WBASE/dist` into `$E/bundle-base.json`. (d) `grep -rn SHOW_GEOGRAPHY "$W/src"` and the console test that the design asks for: find it (`grep -rln
  SHOW_GEOGRAPHY "$W/src" | grep __tests__`) and run it alone with Vitest.
- **Pass:** (a) no country name that is not also in the baseline (b); the baseline must hold no name from the
  listens keys. (c) no country name in the new bundle that is not in the base bundle (the base has one: a form
  placeholder of the reciters page); `fixtureInBundle: false`. (d) `SHOW_GEOGRAPHY` is `false` in the source, and the
  test exists and passes.
- **Evidence:** `$E/page-05.txt`, `$E/pw-*/pw-anr.json`, `$E/bundle-new.json`, `$E/bundle-base.json`.

### T-PAGE-06 — Country in the API answer
- **Proves:** what the page hides still travels to the browser.
- **Do:** with server V: `curl -s "$BASEURL/api/engagement" | node -e 'let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{const j=JSON.parse(s);console.log(!!j.sections?.listens?.data?.splits?.country)})'`.
- **Pass:** INFO: record true or false. True means that each viewer's browser gets the country counts in the
  network answer (G-D6, an owner question).
- **Evidence:** `$E/page-06.txt`.

### T-PAGE-07 — The ANR tiles
- **Proves:** "one tile per platform with the same text as the card (count, share, week before, verdict) and Google's
  score with the limit".
- **Do:** `pw-desktop/text-anr-closed.txt` against `expected-fixture.json` → `tiles` and `google`.
- **Pass:** two tiles. Each shows the count text, the week-before text and the verdict of `expected-fixture.json`.
  Google's score shows the 7-day score, `0.47%` and OVER or UNDER. Where `tiles.<p>.verdict` is null (one week is
  `"<5"` in the file), record what the tile shows (G-P1). On the real snapshot (T-PAGE-14) the card JSON of the same
  run (`card-new.json`) gives the true verdict: a tile verdict that differs from it is a FAIL. Record the share format: the card prints one decimal, the page's share rule prints a whole percent
  (G-P2), and Phase 2 prints Play rates with two decimals (G-P3).
- **Evidence:** `$E/pw-desktop/text-anr-closed.txt`, `$E/page-07.txt`.

### T-PAGE-08 — The one chart
- **Proves:** "One chart: the last 28 days of Google's score per day … with the 0.47% line."
- **Do:** `pw-anr.json` → `stability.svg`, `stability.limitLine`; the chart's table view if it has one.
- **Pass:** one chart outside Details; 28 days (the dates end at Play's data date); a 0.47% line or label. Record the
  source series (G-G5).
- **Evidence:** `$E/pw-desktop/html-anr-closed.html`, `$E/page-08.txt`.

### T-PAGE-09 — Details, closed by default
- **Proves:** "A closed 'Details' section: the per-build table, the A/B tables with their legend, and the App Store
  hangs line."
- **Do:** `pw-anr.json` → `stability.details`, `closedHasAbTable`, `closedHasHangs`, `openHasAbTable`,
  `openHasLegend`, `openHasHangs`, `openHasPerBuild`.
- **Pass:** Details exists and is closed on load; the A/B tables and the hangs line are not visible while it is
  closed; when it opens, it shows the per-build table, both arms, the legend and the App Store hangs line. Record the
  data source of the per-build table (G-P4).
- **Evidence:** `$E/pw-desktop/pw-anr.json`, `$E/pw-desktop/text-anr-open.txt`.

### T-PAGE-10 — The focus card for the metric kind
- **Proves:** "The page's focus card shows the 28-day rate against the limit, the daily chart and 'Done' when
  `ended`."
- **Do:** `pw-anr.json` → `focus` on the fixture, on the `ended` variant and on the `notended` variant.
- **Pass:** title "Focus: Android freezes under Google's limit" (or the title of the fixture); the 28-day rate and
  `0.47%`; a chart; "Done" on `ended` only, never on `notended`. The `oldfocus` variant (kind `rollout`) still shows
  its old card.
- **Evidence:** `$E/pw-*/pw-anr.json`, `$E/pw-*/text-focus.txt`.

### T-PAGE-11 — Files from before the change
- **Proves:** the page reads an old file without a broken card.
- **Do:** `pw-anr.json` of the variants `nolistens`, `noweek`, `unavail`, `oldfocus`.
- **Pass:** no page error; no `NaN`, `undefined` or `[object Object]`; the listens card says that the file has no
  listens (or does not show); the tiles say "not in this file", "not measured" or `unavailable`, never 0.
- **Evidence:** `$E/pw-nolistens/`, `$E/pw-noweek/`, `$E/pw-unavail/`, `$E/pw-oldfocus/`.

### T-PAGE-12 — Phone width (375 px)
- **Proves:** no horizontal page scroll at 375 px (Phase 2 rule).
- **Do:** `pw-375/pw-anr.json` → `layoutOverview`, `layoutStability` (Details open) and `tabs.*.layout`.
- **Pass:** `horizontalScroll: false` everywhere. (An element inside its own scroll box is allowed.)
- **Evidence:** `$E/pw-375/pw-anr.json`, screenshots.

### T-PAGE-13 — Desktop
- **Proves:** the page renders on desktop with the new cards.
- **Do:** `pw-desktop/pw-anr.json`; look at `shot-overview.png` and `shot-stability.png`.
- **Pass:** no page error or console error; no horizontal scroll; the screenshots show the listens chart, the tiles,
  the chart and the focus card.
- **Evidence:** `$E/pw-desktop/`.

### T-PAGE-14 — The page on the run's real snapshot
- **Proves:** the page shows real numbers from this change's snapshot.
- **Do:** copy `$SNAP` into a new tree (`mkfx.mjs "$SNAP" "$E/fx-real"`), seed a second state folder, restart server
  V on it, run `pw-anr.mjs` and `expected-page.mjs "$SNAP"`.
- **Pass:** the tiles, Google's score, the focus card and the listens totals equal `expected-page.mjs`; no country
  name renders.
- **Evidence:** `$E/pw-real/`, `$E/expected-real.json`.

---

## 11. T-ROU — the routine prompt (3 cases)

### T-ROU-01 — The BLOCKING copy rule matches the new card
- **Proves:** "The routine prompt's copy rule for the BLOCKING lines changes to match."
- **Do:** `grep -n -i -E 'BLOCKING|⛔|A/B' "$V/.claude/routines/qariah-daily-triage.md" > "$E/rou-01.txt"`; read step 5.
- **Pass:** the prompt no longer tells the run to copy "the card's `BLOCKING` block (the three blocking conditions and
  its totals line)"; it tells the run to copy the `⛔ A/B: <condition> FAILED — see the Engagement page` line when the
  card has one, and it says what to write when the card has none. The `--android` example no longer says "the card's
  `BLOCKING` block carries the counts".
- **Evidence:** `$E/rou-01.txt`.

### T-ROU-02 — The other copies of the rule
- **Proves:** no instruction that a run follows still points at lines that the card no longer prints.
- **Do:** `grep -n -E 'BLOCKING|ANRs 2027' "$V/.claude/skills/qariah-triage-loop/SKILL.md" "$V/docs/operations/active-rollout.json"`.
- **Pass:** no hit, or `active` is false in `active-rollout.json` (then the text is dormant: INFO). A hit while
  `active` is true is a FAIL (G-R1, G-R2): `rampCheck.atOrAfterDue` asks for "the three numbers from the totals line of
  the card's BLOCKING block".
- **Evidence:** `$E/rou-02.txt`.

### T-ROU-03 — The prompt and the card use the same words
- **Proves:** a run can copy the stop line word for word.
- **Do:** take the stop line from T-CARD-08 (`treatmentFail`, active) and search the prompt for its fixed part
  (`⛔ A/B:` and `FAILED`).
- **Pass:** the prompt quotes the same fixed words.
- **Evidence:** `$E/rou-03.txt`.

---

## 12. T-REG — regression (7 cases)

### T-REG-01 — The repository's own tests
- **Proves:** nothing else broke.
- **Do:** T-GATE-01.
- **Pass:** as T-GATE-01.
- **Evidence:** `$E/gate-01.txt`.

### T-REG-02 — The card match still parses the card
- **Proves:** `check.mjs` reads the people line, the journey, ACTIVE and USE of the new card.
- **Do:** with `$V`: `node -e` that imports `parseCard` and `compareCard` from `scripts/signals/check.mjs`, parses
  `$E/card-new.txt` and compares it with `sections.card.data` of `$SNAP`.
- **Pass:** the parse finds all four parts, as for `$E/card-old.txt`; the compare reports a match (the card and the
  snapshot ran within an hour).
- **Evidence:** `$E/reg-02.txt`.

### T-REG-03 — `check.mjs` on a full day
- **Proves:** the Phase 1 streak survives the change.
- **Do:** after the merge (T-LIVE-02).
- **Pass:** as T-LIVE-02.
- **Evidence:** `$E/live-02.json`.

### T-REG-04 — The page's other tabs
- **Proves:** the change does not move the numbers of the other tabs.
- **Do:** compare `text-tab-*.txt` of the new page with the base page on the same fixture, for "Who uses Qariah",
  "Value and retention", "v1 restore", "v1" and "About".
- **Pass:** equal text, except where the fixture itself changed (check the fixture diff) and the About tab's section
  list (it adds `listens`).
- **Evidence:** `$E/reg-04.txt`.

### T-REG-05 — Access rules unchanged
- **Proves:** Phase 2 decision D5 still holds.
- **Do:** server V: `bash "$T/access-probe.sh" V`. Stop it; start server O (`c-serve.sh "$PORT" "$E/state" "$OTHER" "$VIEWER"`):
  `bash "$T/access-probe.sh" O`; `pw-anr.mjs` as O (the nav must not show "Engagement").
- **Pass:** V: 200 on the engagement paths, `/api/me` has `"engagement"`. O: every engagement path answers like
  `/api/nope-xyz` (404, the same body hash, `private, no-store`); `/api/me` has no `"engagement"`; no nav link.
- **Evidence:** `$E/access-V.tsv`, `$E/access-O.tsv`.

### T-REG-06 — The rest of the card is unchanged
- **Proves:** only the ANR part of the card changed.
- **Do:** diff `card-old.txt` and `card-new.txt` after the removal of the old ANR sections, the A/B section and the
  FREEZES block.
- **Pass:** the other text is equal, except numbers that moved between the two runs (PostHog counts).
- **Evidence:** `$E/reg-06.diff`.

### T-REG-07 — The workflow and the section list
- **Proves:** the daily job runs the new section.
- **Do:** read `$V/scripts/signals/sections/index.mjs` (the section list) and `.github/workflows/signals-snapshot.yml`
  (a changed secret list, if any).
- **Pass:** `listens` is in the list and is optional (`required: false`: the design says "new, optional"); the
  workflow passes `V1_DB_RO_URL` to the job, as before.
- **Evidence:** `$E/reg-07.txt`.

---

## 13. T-LIVE — after the merge (4 cases)

### T-LIVE-01 — The first posted card
- **Proves:** the card from live data in the real routine.
- **Do:** `gh api repos/omar-zarka/qariah-v2/issues/510/comments --paginate` (read only); take the first
  `<!-- daily-card date=… -->` comment after the merge; `parse-freeze.mjs` on it; `sentry-week.mjs --today=<the UTC
  date of the post>`.
- **Pass:** the block as in T-CARD-03, 06, 07, 10; the counts equal the recount (or a late event).
- **Evidence:** `$E/live-01.json`.

### T-LIVE-02 — The first scheduled snapshot and its check
- **Proves:** the CI snapshot validates and the card match holds.
- **Do:** read `snapshots/daily/<date>.json` and `checks/<date>.json` from the signals bucket (read only, with
  `~/claude/.scratch/signals-phase1-testplan/bucket-read.mjs facts <key>` or a get into `$E`), then `judge-file.mjs`.
- **Pass:** `ok: true`; `listens` present; the check has `valid: true` and `match: true`.
- **Evidence:** `$E/live-02.json`.

### T-LIVE-03 — The owner opens the page in production
- **Proves:** the exit of the change on the real page.
- **Do:** the owner signs in and opens Overview and Stability (the agent never signs in).
- **Pass:** the owner sees the listens card first, the two tiles and the chart, the focus card, and no country.
- **Evidence:** the owner's reply, quoted in the report.

### T-LIVE-04 — The routine's report follows the new rule
- **Proves:** T-ROU-01 in practice.
- **Do:** the routine's report stays in its cloud session, not on GitHub. Ask the owner for the first report after
  the merge (or a copy of its first lines).
- **Pass:** INFO: when the card has a stop line, the report's first lines copy it; when it has none, the report does
  not invent a BLOCKING block. Without the report, the case is BLOCKED.
- **Evidence:** `$E/live-04.txt`.

---

## 14. Gaps and contradictions in the design

Each gap names the cases that depend on it. "Live" marks a gap that the smoke run proved with real data.

| Id | Gap or contradiction | Cases |
|---|---|---|
| G-C1 | The design's own example breaks its rule: "Android  3 of 707 users froze (0.4%)" shows a count of 3 with a share, but "A count from 1 to 4 prints as 'fewer than 5', and its share is not printed". The rule governs this plan. The example's users (707, 441) are also of the size of one day's users (the old card: "users/day: Android 372 · iOS 442"); the 7-day distinct users on 2026-10-20 were 1,496 and 2,049. | T-CARD-01, 04 |
| G-C2 | "One line prints at the top of the block": above the `FREEZES (ANR)` header or right below it? | T-CARD-02, 08 |
| G-C3 | The stop line: is `<condition>` the id (`treatment-anr`) or the label (`treatment ANR`)? With two FAILs, one line or two? NO DATA and TOO FEW print nothing, so a Sentry or PostHog outage hides the blocking state from the card. | T-CARD-08 |
| G-C4 | The design's stop line is 53 columns ("⛔ A/B: treatment ANR FAILED — see the Engagement page"), against the 44-column rule. The id form is longer. | T-CARD-03, 08, T-GATE-04 |
| G-C5 | Per-build lines: the JSON `week` has no per-build numbers, so the line, the snapshot and the page's per-build table have no defined source. Order (2027 first?), position, and the text for a build with 1 to 4 users who froze are not given. Live: the design's example "2027 0.4%" is 3 of 694, a share of a count under 5. | T-CARD-05, T-MEAS-07, T-PAGE-09 |
| G-C6 | Where `unavailable` goes: on the platform line or on a line of its own under the label; what prints when only one week's query fails. | T-CARD-02, 09 |
| G-C7 | The share format of 0 (`0.0%`?) and of a share under 0.05% (it prints `0.0%`). | T-CARD-04 |
| G-C8 | `daily-card.mjs --ab` and `--no-ab`: kept or removed? | T-CARD-12 |
| G-G1 | Google's score has one decimal and the limit two: scores from 0.45% to 0.46% print "0.5% · limit 0.47% · UNDER", and 0.47% to 0.49% print "0.5% … OVER". | T-GOO-03 |
| G-G2 | A score of exactly 0.47% (Play publishes 4 decimals, so 0.0047 can occur): OVER or UNDER? Google calls a rate above the threshold bad. | T-GOO-03 |
| G-G3 | "One definition each, everywhere", but "Google's score" names three numbers: the 7-day rate (card, tile), the daily rate (the page chart), and the 28-day rate (the focus end condition). | T-GOO-01, T-PAGE-08, T-FOC-06 |
| G-G4 | "Pooled over the production versionCodes (today `card.anr.play.d7`)": the card pools every v2 versionCode that Play reports (≥ 1257, found each run), not `card.builds`. Live: the two lists are the same today (1717, 2027) only because no beta build passes Play's floor. | T-GOO-04 |
| G-G5 | The page chart names two sources: `card.anr.play.series` holds only 7 days, so a 28-day chart can come only from the focus series, whose versionCode list may differ. | T-PAGE-08 |
| G-M1 | "Distinct session users of the same releases": the union or the sum of the releases? Live: 1,496 against 1,577 for Android. The per-build lines must divide by each release's own users. | T-MEAS-01, 05 |
| G-M2 | The form of `from` / `to` (dates with both ends included, or an exclusive end, or timestamps) is not given. | T-MEAS-02 |
| G-M3 | The old card marks a day "not observed" when Sentry dropped events (the 2026-08-26 quota stop). The week measure has no such guard, so a quota stop would read as BETTER. | T-MEAS-06 |
| G-V1 | Equality at 80% and 120% needs exact arithmetic: four float traps exist (28/100 against 35/100 gives a ratio of 0.8000000000000002). The design does not say "exact". | T-VER-01 |
| G-V2 | Zero users who froze last week and 5 or more this week: no ratio exists. This plan expects WORSE. | T-VER-01 |
| G-V3 | A week with 0 session users has no share. | T-VER-01 |
| G-P1 | The page tile must show "the same text as the card (… verdict)", but the JSON has no verdict and the snapshot hides counts under 5. When one week is `"<5"`, the page cannot compute the verdict. Live: iOS 3 of 2,049 against 7 of 1,957 → the card says BETTER; the page cannot know it. A verdict that the page computes is also a number of its own, which Phase 2 allows only for shares. Put the verdict (and the one-decimal shares) in the JSON. | T-PAGE-07 |
| G-P2 | The page's share rule (owner review, 2026-10-19) prints a whole percent; the card prints one decimal (3 of 707 is "0%" against "0.4%"). | T-PAGE-07 |
| G-P3 | Phase 2 decision G7 prints Play ANR rates with two decimals (2.19%); the card prints one (2.2%). | T-PAGE-07 |
| G-P4 | The page's per-build table has no data source after the focus kind changes from `rollout` (which had per-build measures) to `metric`. | T-PAGE-09 |
| G-F1 | The `metric` focus data has no field names in the design (only `ended`), and the focus JSON has no `measures` and no `versionCodes`, which the current file check requires. Where do "the production versionCodes" come from: `card.builds` or Play? | T-FOC-02, 07 |
| G-F2 | No validation rules for a `metric` focus file (an absent or bad `limit`). | T-FOC-07 |
| G-F3 | `ended` when the 28-day rate is null (Play published fewer than half the days) is not given. A local pooled rate of an exact 0.47% can be 0.004699999999999999 (`golden/ended-trap.json`), so a plain `<` would call it ended. | T-FOC-06 |
| G-L2 | "v2 starts at its first organic event": a full-length `v2` array with zeros or nulls before 2026-05-06, or a shorter array? | T-LIS-02 |
| G-L3 | `version`: the shape shows `{keys, v2}`, the comment says "v1 = one key 'v1'", and the page says "App version (v2 only)". | T-LIS-10 |
| G-L4 | "A daily count from 1 to 4 is '<5' (the event-count rule)": the Phase 1 event-count rule hides a count when the installs behind it are 1 to 4, which is a different rule. Live: under the event-count rule, 22 early v2 days with 5 to 25 plays show "<5", "<5" then stands for numbers above 4, and the page's "at least N" undercounts. | T-LIS-03, 06, 08 |
| G-L5 | Country ranks its top 12 on v1 + v2 together or on each source? The `keys` list is shared. | T-LIS-07 |
| G-L6 | Is `other` always present, and does it count in the 12? (Live: `version` has 10 values.) | T-LIS-07 |
| G-L7 | Split attribution: by each event's properties or by the install's first value (as Phase 1 `weekly` does)? Maker: case-folded? | T-LIS-09 |
| G-L8 | Live: the v1 dated plays start on 2026-03-10, not 2026-03-01, and 7,002 documents are from 2022. So the chart shows 9 days with 0 v1 plays, and the "before March 2026" block also holds the plays of 2026-03-01 to 03-09. The design's "one document per play since March 2026" is not exact. | T-LIS-03, 04 |
| G-L9 | `v1Before` uses the lifetime total at run time, which also counts the plays after `dataThrough`. The block grows on each rerun of the same date (Phase 1: "a rerun of a date gives the same numbers") and is too high by up to one day's v1 plays. | T-LIS-04, 13 |
| G-L10 | With the running-total rule, one `"<5"` day makes every later point "at least N". Live: v2's first day (2026-05-06) had 1 play, so the all-time total would read "at least" for ever. | T-PAGE-03 |
| G-D6 | Owner decision 3 puts country in the snapshot, against Phase 1 rule 7 ("no geography") and Phase 2 ("no geography anywhere, even if a future file holds it"); the design does not say that it amends them, and the file's `rules.privacy` text still says "no geography (D6)" today. Also, the API passes the file unchanged, so country counts reach each viewer's browser even while the page hides them. | T-SNAP-05, T-PAGE-05, 06 |
| G-J1 | The JSON form of `week` when the Sentry week query fails (absent, null, or `{error}`) is not given. | T-CARD-09, T-JSON-04 |
| G-R1 | The design says vc2027 completed at 100% on 2026-10-19, but `active-rollout.json` still has `active: true`, `userFraction` 0.8, 1717 in `card.builds` and `completedAt: null`. The design does not say who updates it. Until then the card prints per-build lines and can print the stop line, and the routine still asks the ramp question. | T-CARD-05, T-ROU-02 |
| G-R2 | The design changes only the routine prompt, but the same BLOCKING copy rule is in `.claude/skills/qariah-triage-loop/SKILL.md` (Step 1.5 item 9) and in `active-rollout.json` (`stopConditions._comment`, `rampCheck.beforeDue`, `rampCheck.atOrAfterDue`, which needs "the totals line of the card's BLOCKING block"). | T-ROU-02 |
| G-R3 | With the A/B block gone, the card shows no PASS, TOO FEW or NO DATA state. The routine report loses the line "3 pass · 0 fail · 0 not judged", and the design does not say what replaces it. | T-ROU-01, T-CARD-08 |
| G-X1 | The design is dated 2026-10-20 (owner decisions, `setAt`), and the build runs on 2026-10-19 (LA). `setAt` is a future LA date on the first runs. | T-FOC-01 |

---

## 15. Run 1: expectation changes from the design decisions (2026-10-20)

The design's section "Decisions from the test-plan review (2026-10-20)" answers the gaps of section 14. Run 1 tests
against those decisions. Each change below replaces the expectation in the case that it names. The first versions of
the changed expected files stay beside the new ones (`golden/card-goldens.plan-v1.json`,
`tools/expected-page.plan-v1.mjs`).

| Case | Expectation in the plan | Expectation in run 1 | Decision |
|---|---|---|---|
| T-CARD-01, 02, T-GATE-04 | GC4 to GC7 are "rule" goldens; the stop line was 53 columns | All 7 goldens are strict. Google's score has 2 decimals ("2.19%") and its window on the second line ("(7-day; a sample of users; data to 10-15)"). The stop line is `⛔ A/B: <label> FAILED · see page`, directly under the header. Unavailable prints `Android  unavailable` and `  Google's score unavailable`. The per-build data is `week.<platform>.byBuild`. | G-C2 to G-C6, G-G1 to G-G3 |
| T-CARD-04 | 0 prints a count of 0 (form open) | 0 prints `0 of N users froze (0%)`; week before 0 prints `week before 0% · <verdict>` | G-C7 |
| T-CARD-05 | the text for a build with 1 to 4 users who froze is open | `<build> fewer than 5` | G-C5 |
| T-CARD-08 | NO DATA prints nothing (gap) | While active, NO DATA prints `A/B check: no data`; two FAILs print two lines | G-C3, G-R3 |
| T-CARD-12 | `--ab` is INFO | `--ab` prints the old A/B section (here "A/B · no active A/B", because `active` is false); `--no-ab` does nothing | G-C8 |
| T-GOO-01, 03 | one decimal; exactly 0.47% open | 2 decimals; OVER when the rate rounded to 4 decimals is above 0.0047; exactly 0.47% is UNDER | G-G1, G-G2 |
| T-GOO-04 | INFO when the lists are the same | the card pools `card.builds` only; on 2026-10-20 the lists differ (production [2027], every v2 [1717, 2027]), so the case can tell them apart | G-G4, PR #641 |
| T-MEAS-01..07 | Android = 1717 + 2027 | `card.builds` = iOS 1718 + Android 2027 (PR #641, `active: false`); Android has one production release, so "union against sum" cannot differ on the run day | G-M1, G-R1 |
| T-VER-01 | V22 "NO SHARE" | `freezeVerdict` answers NO DATA for 0 users; the week then marks the platform unavailable | G-V3 |
| T-JSON-03, 04 | four counts per platform | also `verdict` and `byBuild`; a failed source is `{unavailable: true, reason}` | G-C5, G-P1, G-C6 |
| T-SNAP-05 | the privacy text must not claim "no geography" | the text names the one exception (listens by country) and says that the page and its API hide it | G-D6 |
| T-FOC-01 | `setAt` 2026-10-20 | `setAt` 2026-10-19 | G-X1 |
| T-FOC-02..06 | field names open | `focus.data.metric` = `{versionCodes, dataThrough, day, d7, d28, daily, frozeWeek, ended}`; versionCodes from `card.builds`; `ended` = round4(d28) < limit, false while d28 is null | G-F1 to G-F3 |
| T-LIS-02..10 | days from 2026-03-01; v1Before = lifetime − dated plays to `dataThrough`; "<5" rule open; version may have v1 | days from the first dated v1 day (2026-03-10); `v1Before.through` = 2026-03-09; v1Before = lifetime − every dated play to run time; the cell rule (1 to 4 → "<5") on each daily and each cumulative value; new `cumulative` arrays; `other` always last; version is v2 only; each event counts under its own properties. Run 1 uses `tools/listens-check-r1.mjs`, which compares every value with cell(exact recount) | G-L2 to G-L9 |
| T-PAGE-03 | a total with a "<5" day reads "at least N" | the page draws the exact `cumulative` arrays: no total reads "at least" | G-L10 |
| T-PAGE-04 | note "v1 has no device data" | note "v1 has no device or version data" | G-L3 |
| T-PAGE-05, 06 | the API passes country through (INFO) | the API removes `listens.splits.country` unless `ENGAGEMENT_SHOW_GEOGRAPHY` is "true"; run 1 tests both settings | G-D6 |
| T-PAGE-07 | the verdict is open when a week is "<5" | the verdict comes from the file (`week.<platform>.verdict`); the tiles show a 1-decimal share | G-P1, G-P2 |
| T-PAGE-08 | the source series is open | the chart uses the focus `metric.daily` series | G-G5 |
| T-PAGE-09 | the per-build table has no source | it reads `week.<platform>.byBuild` | G-P4 |
| T-ROU-02 | FAIL while `active` is true | `active` is false (PR #641); the routine, the skill and `rampCheck` use the new lines | G-R1, G-R2 |
| T-PAGE-05 (scope) | — | The "United States" placeholder of the reciter editor (not the Engagement page) is known and out of scope (lead, 2026-10-20). | — |

## 16. Results (run 1)

**Run:** 2026-10-20 04:35–05:10 UTC. qariah-v2 `qariah/signals-anr-listens-build` at `049d891a` (merge base with
`qariah-main`: `b6da7191`). Console `qariah/engagement-anr-listens` at `9704b9c` (base `7a21057`). Both as `git archive`
copies; no write to a build worktree, no `.dev.vars` (bindings on the command line). Read-only: Sentry, PostHog, Play,
the v1 database (aggregates only), GitHub REST. No post, no upload, no deploy.
**Evidence:** `~/claude/.scratch/signals-anr-listens-testplan/evidence/run1/` (below: `run1/`).

### 16.1 Totals

| Area | Cases | PASS | INFO | BLOCKED | FAIL |
|---|---|---|---|---|---|
| T-GATE | 4 | 4 | 0 | 0 | 0 |
| T-MEAS | 7 | 7 | 0 | 0 | 0 |
| T-VER | 4 | 4 | 0 | 0 | 0 |
| T-GOO | 5 | 5 | 0 | 0 | 0 |
| T-CARD | 12 | 12 | 0 | 0 | 0 |
| T-JSON | 4 | 4 | 0 | 0 | 0 |
| T-SNAP | 8 | 8 | 0 | 0 | 0 |
| T-FOC | 8 | 8 | 0 | 0 | 0 |
| T-LIS | 15 | 14 | 1 | 0 | 0 |
| T-PAGE | 14 | 14 | 0 | 0 | 0 |
| T-ROU | 3 | 3 | 0 | 0 | 0 |
| T-REG | 7 | 6 | 0 | 1 | 0 |
| T-LIVE | 4 | 0 | 0 | 4 | 0 |
| **All** | **95** | **89** | **1** | **5** | **0** |

No case FAILED. No High or Medium finding is open. The five BLOCKED cases wait for the merge and the first scheduled
runs (no pull request exists for either branch on 2026-10-20). Four Low findings are in 16.3.

### 16.2 Each case

| Id | Result | Evidence | Detail |
|---|---|---|---|
| T-GATE-01 | PASS | `run1/gate-01.txt` | `node --test scripts/__tests__/*.test.mjs`: 652 of 652 (base 606 of 606); `schema.mjs --check`: current. (The plan's `node --test scripts/__tests__/` form takes no folder in Node 24; the CI glob is the right command.) |
| T-GATE-02 | PASS | `run1/gate-02.txt` | ESLint on the 13 changed script files: exit 0, no message. |
| T-GATE-03 | PASS | `run1/gate-03.txt` | Console: typecheck 0, lint 0, Vitest 451 of 451 (base 403 of 403). |
| T-GATE-04 | PASS | `run1/golden-selfcheck.txt` | The 7 updated goldens agree with the verdict rule; the widest line is 44. |
| T-MEAS-01 | PASS | `run1/sentry-week.json`, `run1/card-new.json` | All 8 counts equal: Android 3 of 694, week before 1 of 272; iOS 3 of 2,049, week before 7 of 1,957. |
| T-MEAS-02 | PASS | same | 2026-10-13..10-19 and 10-06..10-12, UTC dates, both ends included. |
| T-MEAS-03 | PASS | `run1/sentry-week.json` | Production only: Android this week 3 (production) against 15 (every release); the card has 3. |
| T-MEAS-04 | PASS | same | iOS = the IN form = the OR form (3; 7). Hangs + watchdog = 2 + 1 and 4 + 3, so the union part cannot differ today (recorded). |
| T-MEAS-05 | PASS | same; `scripts/lib/anr-card.mjs` `fetchSentryWeek` | One Android production release, so union = sum (694). The code makes one union query per window (read to confirm). |
| T-MEAS-06 | PASS | `run1/card-new-2.json` | The week 25 minutes later: equal. |
| T-MEAS-07 | PASS | `run1/card-new.json` | byBuild 2027: 3 of 694; 1718: 3 of 2,049 = the per-release recount. No per-build line (not staged). |
| T-VER-01 | PASS | `run1/ver-01.txt` | `freezeVerdict`: 27 of 27 rows, the 4 float traps too. V22 (0 users) gives NO DATA. |
| T-VER-02 | PASS | `run1/golden-run.json` | GC3 BETTER and WORSE at exactly 80% and 120%; GC2 WORSE and BETTER with one side under 5. |
| T-VER-03 | PASS | `run1/ver-01.txt` | V17 and V18 BETTER. |
| T-VER-04 | PASS | `run1/freeze-new.json` | Live: Android TOO FEW, iOS BETTER = `verdict-ref.mjs`. |
| T-GOO-01 | PASS | `run1/freeze-new.json`, `run1/play.json` | "Google's score 0.54% · limit 0.47% · OVER" = Play pooled 7-day 0.0054 for [2027]. |
| T-GOO-02 | PASS | same | data to 10-15 = Play's data date; window "7-day". |
| T-GOO-03 | PASS | `run1/goo-03.json` | 0.0048 OVER, 0.0046 UNDER, 0.0047 UNDER (decision). |
| T-GOO-04 | PASS | `run1/card-new.json`, `run1/play.json` | `anr.play.codes` [2027] = `card.builds`; every v2 code is [1717, 2027]. The old card pooled [1717, 2027] (d7 2.19%). |
| T-GOO-05 | PASS | `run1/goo-05.txt` | No Play account: `  Google's score unavailable`; Sentry lines print. |
| T-CARD-01 | PASS | `run1/golden-run.json` | GC1, GC2, GC3 EXACT (`renderAnrCard(model, freezeOptions(…))`). |
| T-CARD-02 | PASS | same | GC4..GC7 EXACT as well (strict in run 1). |
| T-CARD-03 | PASS | `run1/card-03.txt` | No line over 44 (JavaScript length) in the live card, the unavailable cards and all 31 rendered variants. (`awk length` counts bytes here, so it shows 45 for lines with "·".) |
| T-CARD-04 | PASS | `run1/card-04.json` | 1 and 4 → "fewer than 5", no share; 5 → "(0.3%)"; 0 → "(0%)"; week before 0 → "week before 0% · WORSE". |
| T-CARD-05 | PASS | `run1/card-05.json`, `run1/ver-01.txt` | Per-build line only for active + 2 Android builds; "2027 fewer than 5" for 3 users. Live card: none (`active: false`). |
| T-CARD-06 | PASS | `run1/freeze-new.json` | No A/B line in the live card or any variant. |
| T-CARD-07 | PASS | same; `run1/card-old.txt` | No old ANR section; the old card had 3 (control). |
| T-CARD-08 | PASS | `run1/card-08.json` | Stop lines only for treatmentFail and twoFail while active (two lines for two FAILs); "A/B check: no data" for noData and sentryDown while active; nothing while inactive. |
| T-CARD-09 | PASS | `run1/card-09a.txt`, `run1/card-09b.*` | No token: "Android  unavailable", "iOS      unavailable"; JSON `anr.sentry: null`. Bad token: `{unavailable: true, reason: "the Sentry request failed (Sentry 401)"}`. |
| T-CARD-10 | PASS | `run1/freeze-new.json` | After "⚠️ FAILURES", before "INTAKE". |
| T-CARD-11 | PASS | same | Text = JSON = recount; "week before 0.4%" = 7 / 1,957. |
| T-CARD-12 | PASS | `run1/card-12-*.txt` | `--anr` prints the FREEZES block; `--ab` prints "A/B · no active A/B". |
| T-JSON-01 | PASS | `run1/json-01.json` | No path lost or retyped; 27 added paths, all under `anr.sentry.week`. |
| T-JSON-02 | PASS | same | `anr.sentry` daily parts, `appStore`, `ab` equal; `anr.play` changed by decision G-G4 only. |
| T-JSON-03 | PASS | `run1/card-new.json` | `week` = from, to, prevFrom, prevTo, android, ios; each with users, frozeUsers, prevUsers, prevFrozeUsers, verdict, byBuild. |
| T-JSON-04 | PASS | `run1/card-09a.json`, `run1/card-09b.json` | Never zeros. |
| T-SNAP-01 | PASS | `run1/snap-run.txt`, `run1/snap-01.json` | Full run exit 0, `judge()` ok, 240,604 bytes; listens ok (40.7 s), focus ok, card ok; stores and platforms partial as before (App Store reports pending). |
| T-SNAP-02 | PASS | `run1/snap-02.json`, `run1/snap-02-live.txt`, `run1/snap-02b.txt` | Cells on every count, verdict kept from exact counts; the 6 other forms (unavailable, null platform, failed daily part, no key, `week: null`) shape and validate; the reason keeps only its fixed text. |
| T-SNAP-03 | PASS | `run1/snap-03.txt` | All 8 mutations rejected (week 3 and 2, listens 3, 2, 4, 1, `ended` "yes", 14 keys). |
| T-SNAP-04 | PASS | `run1/gate-01.txt` | Schema current. |
| T-SNAP-05 | PASS | `run1/snap-05.txt` | The privacy rule names the country exception and says that the page and its API hide it. |
| T-SNAP-06 | PASS | `run1/snap-06.txt` | 240,604 bytes compact (the bucket form); listens 123,670 bytes. The local copy is indented (1,082,037 bytes), as before. |
| T-SNAP-07 | PASS | same | No IP, address, 32-hex id or possessive model name; model and maker keys are device names. |
| T-SNAP-08 | PASS | `run1/snap-08.json` | Only `card.ab` (null now: `active` false) and cell-type flips ("<5" against a number) differ from the 2026-10-18 file. |
| T-FOC-01 | PASS | `run1/foc-01.txt` | The design's focus, `setAt` 2026-10-19. |
| T-FOC-02 | PASS | `run1/foc-02.txt` | day 0, d7 0.0054, d28 0.0054 = Play's own pooled numbers for [2027] (exact). |
| T-FOC-03 | PASS | same | 28 entries 2026-09-18..10-15; null for days Play did not publish; 10-13..10-15 equal. |
| T-FOC-04 | PASS | same | 2026-10-15. |
| T-FOC-05 | PASS | same | `frozeWeek` = the card section's Android week (cells, TOO FEW). |
| T-FOC-06 | PASS | `run1/foc-06-*.json` | 0.0046 ended; 0.0047, 0.0048 and the float trap not ended; no 28-day metric → d28 null, not ended. Stale Play data (20 days) still sets ended (recorded; the design has no freshness rule). |
| T-FOC-07 | PASS | `run1/foc-07-*.json` | No limit, a text limit, an unknown metric: status error with a fixed text, no data, no throw. |
| T-FOC-08 | PASS | `run1/foc-08.json` | The old rollout focus file on the new code: ok with its 4 measures. |
| T-LIS-01 | PASS | `run1/listens-check.json` | Status ok; 13 definitions; "estimate"; v1Before {7,227,323, through 2026-03-09}. |
| T-LIS-02 | PASS | same | 223 days 2026-03-10..2026-10-18; every array 223 long; v2 0 before 2026-05-06. |
| T-LIS-03 | PASS | same | total and cumulative, v1 and v2: every day = cell(recount); the v2 recount uses the file's `asOf`. |
| T-LIS-04 | PASS | same | 7,846,833 − 619,510 dated plays since 2026-03-10 = 7,227,323 = the file. |
| T-LIS-05 | PASS | `run1/v1-statcount.json`, `run1/stamp-*.json` | One document = one play (619,266 documents, `play_count` 1 on each). Delta part INFO: no v1 play arrived between the stamps (13 min); `recitations.updated_at` max = the newest statistics `created_at` to the millisecond. |
| T-LIS-06 | PASS | same | No integer 1 to 4; every value 0, ≥ 5 or "<5"; the cell rule (decision G-L4). |
| T-LIS-07 | PASS | same | Each split: top 12 = the recount's top 12 in the same order (country on v1 + v2), then `other`. |
| T-LIS-08 | PASS | same | Every key, every day, v1 and v2, daily and cumulative = cell(recount) (stronger than the sum check). |
| T-LIS-09 | PASS | same | platform, model and country by hand: exact (maker compared after the code's case fold). |
| T-LIS-10 | PASS | same | Only country has v1; version is v2 only. |
| T-LIS-11 | PASS | same | Country present (v1 and v2). |
| T-LIS-12 | INFO | — | Not run: `listens-check-r1.mjs` compares every value with the exact recount, so the reference diff adds nothing. |
| T-LIS-13 | PASS | `run1/snap2/` | Rerun of the date 15 minutes later: every array and v1Before equal. |
| T-LIS-14 | PASS | `run1/lis-14.txt` | A query with "now" differs on 9 recent days (late events); the file equals the `asOf` query. |
| T-LIS-15 | PASS | `run1/lis-15.txt`, `run1/lis-15.err` | Driver log: connectionStatus, 2 aggregates (`recitations` $sum; `recitationstatistics` $match + $group by LA day and requestCountry), getMore, endSessions. No `clientIp`. The guard `openGuardedDb` runs first. |
| T-PAGE-01 | PASS | `run1/fx-manifest.json` | Console fixture `snapshot-2026-10-19.json` (= the contract's real file) has week, metric with `ended`, listens with country v1 + v2. 15 variants. |
| T-PAGE-02 | PASS | `run1/pw-desktop/pw-anr.json` | First Overview card "Listens since launch (v1 and v2)", full width (desktop and 375). |
| T-PAGE-03 | PASS | `run1/pw-desktop/text-listens.txt`, `run1/card-listens-*.png` | 8,008,570 = 7,227,323 + 619,266 + 161,981; "v1 before March 2026 … no dates · an estimate · through 2026-03-09"; no "at least". |
| T-PAGE-04 | PASS | `run1/pw-desktop/text-listens-chip-*.txt` | Platform, Device maker, Device model, OS, App version; each shows "v2 only: v1 has no device or version data"; no Country chip. |
| T-PAGE-05 | PASS | `run1/pw-*/pw-anr.json`, `run1/bundle-*.json`, `run1/page-05-test.txt` | 0 country names in every capture of 18 runs, also with `ENGAGEMENT_SHOW_GEOGRAPHY=true` and keys renamed to other real countries; bundle: only the known reciter placeholder, as in the base; fixture not in the bundle; `SHOW_GEOGRAPHY = false`; the geography test passes (4). |
| T-PAGE-06 | PASS | `run1/page-06.txt` | Default: `splits.country` absent from the API answer (other splits kept). "true": present (the page still hides it). |
| T-PAGE-07 | PASS | `run1/page-14.txt`, `run1/pw-zero/` | Tiles: "fewer than 5 of 694 users froze · week before: fewer than 5 · TOO FEW"; "fewer than 5 of 2,049 users froze · week before 0.4% · BETTER" (= the card's verdict); zeros "(0%)"; unavailable shows its reason. |
| T-PAGE-08 | PASS | `run1/card-anr-*.png` | One chart outside Details, 28 Play days from `metric.daily`, the 0.47% line. |
| T-PAGE-09 | PASS | `run1/pw-withab/text-anr-open.txt` | Details closed on load; open: by build, Sentry, Play vitals, A/B tables with the legend, App Store hangs. |
| T-PAGE-10 | PASS | `run1/pw-ended/`, `run1/pw-notended/`, `run1/card-focus-desk.png` | 28-day 0.54% · limit 0.47% · OVER, the chart; "Done" only on `ended`; the old rollout focus still renders. |
| T-PAGE-11 | PASS | `run1/pw-{nolistens,noweek,unavail,oldfocus,oldfile,nov1,weekunavail}/` | No page error, no NaN or undefined; "not in this file", "unavailable (no key)", "— not measured"; the v1-less listens file shows v2 only. |
| T-PAGE-12 | PASS | `run1/pw-375/`, `run1/pw-real-375/`, `run1/pw-geo-375/` | No horizontal page scroll on any tab at 375 px (Details open). |
| T-PAGE-13 | PASS | `run1/pw-desktop/`, `run1/pw-real/` | No page error. One console error on every page, also on the base: `/api/reciters` 500 (no catalog in the local bucket; not this change). |
| T-PAGE-14 | PASS | `run1/page-14.txt`, `run1/pw-real/` | On this run's snapshot: tiles, Google's score, focus and listens totals = `expected-page.mjs`; no country. |
| T-ROU-01 | PASS | `run1/rou-01.txt` | Step 5 copies the FREEZES block and its stop lines, writes "A/B · no blocking condition failed" when none, and runs `--ab` only while active. |
| T-ROU-02 | PASS | `run1/rou-02.txt` | `active` false; the skill and `rampCheck` use the new lines and `--ab`. |
| T-ROU-03 | PASS | same | The prompt quotes `⛔ A/B: <label> FAILED · see page`, the card's words. |
| T-REG-01 | PASS | `run1/gate-01.txt` | As T-GATE-01. |
| T-REG-02 | PASS | `run1/reg-02.txt` | `parseCard` finds people, journey, ACTIVE, USE on the new card; `compareCard` with the run's snapshot: match, 30 values. |
| T-REG-03 | BLOCKED | — | Needs the first scheduled run after the merge. |
| T-REG-04 | PASS | `run1/reg-04.txt` | Who, Value, v1 restore and v1 tabs: same text as the base page on the same file; About adds the listens section. |
| T-REG-05 | PASS | `run1/access-*.tsv`, `run1/nav-*.json` | Viewer: 200 and `engagement` in `/api/me`. Non-viewer: the 4 engagement paths answer like an unknown path (404, same body hash, `private, no-store`), no nav link, `/engagement` goes to `/reciters`. |
| T-REG-06 | PASS | `run1/reg-06.diff` | Outside the ANR part, only two blank lines differ. |
| T-REG-07 | PASS | `run1/v2/scripts/signals/sections/index.mjs` | `listens` is in the list, `required: false`; the workflow passes `V1_DB_RO_URL`, unchanged. |
| T-LIVE-01 | BLOCKED | — | No pull request and no merge yet; the card of 2026-10-19 is the old format. |
| T-LIVE-02 | BLOCKED | — | As T-LIVE-01. |
| T-LIVE-03 | BLOCKED | — | Needs the deploy and the owner. |
| T-LIVE-04 | BLOCKED | — | Needs the first routine report after the merge. |

### 16.3 Findings (no case fails on them)

| Id | Severity | Finding | Where |
|---|---|---|---|
| F1 | Low | The rounding of the score text and of OVER/UNDER differ at a 5 in the fifth decimal: 0.00475 prints "0.47% · limit 0.47% · OVER" (`toFixed(2)` rounds the binary value down, `overLimit` rounds 47.5 up). Play publishes 4 decimals, so a live value cannot hit it today. | `scripts/lib/anr-card.mjs:198` (`scorePct`), `:205` (`overLimit`) |
| F2 | Low | A per-build entry with no users prints "<build> no users"; with three builds the line wraps and leaves "users" alone on a second line. Cosmetic; only while staged. | `scripts/lib/anr-card.mjs:226` (`byBuildLine`) |
| F3 | Low | The Listens card hides every definition that names geography, but the About tab shows the `country` definition of `listens` ("v1 = requestCountry …; v2 = $geoip_country_name") and the privacy rule. No country name renders. | `src/pages/engagement/cards/ListensCard.tsx:41` (`GEO_WORDS`) is not applied in `src/pages/engagement/tabs/AboutTab.tsx` |
| F4 | Low | Google's tile says "production versionCodes pooled" also for a file from before 2026-10-20, when the card pooled every v2 versionCode. Cosmetic, old files only. | `src/pages/engagement/tabs/StabilityTab.tsx:554` |

The design also has no freshness rule for `ended`: Play data 20 days old still sets `ended` (T-FOC-06). This is a design
question, not a code defect.
