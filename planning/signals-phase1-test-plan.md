# Signals Phase 1 — independent test plan

**Status:** written 2026-10-18 from `planning/signals-phase1-design.md` (the spec) and `planning/signals-plan.md`.
The author did not read the Phase 1 code (`scripts/signals/sections/`, `snapshot.mjs`, `check.mjs`, `lib/`).
**Run step:** the same agent runs this plan against the finished code and reports each case as PASS, FAIL,
BLOCKED or INFO, with its evidence file.
**Run 1:** 2026-10-19 03:30–03:55 UTC against `qariah/signals-phase1` at `947dfc5c`. See section 16 (expectation
changes from the design decisions) and section 17 (results). Evidence: `~/claude/.scratch/signals-phase1-testplan/evidence/run1/`.

## 0. How to run this plan

### 0.1 Rules for the run step

- Run every command from the worktree root. Do not run a git command that changes state (no commit, checkout,
  stash, reset, worktree add). Read-only git commands (`show`, `archive`, `diff`, `rev-parse`) are allowed.
- Treat the code as a black box. Use the CLI output, the exported names, the generated schema and the test file
  names. Read the code only to explain a failure, and say so in the evidence.
- Every external system is read-only: PostHog (query POSTs only), Sentry, the stores, GitHub, the v1 database.
  The only GitHub writes are the workflow dispatches in T-BKT, and they run only after the owner allows them.
- Do not print a secret. The env file is sourced, never echoed. The evidence files hold counts and names, never values.
- Write scratch files only to `~/claude/.scratch/signals-phase1-testplan/` (below: `$S`). Never write to `/tmp`.
- The only repository file that this plan may change is this file (to record results). A program under test may
  write to `build/signals/` (gitignored); that is its normal output.
- `gh run download` gets a file (the workflow artifact, our own snapshot). Ask the owner before the first download.

### 0.2 Tools (already in `$S`)

| File | Use |
|---|---|
| `env.sh` | Source it at the top of every Bash call: sets `R`, `S`, `E`, loads the env file, defines `H`, loads `$E/vars.sh`. |
| `start-run.sh` | Makes a new evidence folder `$E = $S/run-<UTC stamp>` and marks it current. |
| `set-vars.sh` | Writes `$E/vars.sh`: `SNAP`, `RUN_START`, `RUN_END`, `ASOF`, `DT`, `D`, `DT3`, `W_LAST`, `SUN_LAST`, `W_D2`, `W_D7`, `W_D28`, `W_IMMATURE_D7`. |
| `hogql.mjs` (`H`) | Independent read-only HogQL runner (raw `fetch`, not the repo client). `{{ORGANIC}}` = the lab-exclusion predicate. Refuses a query without `LIMIT`. |
| `q/*.sql` | The recomputation queries (Appendix A). Placeholders: `{{D}}` = an LA day, `{{W}}` = a Monday, `{{END}}` = the snapshot date (exclusive end), `{{ASOF}}` = an ingestion cut-off. |
| `scan.mjs` | `cells`, `pairs`, `rates`, `privacy`, `secrets` scans of a file. |
| `validate.mjs` | Independent `ajv` validation: `file`, `cell`, `mutate`. |
| `envelope.mjs` | `envelope`, `series`, `diff` checks of snapshot files. |
| `parse-card.mjs` | Independent parser of a Daily card (people line, ACTIVE, USE: 24 numbers). |
| `cards.jsonl`, `cards-parsed.json` | The Daily card comments of issue #510 (2026-10-04 to 2026-10-18) and their parsed values. |
| `synth-check.mjs` | Makes a synthetic snapshot for date D whose card numbers equal the real card of D (plus offsets). |
| `bin/gh` | A `gh` shim. It logs every call to `$GH_SHIM_LOG` and blocks every GitHub write. |
| `fake-now.mjs` | Preload that moves the process clock to `FAKE_NOW`. |
| `v1.mjs` | `probe` (privileges of the owner's write login) and `run` (snapshot with that login, driver command log). |
| `dates.mjs` | The test dates for a `dataThrough`. |

Refresh the cards before the run: `gh api repos/omar-zarka/qariah-v2/issues/510/comments --paginate --jq '.[] | select(.body|test("daily-card date=")) | {id: .id, created_at: .created_at, body: .body}' > "$S/cards.jsonl" && node "$S/parse-card.mjs" "$S/cards.jsonl" > "$S/cards-parsed.json"`.

### 0.3 Order of execution

1. `bash "$S/start-run.sh"`, then T-E2E-01 (it makes the snapshot that most cases use) and `set-vars.sh`.
2. T-REC and T-LAB within 30 minutes of T-E2E-01 (less late ingestion, see T-REC-11).
3. T-UNIT, T-SCH, T-PRIV, T-GATE, T-EXIST, T-SEC-01..05 and 08, T-V1, T-ISO, T-CAL.
4. T-CARD-11 after that day's card posts (about 20:15 UTC).
5. After the PR merges: T-SEC-06/07, T-BKT, T-E2E-03, then T-E2E-04 daily for 7 days.

### 0.4 Report format

One table: id, result, evidence path, one line of detail. Then the list of FAILs with the impact in one sentence each.
A case that cannot run is BLOCKED, with the reason. INFO means "record only; the spec does not fix the answer".

---

## 1. T-UNIT — unit tests and fixtures (7 cases)

### T-UNIT-01 — The node tests pass
- **Proves:** the repo's `node:test` suite, with the new signals tests, is green.
- **Do:** `node --test scripts/__tests__/*.test.mjs > "$E/unit-01.txt" 2>&1; echo "exit=$?" >> "$E/unit-01.txt"`
- **Pass:** exit 0; the summary shows `fail 0`; at least one `signals-` test file ran.
- **Evidence:** `unit-01.txt` (the summary lines: tests, pass, fail, duration).

### T-UNIT-02 — Each section has a fixture test
- **Proves:** every one of the 15 sections has its own test with a fixture.
- **Do:** `for n in card active use weekly retention funnel content restore engagement health failures stores v1Backend platforms focus; do f=$(grep -l "sections/$n.mjs" scripts/__tests__/signals-*.test.mjs | head -1); x=$(ls scripts/__tests__/fixtures/signals/ | grep -ci "$n"); echo "$n test=${f:-NONE} fixtures=$x"; done > "$E/unit-02.txt"`
- **Pass:** no `test=NONE`; each section has at least one fixture file (or its test builds the fixture inline; then name the test).
- **Evidence:** `unit-02.txt`.

### T-UNIT-03 — The schema file is current
- **Proves:** `snapshot.schema.json` equals what `schema.mjs` generates now.
- **Do:** `cp scripts/signals/snapshot.schema.json "$E/schema.before.json"; node scripts/signals/schema.mjs --write; shasum "$E/schema.before.json" scripts/signals/snapshot.schema.json > "$E/unit-03.txt"; git status --short scripts/signals/snapshot.schema.json >> "$E/unit-03.txt"`. If the two hashes differ, copy `schema.before.json` back (restore the implementer's file) and record FAIL.
- **Pass:** the two hashes are equal. If the file is tracked, `git diff --exit-code scripts/signals/snapshot.schema.json` also exits 0.
- **Evidence:** `unit-03.txt`.

### T-UNIT-04 — The rule tests exist
- **Proves:** the four tests that the plan requires (signals-plan Phase 1 row) exist and assert the right thing.
- **Do:** `grep -n -i -E "<5|cell|isolat|throw|streak|daily-card date=|card" scripts/__tests__/signals-*.test.mjs > "$E/unit-04.txt"`; read the test names (not the code under test).
- **Pass:** there is a test that (a) `cell` rejects 1, 2, 3, 4; (b) the runner records a throwing section as `error` and runs the others; (c) the card parser reads at least 3 real card bodies (fixtures from issue #510 with a `daily-card date=` marker) and asserts their numbers; (d) the streak rule counts a gap day and a missing day.
- **Evidence:** `unit-04.txt` with the test name for (a)–(d).

### T-UNIT-05 — The section modules follow the interface
- **Proves:** each section exports `name`, `required`, `schema`, `collect`; `required` matches the spec table; `platforms` is derived.
- **Do:** `for f in scripts/signals/sections/*.mjs; do node -e 'import(require("url").pathToFileURL(process.argv[1])).then(m=>console.log(JSON.stringify({file:process.argv[1].split("/").pop(),name:m.name,required:m.required,schema:typeof m.schema,collect:typeof m.collect,after:m.after||null,derive:typeof m.derive})))' "$f"; done > "$E/unit-05.txt"`
- **Pass:** 15 modules; `name` equals the file name; `required === true` for `card`, `active`, `use` only; `schema` is an object; `collect` is a function (or `derive` for `platforms`); `platforms.after` names `stores` and `v1Backend` (and any section it reads).
- **Evidence:** `unit-05.txt`.

### T-UNIT-06 — The focus config exists and names the first focus
- **Proves:** `docs/operations/brief-focus.json` is valid and holds the first focus (vc2027 against vc1717 on ANR).
- **Do:** `node -e 'const f=require("./docs/operations/brief-focus.json"); console.log(JSON.stringify(f,null,1))' > "$E/unit-06.txt"`
- **Pass:** the file parses; it has a title, measures, builds and an end condition (signals-plan "Focus card"); builds include 2027 and 1717; measures include Play ANR rate, Play users, Sentry ANR users, PostHog users. No email or host in it.
- **Evidence:** `unit-06.txt`.

### T-UNIT-07 — CI runs the new tests and Jest does not
- **Proves:** `test.yml` runs the signals tests, and Jest does not pick up the `.mjs` files.
- **Do:** `grep -n "node --test" .github/workflows/test.yml > "$E/unit-07.txt"; npx jest --listTests 2>/dev/null | grep -c "signals" >> "$E/unit-07.txt"`
- **Pass:** `test.yml` runs `node --test scripts/__tests__/*.test.mjs` (the glob matches `signals-*.test.mjs`); the Jest count is 0.
- **Evidence:** `unit-07.txt`.

---

## 2. T-SCH — schema, envelope and suppression (12 cases)

All cases use `$SNAP` from T-E2E-01. Repeat T-SCH-01, 04, 07, 08, 09 on the CI artifact in T-BKT-01.

### T-SCH-01 — The envelope is complete
- **Proves:** `schemaVersion`, `generatedAt`, `date`, `dataThrough`, `tz`, `git`, `rules` and the 15 sections exist with the right form.
- **Do:** `node "$S/envelope.mjs" envelope "$SNAP" > "$E/sch-01.json"`
- **Pass:** `errors` is empty: `schemaVersion` 1; `generatedAt` ISO UTC; `dataThrough` = `date` − 1; `tz` = `America/Los_Angeles`; `git.sha` hex and `git.ref` set; `rules.lab/person/suppression/days` non-empty; all 15 section names; `extraSections` empty.
- **Evidence:** `sch-01.json`.

### T-SCH-02 — Each section has a valid status record
- **Proves:** each section has `status` in the five values, `source`, integer `ms`, `notes` array; `error` ≤ 300 characters; `partial` has notes.
- **Do:** read the `sections` table in `sch-01.json`.
- **Pass:** no section error in `errors`; required sections (`card`, `active`, `use`) are `ok` (or `partial` with notes, record as INFO); `v1Backend` is `not_configured` when `V1_DB_RO_URL` is unset; `stores` is `pending` or `ok`.
- **Evidence:** the table, copied to `sch-02.txt`.

### T-SCH-03 — The file is under 2 MB
- **Proves:** the size rule.
- **Do:** `stat -f%z "$SNAP" > "$E/sch-03.txt"` (macOS) or `wc -c < "$SNAP"`.
- **Pass:** fewer than 2,097,152 bytes. Record the size; a size over 1 MB is INFO (growth margin).
- **Evidence:** `sch-03.txt`.

### T-SCH-04 — An independent validator accepts the file
- **Proves:** the file matches the generated schema, checked by a second `ajv` instance (not `schema.mjs`).
- **Do:** `node "$S/validate.mjs" file scripts/signals/snapshot.schema.json "$SNAP" > "$E/sch-04.json"`
- **Pass:** `valid: true`. Also record whether the schema compiles under `ajv` strict mode (INFO).
- **Evidence:** `sch-04.json`.

### T-SCH-05 — The `cell` type allows only 0, an integer of 5 or more, and `"<5"`
- **Proves:** rule 3 at the type level.
- **Do:** `node "$S/validate.mjs" cell scripts/signals/snapshot.schema.json > "$E/sch-05.json"`
- **Pass:** valid: `0`, `5`, `6`, `1000`, `"<5"`. Invalid: `1`, `2`, `3`, `4`, `-1`, `2.5`, `5.5`, `"5"`, `"<4"`, `"4"`, `""`, `true`. Record `null` as INFO (the spec allows no null cell). If the schema has no `$defs.cell` or `definitions.cell`, FAIL.
- **Evidence:** `sch-05.json`.

### T-SCH-06 — Every count field uses `cell`
- **Proves:** a small value in any section fails validation, so the type is applied everywhere, not only defined.
- **Do:** `for n in card active use weekly retention funnel content restore engagement platforms focus stores v1Backend; do for v in 3 1 4; do node "$S/validate.mjs" mutate scripts/signals/snapshot.schema.json "$SNAP" $n $v; done; done > "$E/sch-06.jsonl"`. For one section also run `check.mjs --file=<mutated copy>` (write the copy with the same mutation) and record its exit code.
- **Pass:** each line with a `mutated` path has `valid: false`. A section with no data (status not ok) is skipped (record). `check.mjs` exits 1 on the mutated copy.
- **Evidence:** `sch-06.jsonl`, the `check.mjs` output.

### T-SCH-07 — No small cell in the real file
- **Proves:** no install, user or device count from 1 to 4 appears anywhere.
- **Do:** `node "$S/scan.mjs" cells "$SNAP" > "$E/sch-07.json"`
- **Pass:** `violation` is 0. Each `review` hit has a written reason that it is not a person count (for example a surah number or a page number in a row label). An unexplained hit is a FAIL.
- **Evidence:** `sch-07.json` and the review notes.

### T-SCH-08 — An event count follows its installs
- **Proves:** "an event count is suppressed when the installs behind it are 1 to 4".
- **Do:** `node "$S/scan.mjs" pairs "$SNAP" > "$E/sch-08.json"`; then check by hand the row tuples in `content` (for example `[label, installs, events, extra]`): where installs is `"<5"`, events and extra must be `"<5"` or null.
- **Pass:** `violations` 0, `checked` > 0 (the `use` daily series at least). Row tuples: no event count next to `"<5"` installs.
- **Evidence:** `sch-08.json`, the tuple notes.

### T-SCH-09 — Rates follow the rate rules
- **Proves:** rule 4: `{num, den, value, lowN}`; `value` null for `"<5"` or `den` 0; `lowN` true when `den` is 5 to 29.
- **Do:** `node "$S/scan.mjs" rates "$SNAP" > "$E/sch-09.json"`
- **Pass:** `problems` 0 and `checked` > 0 (retention shares at least). The `den "<5"` lines are INFO (the spec does not define `lowN` there).
- **Evidence:** `sch-09.json`.

### T-SCH-10 — A missing event is `notInstrumented`, not 0
- **Proves:** rule 8.
- **Do:** `node -e 'const s=require(process.argv[1]); const c=s.sections.content.data; console.log(JSON.stringify({bookmarks:c.bookmarks, highlights:c.highlights, eng:(s.sections.engagement.data||{})}).slice(0,2000))' "$SNAP" > "$E/sch-10.txt"`; also `grep -o '"notInstrumented"' "$SNAP" | wc -l`.
- **Pass:** `content` bookmarks and highlights hold `"notInstrumented"` (not 0, not an empty list without the marker). The engagement section keeps the script's `notInstrumented` list for each build.
- **Evidence:** `sch-10.txt`.

### T-SCH-11 — The `card` section suppresses its small counts
- **Proves:** "Small cells suppressed" in the card section: FAILURES rows, crash users, the people split, A/B and ANR device counts.
- **Do:** run `node --dns-result-order=ipv4first scripts/daily-card.mjs --json --sections=triage --no-owner > "$E/card-raw.json"` within 10 minutes of the snapshot. List every count of 1 to 4 in the raw output with its path, and look up the same path in `sections.card.data`.
- **Pass:** each raw count of 1 to 4 under a person, user or device key is `"<5"` in the snapshot. Counts of checks (for example "3 pass") stay as they are. Example from the 2026-10-18 card: "4 Android · never got in" must be `"<5"`.
- **Evidence:** `sch-11.txt` (path, raw value, snapshot value).

### T-SCH-12 — Complementary disclosure (INFO)
- **Proves:** nothing by itself; it records whether a suppressed value can be recovered by subtraction.
- **Do:** for each place with a total and a full split (total, iOS, Android; cohort and retained), find a split cell `"<5"` where the total and the other split are numbers.
- **Pass:** INFO. Record each case (path and day). The spec has no secondary suppression rule.
- **Evidence:** `sch-12.txt`.

---

## 3. T-REC — independent recomputation (11 cases)

My own HogQL queries recompute at least six numbers of the snapshot. Every query excludes lab devices, counts
`person_id` as an install, uses LA calendar days, and uses `count(DISTINCT …)` (exact).

**Ingestion cut-off.** PostHog keeps adding events with past timestamps (offline phones). The DAU of 2026-10-17
was 697 at 19:54 UTC on 2026-10-18 and 701 at 02:52 UTC on 2026-10-19. So each query takes `{{ASOF}}` and counts
only events with `created_at` (PostHog's ingestion time) up to it.

**Pass rule for every T-REC case:** run the query with `ASOF=$RUN_END`. PASS when the snapshot value equals it. When the
snapshot is lower, run it again with `ASOF=$RUN_START`; PASS when `value(RUN_START) ≤ snapshot ≤ value(RUN_END)`.
Any other result is a FAIL. A value of 1–4 must appear as `"<5"` in the snapshot. Record both query outputs.

### T-REC-01 — DAU, WAU and MAU for `dataThrough`
- **Proves:** the `active` series is right on its last day.
- **Do:** `H "$S/q/q-active.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-01.json"`; read `active` total DAU, WAU, MAU at `$DT` from the snapshot. Repeat for `$DT3`.
- **Pass:** the T-REC pass rule for the 6 numbers. WAU = 7 LA days ending that day and MAU = 30 LA days ending that day. If the snapshot uses another window, FAIL and name the window.
- **Evidence:** `rec-01.json`, the snapshot values.

### T-REC-02 — The platform split of DAU
- **Proves:** iOS (iPadOS included) + Android is consistent with the total.
- **Do:** `H "$S/q/q-active-platform.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-02.json"`
- **Pass:** the total passes T-REC-01. The snapshot iOS equals `ios_rule_first` or `ios_rule_anyios` (record which); iOS + Android + unknown = total (when the snapshot has an unknown bucket) or iOS + Android = total. Another rule is INFO (spec gap), not FAIL, while the sums hold.
- **Evidence:** `rec-02.json`.

### T-REC-03 — One day's `use` numbers
- **Proves:** events and installs of the five USE events on a calendar day.
- **Do:** `H "$S/q/q-use-day.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-03a.json"; H "$S/q/q-use-day.sql" --sub D=$DT3 --sub ASOF=$RUN_END > "$E/rec-03b.json"`
- **Pass:** the T-REC pass rule for `meaningful_listen` events and installs on both days (4 numbers). The other four events are recorded; a mismatch there is also a FAIL.
- **Evidence:** `rec-03a.json`, `rec-03b.json`.

### T-REC-04 — One week's `weekly` numbers
- **Proves:** new installs, listeners, listens, pages read, completed and WAU for the last complete LA week.
- **Do:** `H "$S/q/q-cohort.sql" --sub W=$W_LAST --sub END=$D --sub ASOF=$RUN_END > "$E/rec-04a.json"; H "$S/q/q-weekly-listeners.sql" --sub W=$W_LAST --sub ASOF=$RUN_END > "$E/rec-04b.json"`
- **Pass:** `cohort` = the snapshot new installs of week `$W_LAST`; `listeners`, `listens`, `pages_read`, `completed`, `wau_week` equal the snapshot values of that week (T-REC pass rule).
- **Evidence:** `rec-04a.json`, `rec-04b.json`.

### T-REC-05 — Retention shares
- **Proves:** D7 (and D2, D28, "came back on a 2nd day") of mature cohorts, and `null` for an immature cohort.
- **Do:** `for w in $W_D7 $W_D2 $W_D28 $W_IMMATURE_D7; do H "$S/q/q-cohort.sql" --sub W=$w --sub END=$D --sub ASOF=$RUN_END; done > "$E/rec-05.jsonl"`
- **Pass:** for `$W_D7`: snapshot D7 `num` = `d7`, `den` = `cohort`, `value` = `d7/cohort` (±0.0005). For `$W_D2`: D2. For `$W_D28`: D28 and "came back". For `$W_IMMATURE_D7`: snapshot D7 `value` is `null`.
- **Evidence:** `rec-05.jsonl`. Reference: week 2026-09-21 had 1219 installs, D2 187, D7 167, came back 499 (query of 2026-10-19, `END` 2026-10-18).

### T-REC-06 — Funnel "Opened" and the install total
- **Proves:** the funnel counts for all installs and for installs at least 30 days old.
- **Do:** `H "$S/q/q-funnel.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-06.json"`
- **Pass:** snapshot all-installs total = `installs`; Opened = `opened`; Past loading, Started, Really used equal theirs. For Installed, Logged in and the 30-day age, record which variant matches (INFO, spec gap); a match with neither variant is a FAIL. Still monthly active + Churned = installs.
- **Evidence:** `rec-06.json`.

### T-REC-07 — The top reciter
- **Proves:** the `content` reciter ranking and its installs for 30 days and since 2026-08-03.
- **Do:** `H "$S/q/q-reciters.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-07a.json"; H "$S/q/q-reciters-since.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-07b.json"`
- **Pass:** the snapshot's first reciter row has the same reciter, installs (listeners) and events as row 1 of each query. The top 5 order is the same. If the snapshot counts installs with another event, FAIL and name it.
- **Evidence:** `rec-07a.json`, `rec-07b.json`.

### T-REC-08 — Restore totals
- **Proves:** the `restore` totals since 2026-08-12.
- **Do:** `H "$S/q/q-restore.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-08.json"`
- **Pass:** checked, merged and skipped totals (events and installs) equal the snapshot.
- **Evidence:** `rec-08.json`.

### T-REC-09 — `use` 30-day totals
- **Proves:** the 30-day totals are the 30 LA days that end on `dataThrough`, and they equal the sum of the daily cells.
- **Do:** `H "$S/q/q-use-30d.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/rec-09.json"`; sum the last 30 daily event cells for each event in the snapshot.
- **Pass:** the snapshot 30-day events and installs equal the query. The daily sum equals the 30-day events when no daily cell is `"<5"`. A 30-day total that matches a trailing 720-hour window instead is a FAIL (rule 5).
- **Evidence:** `rec-09.json`, the sums.

### T-REC-10 — The sections agree with each other
- **Proves:** the page and the brief cannot disagree, because one number has one value in the file.
- **Do:** compare in the snapshot:
  1. `weekly` new installs of `$W_LAST` = `retention` cohort size of `$W_LAST`.
  2. `weekly` WAU of `$W_LAST` = `active` WAU on `$SUN_LAST` (both are the 7 LA days Monday to Sunday).
  3. `funnel` Still monthly active (all installs) = `active` MAU on `$DT`.
  4. `platforms` v2 installs (iOS, Android) = `funnel` all installs by platform.
  5. `platforms` v2 30-day actives = `active` MAU on `$DT` by platform.
  6. `use` 30-day `meaningful_listen` installs = `content` 30-day listener total (if `content` has one).
- **Pass:** each pair is equal. A pair whose definitions differ by the spec (for example a different platform rule) is INFO with the reason.
- **Evidence:** `rec-10.txt`.

### T-REC-11 — Late ingestion (diagnostic)
- **Proves:** a T-REC mismatch comes from late events, not from the code.
- **Do:** on a mismatch only: `H "$S/q/q-late.sql" --sub D=<day> --sub ASOF=$RUN_START > "$E/rec-11.json"`
- **Pass:** INFO. Record the late events and persons for the day. When they explain the whole difference, the original case is PASS with a note.
- **Evidence:** `rec-11.json`.

---

## 4. T-LAB — lab exclusion (3 cases)

### T-LAB-01 — Lab devices are not in DAU
- **Proves:** rule 1 for `active`.
- **Do:** `H "$S/q/q-lab.sql" --sub D=$DT --sub ASOF=$RUN_END > "$E/lab-01.json"`
- **Pass:** `lab_persons` > 0 (else pick an earlier day with lab traffic and record it); snapshot DAU on that day = `organic_persons`; snapshot DAU ≠ `all_persons` when `all_persons` > `organic_persons`.
- **Evidence:** `lab-01.json` (device names list: names of our own test devices only).

### T-LAB-02 — Lab devices are not in `use`
- **Proves:** rule 1 for an event series.
- **Do:** from `lab-01.json` take `lab_listeners`; compare the snapshot `meaningful_listen` installs on that day with `rec-03a.json` (organic).
- **Pass:** the snapshot equals the organic value (T-REC-03). If `lab_listeners` is 0 on that day, use `playback_started` or another day with lab listens, and record it.
- **Evidence:** `lab-02.txt`.

### T-LAB-03 — The rule text and the engagement split
- **Proves:** the file states the lab rule, and the engagement section keeps lab users separate.
- **Do:** `node -e 'const s=require(process.argv[1]); console.log(s.rules.lab); console.log(JSON.stringify((s.sections.engagement.data||{})).slice(0,1500))' "$SNAP" > "$E/lab-03.txt"`
- **Pass:** `rules.lab` names `scripts/lib/lab-exclusion.mjs` or its devices (Pixel 3, OnePlus8Pro, sdk_gphone, simulator, emulator). Each engagement build shows `users` and `labUsers` as separate fields.
- **Evidence:** `lab-03.txt`.

---

## 5. T-CAL — LA calendar and determinism (8 cases)

### T-CAL-01 — `date` is the LA date of the run
- **Proves:** `date` = the LA date of `generatedAt` (without `--date`), and `dataThrough` = `date` − 1.
- **Do:** read `laDateOfGeneratedAt`, `date`, `dataThrough` in `sch-01.json`.
- **Pass:** `date` = `laDateOfGeneratedAt`; `dataThrough` = `date` − 1.
- **Evidence:** `sch-01.json`.

### T-CAL-02 — Daily series end at `dataThrough`
- **Proves:** rule 5 for every daily series.
- **Do:** `node "$S/envelope.mjs" series "$SNAP" > "$E/cal-02.json"`
- **Pass:** each `days` list in `active`, `use`, `restore` ends at `dataThrough`, has no duplicate and no gap, and `afterDataThrough` is 0. `active` and `use` have 120 days. Lists in `card`, `stores`, `health`, `engagement`, `focus` are INFO (run-time or lagged sources; see spec gap 1).
- **Evidence:** `cal-02.json`.

### T-CAL-03 — Weeks start on Monday
- **Proves:** rule 5 for weeks.
- **Do:** read the `weeks` lists in `cal-02.json` (`weekly`, `retention`).
- **Pass:** `allMondays` true, steps of 7 days, the first week contains the first organic event (LA week of 2026-05-04, from the reference data). Record how the partial week that contains `dataThrough` appears (left out, or present and flagged) — INFO.
- **Evidence:** `cal-02.json`.

### T-CAL-04 — The host time zone does not change `date`
- **Proves:** the LA date comes from America/Los_Angeles, not from the machine.
- **Do:** run between 00:00 and 07:00 UTC (when the LA date and the UTC date differ). Run `TZ=UTC`, `TZ=Asia/Tokyo` and `TZ=America/New_York` `node --dns-result-order=ipv4first scripts/signals/snapshot.mjs` (with a section filter if the CLI has one). Keep each file. If the run cannot wait for that window, use the clock preload: `FAKE_NOW=2026-10-19T05:00:00Z TZ=Asia/Tokyo node --import "$S/fake-now.mjs" scripts/signals/snapshot.mjs` and check only the dates (optional sections may fail on token clocks).
- **Pass:** all runs give the same `date` (the LA date, for the preload `2026-10-18`) and `dataThrough` (`2026-10-17`).
- **Evidence:** `cal-04.txt` (TZ, date, dataThrough for each run).

### T-CAL-05 — Day labels across a daylight-saving change
- **Proves:** the day list has no duplicate or gap on a 23-hour or 25-hour LA day.
- **Do:** `node --dns-result-order=ipv4first scripts/signals/snapshot.mjs --date=2026-03-10`, then `envelope.mjs series` on the file (the series covers 2026-03-08). Also try `--date=2026-11-03` (covers 2026-11-01); a refusal of a future date is INFO. After 2026-11-02, recompute DAU for 2026-11-01 with `q-active.sql`.
- **Pass:** `dupes` 0 and steps of 1 day in every daily list; all week labels are Mondays. On or after 2026-11-02 the DAU of 2026-11-01 passes the T-REC rule.
- **Evidence:** `cal-05.json`.

### T-CAL-06 — The same date twice gives the same series
- **Proves:** determinism.
- **Do:** pick `D0 = $DT3` (3 days before `dataThrough`, so fewer late events). Run `snapshot.mjs --date=$D0` twice, 5 to 15 minutes apart. `node "$S/envelope.mjs" diff <file1> <file2> > "$E/cal-06.json"`
- **Pass:** no differences in `active`, `use`, `weekly`, `retention`, `funnel`, `content`, `restore`, `platforms` (derived), and in `date`, `dataThrough`, `rules`. Allowed: `generatedAt`, `git`, `ms`, `card`. Differences in `engagement`, `health`, `failures`, `stores`, `focus`, `v1Backend` are INFO (run-time sources; spec gap 1). A difference in a calendar series that `q-late.sql` explains is PASS with a note; else FAIL. A platform split that changes between the two runs points to a non-deterministic `any()` (FAIL).
- **Evidence:** `cal-06.json`.

### T-CAL-07 — Retention maturity is measured from `dataThrough`
- **Proves:** a cohort's `null` or value depends on `dataThrough`, not on the hour of the run.
- **Do:** for each retention week `M` in the snapshot, compute the expected maturity: D2 mature when `M + 8 ≤ dataThrough`; D7 when `M + 14 ≤ dataThrough`; D28 and "came back" when `M + 35 ≤ dataThrough`. Compare with `value === null`. Also compare the two files of T-CAL-06.
- **Pass:** every week matches the expected pattern; the two runs of T-CAL-06 give the same pattern. A D2 boundary week that follows the run hour (48 hours before `now`) is a FAIL (spec gap 3).
- **Evidence:** `cal-07.txt` (week, expected, actual for D2, D7, D28).

### T-CAL-08 — A day keeps its value when the run date moves
- **Proves:** the series for an old day does not change with `date`.
- **Do:** run `snapshot.mjs --date=$DT3` and compare its `active` and `use` values with `$SNAP` for each day up to `$DT3 − 3` (the overlap).
- **Pass:** equal, except differences that `q-late.sql` explains.
- **Evidence:** `cal-08.txt`.

---

## 6. T-CARD — card match and streak (11 cases)

The card layout of 2026-10-12 and later has the people line, ACTIVE (Today, Yesterday, Day before × DAU, WAU, MAU)
and USE (Recitations, Heard properly, Finished, Mushaf pages × day, week, month): 24 numbers. Cards before
2026-10-12 use the old layout.

### T-CARD-01 — `check.mjs` reads real cards correctly
- **Proves:** the parser reads 24 numbers from real cards, as an independent parser does.
- **Do:** for `D` in `2026-10-12 2026-10-15 2026-10-18` (and one later day): `node "$S/synth-check.mjs" "$SNAP" "$S/cards-parsed.json" $D "$E/synth-$D.json"`, then `node scripts/signals/check.mjs --date=$D --file="$E/synth-$D.json" > "$E/card-01-$D.txt" 2>&1; echo "exit=$?" >> "$E/card-01-$D.txt"` (use the gh shim: `PATH="$S/bin:$PATH"`).
- **Pass:** `cardFound: true`, `valid: true`, `match: true`, `diffs` empty, for each day. If the output shows the number of compared fields, it is 24. If `synth-check.mjs` stops on the card data shape, adapt it to the shape it prints, and record the change.
- **Evidence:** `card-01-<D>.txt`, `synth-<D>.json`.

### T-CARD-02 — A real difference is a mismatch that names the field
- **Proves:** the check is not vacuous.
- **Do:** make `synth` files for 2026-10-18 with one offset each: `active.Today.dau=+40`, `use.Recitations.month=+5000`, `ios=+300`. Run `check.mjs` on each.
- **Pass:** each run reports `match: false` with exactly one diff, and the diff names that field (ACTIVE Today DAU, USE Recitations month, people iOS).
- **Evidence:** `card-02-*.txt`.

### T-CARD-03 — The tolerance is max(5, 3% of b)
- **Proves:** the boundary of the match rule.
- **Do:** use the 2026-10-18 card (DAU Today 731, MAU Today 8088, Finished day 1604). Make `synth` files with these offsets on one field each and run `check.mjs`:

  | Field (card value) | Offset | Expected |
  |---|---|---|
  | active.Today.dau (731) | +21 | match (21 ≤ 21.9 and ≤ 22.6) |
  | active.Today.dau (731) | +23 | mismatch (23 > 21.9 and > 22.6) |
  | active.Today.dau (731) | +22 | INFO: match only if b = the snapshot value (22 ≤ 22.6) |
  | active.Today.mau (8088) | −242 | match |
  | active.Today.mau (8088) | −250 | mismatch |
  | use.Finished.day (1604) | +48 | match |
  | use.Finished.day (1604) | +49 | mismatch |
- **Pass:** each row as expected; the INFO row records which side is `b`. A value of 0 on the card: offset +5 matches and +6 does not (use a synthetic card text only if a real 0 is absent; INFO).
- **Evidence:** `card-03.txt`.

### T-CARD-04 — `"<5"` in the snapshot against a small card value (INFO)
- **Proves:** how the check treats a suppressed cell.
- **Do:** in a `synth` file set one card field to `"<5"` (for example Android people) and run `check.mjs` against a card where that value is large (2835) and, if the check has a parser entry point, against a card text where it is 3.
- **Pass:** INFO for the small case (spec gap 11). The large case must be a mismatch. Proposed rule: `"<5"` matches a card value from 0 to 9 (any value in 1–4 within 5).
- **Evidence:** `card-04.txt`.

### T-CARD-05 — An old-layout card does not match by default
- **Proves:** no vacuous match when the parser finds no ACTIVE or USE block.
- **Do:** `synth` cannot fill an old card, so copy `$SNAP`, set `date` to 2026-10-05 and `dataThrough` to 2026-10-04, and run `check.mjs --date=2026-10-05 --file=<copy>`.
- **Pass:** `match: false` (or a clear parse error); never `match: true` with fewer than 24 compared fields.
- **Evidence:** `card-05.txt`.

### T-CARD-06 — A day without a card
- **Proves:** `cardFound: false` gives `match: false`.
- **Do:** copy `$SNAP` with `date` 2026-10-03 (no card exists for that date) and run `check.mjs --date=2026-10-03 --file=<copy>`.
- **Pass:** `cardFound: false`, `match: false`; the output says the card is missing. Record the exit code (INFO, spec gap 11).
- **Evidence:** `card-06.txt`.

### T-CARD-07 — `--allow-missing`
- **Proves:** a missing snapshot is an invalid day with a warning, and the first day does not fail.
- **Do:** `node scripts/signals/check.mjs --date=2026-01-02 --file="$E/does-not-exist.json" --allow-missing; echo exit=$?` and the same without `--allow-missing`.
- **Pass:** with the flag: exit 0, a `::warning::` line, a result with `valid: false`. Without the flag: exit 1.
- **Evidence:** `card-07.txt`.

### T-CARD-08 — An invalid file
- **Proves:** an invalid file gives `valid: false`, errors, and exit 1.
- **Do:** use the mutated copy of T-SCH-06 and a copy with `schemaVersion: 2`: `check.mjs --date=$D --file=<copy>`.
- **Pass:** exit 1; `valid: false`; `errors` names the bad path.
- **Evidence:** `card-08.txt`.

### T-CARD-09 — The streak rule
- **Proves:** `--streak` counts consecutive good days and stops at a bad or missing day.
- **Do:** if `check.mjs` can read checks from a local folder (an option or `build/signals/checks/`), make check files and run `--streak` for each set. Else run the unit test of T-UNIT-04 (d) and record that the bucket path is tested only in CI (T-BKT-05). Sets (newest day = yesterday, LA):

  | Set | Days (oldest → newest) | Expected |
  |---|---|---|
  | A | 7 × (valid, match) | 7 |
  | B | 3 good, 1 `match: false`, 3 good | 3 |
  | C | 3 good, 1 missing file, 3 good | 3 |
  | D | 6 good, newest `valid: false, match: true` | 0 |
  | E | 6 good, newest `cardFound: false` | 0 |
  | F | 7 good, but the newest file is 2 days old (yesterday missing) | INFO (spec gap 11; proposed 0) |
  | G | 7 good, two files for one date (rerun) | 7 (the latest file of that date wins) |
- **Pass:** sets A–E and G as expected.
- **Evidence:** `card-09.txt`.

### T-CARD-10 — Which comment counts (INFO)
- **Proves:** the check reads the card of the open `ops` issue "Daily card", not the shadow issue, and states its rule for two comments of one date.
- **Do:** with the gh shim on `PATH`, run T-CARD-01 again and read `$GH_SHIM_LOG`.
- **Pass:** INFO. Record the issue number it read (expected #510), that it did not read "Daily card (shadow)", and that all calls are reads.
- **Evidence:** `card-10.txt`, `gh-calls.log`.

### T-CARD-11 — The real check of a live day
- **Proves:** the live snapshot matches its own day's card.
- **Do:** after the card for `$D` posts (about 20:15 UTC): `node scripts/signals/check.mjs --date=$D --file="$SNAP"`.
- **Pass:** `match: true`. On a mismatch, record each diff and the time between `generatedAt` and the card comment's `created_at`.
- **Evidence:** `card-11.txt`.

---

## 7. T-ISO — failure isolation (6 cases)

No code change is needed for cases 01–04. Cases 05–06 need a fault hook; the plan asks the implementer for
`SIGNALS_FAIL=<section>[,<section>]` (the named section's `collect` throws "injected failure") and
`SIGNALS_INJECT_SMALL=<section>` (one cell of that section becomes 3 before validation). If the hooks do not exist,
cases 05–06 fall back to the unit tests of T-UNIT-04 (b) and are marked "covered by unit test only".

### T-ISO-01 — A bad Play key fails only the Play sections
- **Proves:** an optional failure does not stop the run, and its error carries no secret.
- **Do:** `CANARY_1=CANARY-PLA GOOGLE_PLAY_SA_JSON='CANARY-PLAY-7781 not json' node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/iso-01.out" 2>&1; echo exit=$? >> "$E/iso-01.out"`; then `envelope.mjs envelope` on the file and `CANARY_1=CANARY-PLA node "$S/scan.mjs" secrets <file> "$E/iso-01.out"`.
- **Pass:** exit 0; a `::warning::` line for each failed optional section; `stores` and `focus` are `error` or `partial`; `card`, `active`, `use` are `ok`; the canary prefix `CANARY-PLA` is in no file and no log (Node's JSON parse error quotes the first 10 characters of the input, so a raw error message leaks).
- **Evidence:** `iso-01.out`, the envelope table, the scan.

### T-ISO-02 — A bad Sentry token fails only the Sentry inputs
- **Proves:** a second optional failure path.
- **Do:** `SENTRY_READ_TOKEN=invalid-token-for-test node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/iso-02.out" 2>&1; echo exit=$? >> "$E/iso-02.out"`
- **Pass:** exit 0; `health` is `error`; `failures` and `focus` are `partial` or `error` with notes; the required sections stay `ok`. INFO: whether `card` shows `partial` (daily-card skips a failed Sentry call silently, so the card may read `ok` with no crash rows).
- **Evidence:** `iso-02.out`, the envelope table.

### T-ISO-03 — A bad PostHog token fails the run
- **Proves:** a failed required section gives exit 1, and the error is short and clean.
- **Do:** `CANARY_3=phx_CANARYTOKEN9034 POSTHOG_PERSONAL_API_TOKEN=phx_CANARYTOKEN9034 node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/iso-03.out" 2>&1; echo exit=$? >> "$E/iso-03.out"`
- **Pass:** exit 1; `card`, `active`, `use` are `error` with a message of 300 characters or fewer; the canary is in no output (scan with `CANARY_3`). Record whether a local file was still written (INFO) and that no upload was tried (no `--upload`).
- **Evidence:** `iso-03.out`, the scan.

### T-ISO-04 — PostHog unreachable
- **Proves:** an unreachable source fails fast and does not hang the job.
- **Do:** `time POSTHOG_HOST=https://127.0.0.1:9 node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/iso-04.out" 2>&1`
- **Pass:** exit 1 within 10 minutes; each PostHog section is `error`. Record the run time.
- **Evidence:** `iso-04.out`.

### T-ISO-05 — An invalid result exits 1
- **Proves:** a file that fails the schema is not written as valid and the run exits 1.
- **Do:** with the hook: `SIGNALS_INJECT_SMALL=active node scripts/signals/snapshot.mjs`. Without the hook: T-CARD-08 covers `check.mjs`; mark the snapshot half "unit test only".
- **Pass:** exit 1; the output names the validation error; with `--upload` nothing is uploaded (check the log).
- **Evidence:** `iso-05.out`.

### T-ISO-06 — A throwing section does not stop the others
- **Proves:** "a section never throws to the caller".
- **Do:** with the hook: `SIGNALS_FAIL=weekly node scripts/signals/snapshot.mjs` (optional: exit 0, warning) and `SIGNALS_FAIL=use` (required: exit 1). Without the hook: the unit test of T-UNIT-04 (b).
- **Pass:** the named section is `error` with "injected failure"; every other section has its normal status; exit codes as stated.
- **Evidence:** `iso-06.out`.

---

## 8. T-SEC — secrets and CI (8 cases)

### T-SEC-01 — CI without the PostHog secrets passes with a notice
- **Proves:** the "as Phase 0 does" rule.
- **Do:** `env -u POSTHOG_PERSONAL_API_TOKEN -u POSTHOG_PROJECT_ID -u POSTHOG_HOST CI=true GITHUB_ACTIONS=true node --dns-result-order=ipv4first scripts/signals/snapshot.mjs --upload > "$E/sec-01.out" 2>&1; echo exit=$? >> "$E/sec-01.out"`. Then the same without `CI` and `GITHUB_ACTIONS` (INFO).
- **Pass:** exit 0; a `::notice::` line; no PostHog call and no upload attempt in the output. The local case is INFO (spec gap 17).
- **Evidence:** `sec-01.out`.

### T-SEC-02 — No secret value in any output
- **Proves:** rule "no secrets" for the file and the logs.
- **Do:** `node "$S/scan.mjs" secrets "$SNAP" "$E"/*.out "$E"/*.stdout "$E"/*.stderr > "$E/sec-02.json"` (the env file is loaded, so the scan knows the values; it prints names only).
- **Pass:** `hits` 0. `secretValuesChecked` lists at least the PostHog token, the Sentry token and the Play key.
- **Evidence:** `sec-02.json`.

### T-SEC-03 — No secret pattern in any output
- **Proves:** the same for secrets that the scan has no value for (CI keys are separate copies).
- **Do:** included in `sec-02.json` (patterns: Bearer, `phx_`, `sntr*_`, PEM header, `"private_key"`, a MongoDB URL with a password, AWS key, GitHub token).
- **Pass:** no pattern hit.
- **Evidence:** `sec-02.json`.

### T-SEC-04 — The workflow file is valid and minimal
- **Proves:** the YAML parses and has the schedule, inputs, permissions and steps of the spec.
- **Do:** `node -e 'const y=require(require.resolve("yaml",{paths:[process.cwd()]})); const w=y.parse(require("fs").readFileSync(".github/workflows/signals-snapshot.yml","utf8")); console.log(JSON.stringify({on:w.on, permissions:w.permissions, concurrency:w.concurrency||null, jobs:Object.fromEntries(Object.entries(w.jobs).map(([k,j])=>[k,{permissions:j.permissions||null,timeout:j["timeout-minutes"]||null,steps:j.steps.map(s=>({name:s.name,uses:s.uses,run:s.run,if:s.if,with:s.with,envKeys:Object.keys(s.env||{})}))}]))},null,1))' > "$E/sec-04.json"`
- **Pass:** cron is exactly `30 19 * * *`; `workflow_dispatch` has an input `date`; permissions are exactly `contents: read` and `issues: read` (workflow or job level, nothing more); steps in order: checkout, Node 24, `npm ci`, `snapshot.mjs --upload`, `check.mjs --date=<yesterday> --upload --allow-missing`, `check.mjs --streak`, upload artifact with `retention-days: 14`; the env maps the secrets the spec lists (POSTHOG_HOST, POSTHOG_PERSONAL_API_TOKEN, POSTHOG_PROJECT_ID, SENTRY_READ_TOKEN, GOOGLE_PLAY_SA_JSON, APP_STORE_CONNECT_API_KEY_ID, APP_STORE_CONNECT_API_KEY_P8_B64, APP_STORE_CONNECT_ISSUER_ID, 4 × SIGNALS_R2_*, V1_DB_RO_URL) and `GH_TOKEN` from the job token; no `run` line echoes a secret. Each mapped secret exists: `gh secret list -R omar-zarka/qariah-v2` (names only; on 2026-10-18 all existed except `V1_DB_RO_URL`). INFO: `timeout-minutes`, `concurrency`, `if:` on the check and artifact steps after a snapshot failure, `--dns-result-order=ipv4first`.
- **Evidence:** `sec-04.json`, the secret name list.

### T-SEC-05 — A workflow linter (optional)
- **Proves:** GitHub expressions and action inputs are valid.
- **Do:** only with the owner's OK to download a tool: `npx --yes @action-validator/cli .github/workflows/signals-snapshot.yml`, or `actionlint` if installed.
- **Pass:** no error. Without the OK: BLOCKED (T-SEC-04 and T-SEC-06 still cover the file).
- **Evidence:** `sec-05.txt`.

### T-SEC-06 — GitHub accepts the workflow (after merge)
- **Proves:** GitHub parsed the file and the schedule is active.
- **Do:** `gh workflow view signals-snapshot.yml -R omar-zarka/qariah-v2 > "$E/sec-06.txt"; gh api repos/omar-zarka/qariah-v2/actions/workflows/signals-snapshot.yml --jq '{state, path}' >> "$E/sec-06.txt"`
- **Pass:** `state` is `active`; no "invalid workflow file" error on its runs.
- **Evidence:** `sec-06.txt`.

### T-SEC-07 — The CI log has no secret (after merge)
- **Proves:** the real job prints no secret and states its warnings.
- **Do:** `gh run view <run id> -R omar-zarka/qariah-v2 --log > "$E/ci-run.log"; node "$S/scan.mjs" secrets "$E/ci-run.log" > "$E/sec-07.json"; grep -E "::(warning|notice|error)::" "$E/ci-run.log" > "$E/sec-07-annotations.txt"`
- **Pass:** no pattern hit (GitHub masks the exact values as `***`; the patterns catch derived forms). Each `::warning::` names a section that is not `ok`.
- **Evidence:** `sec-07.json`, `sec-07-annotations.txt`.

### T-SEC-08 — The job only reads GitHub
- **Proves:** `issues: read` is enough, and no step tries a GitHub write.
- **Do:** run T-E2E-01, T-CARD-01 and T-EXIST-05 with `PATH="$S/bin:$PATH"`; read `$GH_SHIM_LOG`.
- **Pass:** no `BLOCKED` line. Every logged call is a read.
- **Evidence:** `gh-calls.log`.

---

## 9. T-V1 — the v1Backend guard (6 cases)

The owner's DigitalOcean login (DO_USER, DO_PASS) has write roles, so it is the negative test. `v1.mjs` builds the
URL in memory from `.env.local` and `.env.db`; it never prints the user, the password or the host. Do not create
a database user.

### T-V1-01 — Without `V1_DB_RO_URL` the section is `not_configured`
- **Proves:** the default state, with no connection attempt.
- **Do:** read `sections.v1Backend` in `$SNAP` (T-E2E-01 runs without the variable).
- **Pass:** `status: not_configured`; no `data` numbers; the notes say which variable is missing.
- **Evidence:** `v1-01.txt`.

### T-V1-02 — An unreachable URL fails cleanly and hides its password
- **Proves:** a connection error is optional, short and secret-free.
- **Do:** `CANARY_2=CANARY-V1-5523 V1_DB_RO_URL='mongodb://canaryuser:CANARY-V1-5523@127.0.0.1:9/test?serverSelectionTimeoutMS=3000' node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/v1-02.out" 2>&1; echo exit=$? >> "$E/v1-02.out"`; scan the file and the output with `CANARY_2`.
- **Pass:** exit 0; `v1Backend` is `error` with a message of 300 characters or fewer; the canary is in no file and no log; the other sections are not affected.
- **Evidence:** `v1-02.out`, the scan.

### T-V1-03 — The write login really has write actions (probe)
- **Proves:** the negative test uses a login that the guard must refuse.
- **Do:** `node "$S/v1.mjs" probe > "$E/v1-03.json"` (one read-only `connectionStatus` command).
- **Pass:** `writeActionsPresent` is not empty (for example `insert`, `update`, `remove`). Record the role names (no user name).
- **Evidence:** `v1-03.json`.

### T-V1-04 — The guard refuses the write login and queries nothing
- **Proves:** "Refuses a login that has any write action" before any data query.
- **Do:** `OUT_DIR="$E" node "$S/v1.mjs" run [section filter if the CLI has one] > "$E/v1-04.json"`; then read `sections.v1Backend` of the new file; scan the file and `v1-run.stdout`/`v1-run.stderr` with `DO_PASS` loaded (`scan.mjs secrets`).
- **Pass:** `v1Backend` is not `ok` (`error` or a refusal status, record which) and its note or error says the login has write actions; it has no counts; `dataCommands` in `v1-04.json` is empty (only handshake, `connectionStatus` and session commands ran; no `find`, `aggregate`, `count`, `distinct`, `listCollections`); exit 0; no secret hit. If `commandsStarted` is empty, grep `commandName` in `v1-run.stderr` by hand.
- **Evidence:** `v1-04.json`, `v1-run.stderr` (documents cut to 16 characters by `MONGODB_LOG_MAX_DOCUMENT_LENGTH`).

### T-V1-05 — The write-action classifier
- **Proves:** the guard accepts MongoDB's `read` role and refuses every write role.
- **Do:** list the exports of `scripts/signals/sections/v1Backend.mjs` (and `lib/`). If a classifier is exported, call it with synthetic `connectionStatus` results: (a) `read` role actions (`changeStream`, `collStats`, `dbHash`, `dbStats`, `find`, `killCursors`, `listCollections`, `listIndexes`, `listSearchIndexes`, `planCacheRead`); (b) (a) + `insert`; (c) `anyAction`; (d) (a) + `changeOwnPassword`; (e) no privileges at all.
- **Pass:** (a) accepted; (b) and (c) refused; (d) and (e) INFO (spec gap 15; proposed: refuse both). Without an export: read the unit test names for the same cases and mark "unit test only".
- **Evidence:** `v1-05.txt`.

### T-V1-06 — A read-only login is accepted (deferred)
- **Proves:** the positive path.
- **Do:** when the owner has created the read-only user (`read` on `qariah-prod` only) and set `V1_DB_RO_URL`: one local run; then `v1.mjs`-style command log on that run.
- **Pass:** `v1Backend` is `ok`; only `find`/`aggregate`/`count` style reads ran; all counts follow T-SCH-07. Until then: BLOCKED (owner action).
- **Evidence:** `v1-06.txt`.

---

## 10. T-BKT — bucket and workflow runs (6 cases, after the PR merges)

The bucket keys are not in `.env.local`, so these cases use the workflow logs and its artifact. A dispatch is a
GitHub write: run it only with the owner's OK.

### T-BKT-01 — A dispatched run writes the three keys
- **Proves:** `--upload` writes `snapshots/daily/<date>.json` and `snapshots/latest.json`; `check.mjs` writes `checks/<yesterday>.json`.
- **Do:** `gh workflow run signals-snapshot.yml -R omar-zarka/qariah-v2`; wait; `gh run view <id> --log > "$E/bkt-01.log"`; `gh run download <id> -D "$E/artifact"` (owner OK first).
- **Pass:** the run is green; the log names the three keys (with a byte size or an ETag); the artifact holds one snapshot file; T-SCH-01, 04, 07, 08, 09 and T-PRIV-01..05 pass on it.
- **Evidence:** `bkt-01.log`, the artifact checks.

### T-BKT-02 — A rerun replaces the dated file
- **Proves:** "a rerun on the same date replaces it".
- **Do:** dispatch again on the same day; compare the second log's upload lines and `generatedAt` with the first.
- **Pass:** the same key `snapshots/daily/<date>.json` is written again with the new `generatedAt`; the job does not fail on an existing key. If `check.mjs` in a later run reads the file back, its `generatedAt` is the second run's.
- **Evidence:** `bkt-02.log`.

### T-BKT-03 — An older `date` does not move `latest.json` back (INFO)
- **Proves:** how a backfill behaves (spec gap 13).
- **Do:** dispatch with input `date` = yesterday; read the log lines for `latest.json`.
- **Pass:** INFO. Record whether `latest.json` was overwritten with the older day. Proposed rule: `latest.json` moves only forward.
- **Evidence:** `bkt-03.log`.

### T-BKT-04 — The artifact lives 14 days
- **Proves:** the artifact retention.
- **Do:** `gh api repos/omar-zarka/qariah-v2/actions/runs/<id>/artifacts --jq '.artifacts[] | {name, size_in_bytes, created_at, expires_at}' > "$E/bkt-04.json"`
- **Pass:** `expires_at` − `created_at` is 14 days (± 1 day); the size is under 2 MB.
- **Evidence:** `bkt-04.json`.

### T-BKT-05 — The check and the streak run in CI
- **Proves:** the two `check.mjs` steps run on every run, and the first day passes with `--allow-missing`.
- **Do:** read the check steps in `bkt-01.log` and in the first scheduled run.
- **Pass:** the check step for yesterday ends with exit 0 (a `::warning::` when the snapshot is missing); the streak step prints a number.
- **Evidence:** `bkt-05.txt`.

### T-BKT-06 — The schedule fires each day
- **Proves:** the cron runs at about 19:30 UTC.
- **Do:** `gh run list -R omar-zarka/qariah-v2 --workflow signals-snapshot.yml --event schedule --limit 5 --json createdAt,conclusion > "$E/bkt-06.json"` on 3 days.
- **Pass:** one run each day, started between 19:30 and 20:30 UTC, conclusion `success`. Record any delay over 30 minutes (it moves the snapshot closer to or past the card).
- **Evidence:** `bkt-06.json`.

---

## 11. T-PRIV — privacy (6 cases)

### T-PRIV-01 — No email address
- **Do:** `node "$S/scan.mjs" privacy "$SNAP" > "$E/priv.json"` (one scan for cases 01–04).
- **Pass:** no `email` hit.

### T-PRIV-02 — No IP address
- **Pass:** no `ipv4` or `ipv6` hit. A dotted version string with four parts is reviewed by hand and must be a version.

### T-PRIV-03 — No person, device or install id
- **Pass:** no `uuid` hit; each `longHex` hit is `git.sha` only; no `personalKey` hit (`person_id`, `distinct_id`, `device_id`, `email`, `reviewer*`, `body`, `comment`, `review`, `text`). A `personalKey` hit with a count value only (for example a field named `text` that holds a number) is reviewed.

### T-PRIV-04 — No geography
- **Pass:** no `geoKey` hit (`country`, `territory`, `city`, `region`, `continent`, `$geoip*`, latitude, longitude, postal, `ip`) and no `geoipValue` hit. The top-level `tz` is allowed. A reciter's country from the catalog is not user geography: record it as INFO. A territory from the App Store reports is user geography: FAIL.
- **Evidence (01–04):** `priv.json`.

### T-PRIV-05 — No free text from a user
- **Proves:** rule 6 for labels and failures.
- **Do:** list each `content` reciter label that is not a name in `assets/data/catalog.json`: `node -e 'const cat=new Set(require("./assets/data/catalog.json").map(r=>r.name)); const s=require(process.argv[1]); const out=new Set(); const walk=(v,k)=>{ if(Array.isArray(v)){ if(/reciter/i.test(k||"")) v.forEach(r=>{const l=Array.isArray(r)?r[0]:(r&&(r.label||r.name)); if(typeof l==="string"&&!cat.has(l)) out.add(l)}); else v.forEach(x=>walk(x,k)); } else if(v&&typeof v==="object") for(const [kk,x] of Object.entries(v)) walk(x,kk); }; walk(s.sections.content.data,""); console.log(JSON.stringify([...out]))' "$SNAP" > "$E/priv-05.txt"`. A newer live catalog may hold a listed name; check it by hand. Then check `failures` for any `title`, `body` or free-text field from GitHub issues.
- **Pass:** every label is a catalog reciter name (or a known new catalog reciter); `failures` holds numbers, states and build lists only (issue titles hold TestFlight feedback text, which is user text).
- **Evidence:** `priv-05.txt`.

### T-PRIV-06 — The CI artifact passes the same scans
- **Do:** T-PRIV-01..05 on the T-BKT-01 artifact.
- **Pass:** as above.
- **Evidence:** `priv-06.json`.

---

## 12. T-GATE — repo gates (5 cases)

### T-GATE-01 — URL leaks
- **Do:** `bash scripts/check-url-leaks.sh > "$E/gate-01.txt" 2>&1; echo exit=$? >> "$E/gate-01.txt"`
- **Pass:** exit 0.

### T-GATE-02 — Portable paths
- **Do:** `~/.claude/bin/check-portable-paths.sh > "$E/gate-02.txt" 2>&1; echo exit=$? >> "$E/gate-02.txt"`
- **Pass:** exit 0 (no literal home, user name, `/tmp` or checkout path in `scripts/` or `.claude/`).

### T-GATE-03 — Branding
- **Do:** `bash scripts/check-branding.sh > "$E/gate-03.txt" 2>&1; echo exit=$? >> "$E/gate-03.txt"`
- **Pass:** exit 0.

### T-GATE-04 — Duplicate keys (the blocking lint step)
- **Do:** the `lint.yml` "Duplicate object keys (JS)" command on `scripts/signals scripts/__tests__ scripts/rollout-engagement.mjs scripts/release-health.mjs scripts/play-vitals.mjs`.
- **Pass:** exit 0.

### T-GATE-05 — ESLint and Prettier on the new files (advisory)
- **Do:** `npx eslint --ext .mjs scripts/signals scripts/__tests__/signals-*.test.mjs > "$E/gate-05.txt" 2>&1; node node_modules/prettier/bin/prettier.cjs --check scripts/signals docs/operations/brief-focus.json .github/workflows/signals-snapshot.yml >> "$E/gate-05.txt" 2>&1`
- **Pass:** no ESLint error (warnings are recorded); Prettier is advisory in CI, so a Prettier failure is INFO.
- **Evidence (01–05):** `gate-0N.txt`.

---

## 13. T-EXIST — changes to existing scripts (6 cases)

### T-EXIST-01 — The new retention label
- **Do:** `node --dns-result-order=ipv4first scripts/rollout-engagement.mjs > "$E/exist-01.txt" 2>&1; grep -c "came back on a 2nd day" "$E/exist-01.txt"; grep -c -i "day-2" "$E/exist-01.txt"`
- **Pass:** "came back on a 2nd day" appears once for each measurable build; "day-2" does not appear.

### T-EXIST-02 — The JSON keeps the old keys and adds D7 and D28
- **Do:** `node --dns-result-order=ipv4first scripts/rollout-engagement.mjs --json > "$E/exist-02.json"; node -e 'const j=require(process.argv[1]); for (const b of j.builds||[]) console.log(b.build, Object.keys(b).filter(k=>/retention/i.test(k)).map(k=>k+"="+JSON.stringify(b[k])).join(" "))' "$E/exist-02.json"`
- **Pass:** each measurable build has `retention`, `retentionSample`, `retentionD7`, `retentionD28` and a sample key for each of D7 and D28; each value is `null` or in [0, 1]; samples are integers ≥ 0; a value is `null` when its sample is below the config's minimum.

### T-EXIST-03 — `retention` keeps its meaning
- **Proves:** the rename did not change the old number.
- **Do:** `mkdir -p "$E/old" && git archive origin/qariah-main scripts/rollout-engagement.mjs scripts/lib docs/operations/active-rollout.json | tar -x -C "$E/old"` (the version before this PR; `git archive` changes no git state); run `node --dns-result-order=ipv4first "$E/old/scripts/rollout-engagement.mjs" --json` and the new script with `--json` within 2 minutes of each other; compare `retention` and `retentionSample` for each build.
- **Pass:** equal for each build (a difference of 1 in a sample near the 48-hour edge is INFO).

### T-EXIST-04 — `release-health --json` prints JSON only
- **Do:** `PATH="$S/bin:$PATH" node scripts/release-health.mjs --json > "$E/exist-04.json" 2> "$E/exist-04.err"; echo exit=$?; node -e 'JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log("json ok")' "$E/exist-04.json"`
- **Pass:** exit 0; stdout parses as one JSON value; it lists v2 releases with crash-free sessions and users; human table lines and "WOULD FILE" lines are not on stdout.

### T-EXIST-05 — `release-health --json` files nothing
- **Do:** read `$GH_SHIM_LOG` after T-EXIST-04; check that `GITHUB_OUTPUT` was unset.
- **Pass:** no `issue create` and no `label create` call (none `BLOCKED`); only reads (issue list for dedup) are allowed.

### T-EXIST-06 — `play-vitals rates --json`
- **Do:** `node --dns-result-order=ipv4first scripts/play-vitals.mjs rates --json --days=14 > "$E/exist-06.json"; node -e 'const j=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")); console.log(Array.isArray(j)?"array "+j.length:Object.keys(j))' "$E/exist-06.json"`
- **Pass:** stdout parses as JSON; rows carry versionCode (or the asked dims), the date and the crash and ANR rates; no human table on stdout.
- **Evidence (01–06):** `exist-0N.*`.

---

## 14. T-E2E — live end-to-end (4 cases)

### T-E2E-01 — A local run
- **Proves:** the job runs with the local keys and every section reports a status.
- **Do:**
  ```bash
  . ~/claude/.scratch/signals-phase1-testplan/env.sh
  T0=$(date -u +%FT%TZ)
  PATH="$S/bin:$PATH" /usr/bin/time -p node --dns-result-order=ipv4first scripts/signals/snapshot.mjs > "$E/e2e.stdout" 2> "$E/e2e.stderr"; echo "exit=$?" >> "$E/e2e.stdout"
  T1=$(date -u +%FT%TZ)
  F=$(ls -t build/signals/snapshot-*.json | head -1); cp "$F" "$E/"
  bash "$S/set-vars.sh" "$E/$(basename "$F")" "$T0" "$T1"
  node "$S/envelope.mjs" envelope "$E/$(basename "$F")" > "$E/e2e-sections.json"
  ```
- **Pass:** exit 0; `card`, `active`, `use` are `ok`; `stores` is `pending` or `ok`; `v1Backend` is `not_configured`; the other sections are `ok` or `partial` with notes; the file is under 2 MB. Record the wall time (`real`), each section's `ms` and status.
- **Evidence:** `e2e.stdout`, `e2e.stderr`, `e2e-sections.json`.

### T-E2E-02 — No upload without `--upload`
- **Proves:** a local run writes only `build/signals/`.
- **Do:** read `e2e.stdout` and `e2e.stderr`.
- **Pass:** no upload line and no bucket error; the local file path is `build/signals/snapshot-<date>.json`.
- **Evidence:** `e2e.stdout`.

### T-E2E-03 — The dispatched CI run (after merge)
- **Proves:** the live validation for the PR: every section's status, run time and size in production conditions.
- **Do:** T-BKT-01; copy the section table from the artifact with `envelope.mjs envelope`.
- **Pass:** as T-E2E-01, on the artifact; the run time is recorded; the PR body gets the table.
- **Evidence:** `e2e-03.json`.

### T-E2E-04 — The exit criterion over 7 days
- **Proves:** Phase 1 is done: `check.mjs --streak` reports 7.
- **Do:** each day, read the streak line of that day's scheduled run (T-BKT-05) and record the day's `checks/<date>.json` result from the log.
- **Pass:** the streak reaches 7. Each broken day has a written cause (snapshot, card, timing, or tolerance).
- **Evidence:** `e2e-04.txt` (one line each day).

---

## 15. Spec gaps and contradictions found while writing this plan

The design answered each gap in its section "Decisions from the test-plan review (2026-10-18)". Section 16 lists
the case expectations that changed because of those decisions.

1. **Rule 5 and the run-time sections contradict.** `engagement` (rollout-engagement: trailing 30 days and a 48-hour maturity from now), `health` (Sentry 14-day window), `failures` (live GitHub state), `focus`, `stores` (Play, lags 2 days) and `v1Backend` ("7 and 30 days") do not end at `dataThrough`. So "only the `card` section uses trailing windows" is false, and the determinism promise does not cover them. The spec must list which sections are date-bounded.
2. **Late events change past days.** PostHog keeps adding events with old timestamps. DAU of 2026-10-17 was 697 at 19:54 UTC on 2026-10-18 and 701 seven hours later (WAU 3169 → 3172, MAU 8059 → 8061). "A series for a given date does not change with the run time" holds for the window only, not for the data. The spec needs an as-of rule (for example a `created_at` cut-off recorded in the file).
3. **D2 maturity has two clocks.** "At least 48 hours old" measured against `now` makes the boundary week follow the hour of the run; measured against the end of `dataThrough` it is deterministic. The spec does not say which.
4. **"Active" and WAU/MAU are not defined.** Which events make a person active (any event, as the card does?), and is WAU the 7 LA days that end on the day (rolling) or the calendar week?
5. **The platform rule for a person is not defined.** The card uses `any($os_name)`, which is not deterministic and puts an unknown OS into Android. The spec says "iOS (iPadOS included)" but not which event decides, nor where an unknown OS goes; the mockup kept iPadOS separate in `weekly`.
6. **"Trailing 30 days"** in `use` and `content` conflicts with rule 5. Say "the 30 LA days that end on `dataThrough`".
7. **Funnel steps are not defined.** Installed (Installed only, or Installed or Updated as the card does), Logged in (`sign_in_succeeded` only, or the card's rule), the 30-day age boundary, the Still monthly active window, and Churned.
8. **Content measures are not defined.** What "installs" means for a reciter, surah or riwayah row (listeners with `meaningful_listen`?), the catalog join for riwayah names, and where a reciter label comes from. An event's `reciter_name` can be user text for an uploaded recording, which rule 6 forbids.
9. **No secondary suppression.** When a total and one split are numbers, the other split shown as `"<5"` is recoverable by subtraction (also cohort − retained).
10. **Rates:** `lowN` when `den` is `"<5"`, and the rounding of `value`, are not defined.
11. **`check.mjs` details are open:** which side is `b` in `max(5, 3% of b)`; how `"<5"` compares with a card number; what happens when a card block prints "unavailable" (the A/B block hit a PostHog 504 on 2026-10-15); which comment wins when a date has two; exit codes for an invalid file, a mismatch and a missing card; where it writes without `--upload`; where `--streak` reads (the bucket only?) and from which day it counts.
12. **The card can post hours late** (the 2026-10-04 card posted at 01:13 UTC the next day). The trailing windows then differ by hours, so the 3% tolerance can fail for reasons outside the snapshot. The check should record the time gap.
13. **The workflow is open on:** `timeout-minutes`, `concurrency`, whether the check and artifact steps run after a snapshot failure, whether the `date` input also moves `<yesterday>`, whether a run with a failed required section still uploads, and whether an older `date` overwrites `latest.json`. A backfilled day has a `card` section from the run time, so it cannot match its own card.
14. **No retry or timeout rule** for a section. One transient PostHog 504 in a required section fails the day and resets the streak.
15. **The v1 guard is open on:** the list of write actions (is `changeOwnPassword` a write? `killCursors` is in MongoDB's `read` role and must be accepted); the status of a refusal (`error` or a new value); and whether "7 and 30 days" are LA days.
16. **The CLI has no test seams.** No flag to run one section, no output path, no fault hook. This plan asks for `SIGNALS_FAIL=<section>` and `SIGNALS_INJECT_SMALL=<section>`; a `--sections=` filter would make T-CAL-04, T-CAL-05 and T-V1-04 cheaper.
17. **Required sections and other statuses:** does a required section with `partial`, `pending` or `not_configured` pass? What does a local run without the PostHog keys do (not CI)?
18. **`weekly`:** is the partial current week in the list, and is it flagged? What ranks the top 8 of a split?
19. **The card anchor can hide a Sentry failure.** `daily-card.mjs` skips a failed Sentry request without a note, so a bad Sentry key gives an `ok` card with no crash rows.
20. **The Play key error can quote the key.** `google-play-auth.mjs` puts Node's JSON parse message in its error, and that message quotes the first 10 characters of a value that does not start like JSON. The snapshot's `error` field would carry it (T-ISO-01 checks this).

---

## Appendix A — the recomputation queries

The files are in `$S/q/`. `{{ORGANIC}}` expands to the lab-exclusion predicate of `scripts/lib/lab-exclusion.mjs`
(exact names Pixel 3 and OnePlus8Pro; ILIKE `%sdk_gphone%`, `%simulator%`, `%emulator%`; a NULL device name counts
as organic). Three of them were run on 2026-10-19 to check that HogQL parses them (`q-active.sql`, `q-cohort.sql`,
and a parse check of `parseDateTimeBestEffort`, `argMinIf`, `topK`, `groupUniqArrayIf`).

| File | Case | Placeholders |
|---|---|---|
| `q-active.sql` | REC-01 | D = LA day, ASOF |
| `q-active-platform.sql` | REC-02 | D, ASOF |
| `q-use-day.sql` | REC-03, LAB-02 | D, ASOF |
| `q-cohort.sql` | REC-04, REC-05, REC-10 | W = Monday, END = snapshot date, ASOF |
| `q-weekly-listeners.sql` | REC-04 | W, ASOF |
| `q-funnel.sql` | REC-06 | D, ASOF |
| `q-reciters.sql`, `q-reciters-since.sql` | REC-07 | D, ASOF |
| `q-restore.sql` | REC-08 | D, ASOF |
| `q-use-30d.sql` | REC-09 | D, ASOF |
| `q-lab.sql` | LAB-01 | D, ASOF |
| `q-late.sql` | REC-11 | D, ASOF |

The core of `q-active.sql` (the other files follow the same pattern):

```sql
SELECT
  count(DISTINCT if(toDate(toTimeZone(timestamp, 'America/Los_Angeles')) = toDate('{{D}}'), person_id, NULL)) AS dau,
  count(DISTINCT if(toDate(toTimeZone(timestamp, 'America/Los_Angeles')) >= toDate('{{D}}') - 6, person_id, NULL)) AS wau,
  count(DISTINCT person_id) AS mau
FROM events
WHERE timestamp >= toDateTime('{{D}} 00:00:00', 'America/Los_Angeles') - INTERVAL 31 DAY
  AND timestamp < toDateTime('{{D}} 00:00:00', 'America/Los_Angeles') + INTERVAL 2 DAY
  AND toDate(toTimeZone(timestamp, 'America/Los_Angeles')) >= toDate('{{D}}') - 29
  AND toDate(toTimeZone(timestamp, 'America/Los_Angeles')) <= toDate('{{D}}')
  AND created_at <= parseDateTimeBestEffort('{{ASOF}}')
  AND {{ORGANIC}}
LIMIT 10
```

The core of `q-cohort.sql`:

```sql
SELECT count() AS cohort,
  countIf(arrayExists(x -> dateDiff('day', d0, x) = 1, days)) AS d2,
  countIf(arrayExists(x -> dateDiff('day', d0, x) >= 6 AND dateDiff('day', d0, x) <= 8, days)) AS d7,
  countIf(arrayExists(x -> dateDiff('day', d0, x) >= 27 AND dateDiff('day', d0, x) <= 29, days)) AS d28,
  countIf(length(arrayFilter(x -> dateDiff('day', d0, x) <= 29, days)) >= 2) AS came_back
FROM (
  SELECT person_id,
         min(toDate(toTimeZone(timestamp, 'America/Los_Angeles'))) AS d0,
         groupUniqArray(toDate(toTimeZone(timestamp, 'America/Los_Angeles'))) AS days
  FROM events
  WHERE timestamp >= toDateTime('2026-01-01 00:00:00')
    AND timestamp < toDateTime('{{END}} 00:00:00', 'America/Los_Angeles')
    AND created_at <= parseDateTimeBestEffort('{{ASOF}}')
    AND {{ORGANIC}}
  GROUP BY person_id
)
WHERE d0 >= toDate('{{W}}') AND d0 <= toDate('{{W}}') + 6
LIMIT 10
```

## Appendix B — reference values (date caveat)

These values come from the 2026-10-18 mockup research and from this plan's test queries. Late events change them,
so use them only to see that a number is in the right range, never as the expected value.

| Measure | Value | Source and time |
|---|---|---|
| DAU / WAU / MAU, 2026-10-17 | 697 / 3169 / 8059 | mockup research, 2026-10-18 19:54 UTC |
| DAU / WAU / MAU, 2026-10-17 | 701 / 3172 / 8061 | `q-active.sql`, 2026-10-19 02:52 UTC |
| Cohort week 2026-09-21: installs, D2, D7, came back | 1219, 187, 167 (0.137), 499 | `q-cohort.sql`, END 2026-10-18 |
| Retention D7, week 2026-10-05, at dataThrough 2026-10-17 | null (immature) | mockup research |
| `meaningful_listen`, trailing 30 days to the run | 74083 events, 4614 installs | mockup research (trailing, not calendar) |
| Funnel, all installs to the run | 12086 installs, 11923 opened | mockup research (to now, not to dataThrough) |
| Top reciter, 30 days | 2608 listeners | mockup research (trailing) |
| First organic event | 2026-05-06 (LA) | mockup research |

## Appendix C — test and validation for later phases (new order)

The same pattern applies to each phase: an independent test plan from the design, fixture tests in CI with the repo
gates, and one live validation recorded in the PR.

**Phase 2 — the daily brief.**
- Render golden files (HTML and plain text) from fixture snapshots; the text fits the phone width.
- Each number in the brief maps to one JSON path of that day's snapshot (a lookup test parses the brief).
- Remove one input: the brief shows "missing" for it, and a "missing" email goes out when the snapshot is absent at 22:00 UTC.
- A privacy scan of the output (the T-PRIV scans) passes; the recipient list comes only from the secret.
- Live: one dry run to the owner only, then five briefs in a row within 30 minutes of the routine that match the card.

**Phase 3 — the Engagement page.**
- `engagement.ts` returns data to an allowlisted account and 403 to any other; the bucket binding cannot write.
- The nav link and the route are absent for other accounts (DOM check and a direct URL request).
- About 10 numbers on the page equal that day's snapshot; `"<5"` and "low n" show as text, not as numbers.
- A browser check at 375 px (no horizontal scroll) and on desktop; the route loads lazily.

**Phase 4 — email replies.**
- A DKIM fail, a sender off the list, or a phrase off the list makes no comment.
- An allowed reply makes exactly one `owner-reply:` comment; the same message twice makes one comment.
- The Worker's GitHub token can only comment on issues.
- Live: one reply from each allowed address reaches the issue; the same text from another address does nothing.

**Phase 5 — stop the card post.**
- `run-health` tests detect a missing snapshot and a missing brief.
- `card.mjs` prints the same text as the last posted card from the same numbers (byte compare).
- CLAUDE.md and `docs/operations/cloud-triage.md` change in the same PR.
- Live: one week with no card post and no missed brief; the rollback (card post on again) is tried once.

**Phase 6 — review replies without the Mac.**
- Template checks: length, no links, the review's language.
- The posting workflow's dry-run mode posts nothing; only an owner reply starts it.
- No reviewer name reaches the snapshot or the brief (T-PRIV scans).
- Live: the first reply goes to a praise review that the owner picks, is live within 15 minutes, and the issue shows `replied`.

---

## 16. Expectation changes for run 1 (from the design decisions)

The design section "Decisions from the test-plan review (2026-10-18)" changed these expectations. The case text
above keeps the first version; this table is the version that run 1 used.

| Case | First expectation | Run 1 expectation | Source |
|---|---|---|---|
| All T-REC, T-LAB | Exact match, or within the window `RUN_START`..`RUN_END` of ingestion. | `{{ASOF}}` = the snapshot's `asOf`. Calendar values must match EXACTLY. | Rule 5, decision 2 |
| T-REC-11 | Diagnostic for a T-REC mismatch. | Diagnostic for T-CAL-08 only (two run dates have two `asOf` values). | Decision 2 |
| T-UNIT-05 | `name` = file name. | `v1-backend.mjs` exports `v1Backend`; `index.mjs` is the registry, not a section. | Code layout |
| T-SCH-01 | `notes` is an array in every section; `git.ref` is set. | A section without notes leaves `notes` out; `git.ref` is set in CI only (`GITHUB_REF_NAME`). Recorded as low deviations, not failures. | `snapshot.mjs` |
| T-SCH-09 | `lowN` for `den` "<5" is INFO. | `lowN` is false; `value` has 4 decimals. | Decision 10 |
| T-SCH-12 | INFO. | Accepted by the owner: no secondary suppression. Record examples only. | Decision 9 |
| T-CAL-02 | Lists of run-time sections are INFO. | Rule 5 names them: `card`, `engagement`, `health`, `failures`, `focus`, `stores`, `v1Backend`. | Rule 5 |
| T-CAL-06 | Differences outside `card` are INFO or FAIL. | Allowed differences: the run-time sections of rule 5. Every calendar section must be identical. | Rule 5 |
| T-CAL-07 | D2 from `dataThrough` or run time. | D2 maturity from the end of `dataThrough` (LA midnight). | Decision 3 |
| T-CAL-08 | Equal, except late events. | Two run dates use two `asOf` values, so an old day can differ by the late events between them. Quantify; do not fail. | Rule 5 |
| T-CARD-03 | The +22 row is INFO. | `b` = the card value, so +22 on 731 is a mismatch. | Decision 11 |
| T-CARD-04 | INFO. | `"<5"` matches a card value from 1 to 4 only. | Decision 11 |
| T-CARD-06 | `match: false`. | `match: null` ("no card"); the streak treats it as not a match. | `check.mjs` header |
| T-CARD-09 F | INFO (proposed 0). | The streak counts up to the newest check (header). Accepted; the output prints "through <date>". | Decision 11 |
| T-ISO-05, 06 | Hooks maybe absent. | `SIGNALS_FAIL`, `SIGNALS_INJECT_SMALL` and `--only` exist. | Decision 16 |
| T-ISO-02 | `card` partial is INFO. | `card` must be `partial` when its crash or ANR part is missing. | Decision 19 |
| T-SEC-01 | The local case is INFO. | Locally without the PostHog key: exit 1. | Decision 17 |
| T-SEC-04 | The env maps `POSTHOG_HOST`. | Not mapped on purpose (the workflow comment: the query API is on the app host). | Workflow file |
| T-SEC-05 | Optional download. | BLOCKED: the coordinator allows no download. YAML checked with the `yaml` package instead (T-SEC-04). | Run rules |
| T-V1-04, 05 | Refusal status open. | `status: error`, "refused: the login can write (n write actions)"; an allow-list of read actions (the `read` role). | Decision 15 |
| T-PRIV-05 | Labels against the catalog. | Only catalog reciters are named; every other reciter is "other (not in catalog)". | Decision 8 |
| T-BKT-* | A dispatch run. | The workflow is not on the default branch yet, so a dispatch is post-merge. Local uploads only for the date 2026-10-18 (`snapshot.mjs --upload`, `check.mjs --date=2026-10-18 --upload`). | Run rules |

Cases added in run 1: T-SCH-13 (engagement D28 can be measured), T-REC-12 (the `focus` PostHog measure),
T-CAL-09 (a future `--date`), T-CARD-12 (the check records the card's time, decision 12), T-CARD-13 (`--file`
with `--allow-missing`), T-ISO-07 (no child error text in the file, decision 20).

## 17. Results (run 1)

**Run:** 2026-10-19 03:30–03:55 UTC (2026-10-18 LA), branch `qariah/signals-phase1`, HEAD `947dfc5c`. All paths
are under `~/claude/.scratch/signals-phase1-testplan/evidence/run1/`. Bucket writes: `snapshots/daily/2026-10-18.json`
and `snapshots/latest.json` (two uploads, the second replaced the first) and `checks/2026-10-18.json`. Nothing else.

### 17.1 Totals

| Area | Pass | Fail | Blocked | Post-merge | Info |
|---|---|---|---|---|---|
| T-UNIT (7) | 6 | 1 | 0 | 0 | 0 |
| T-SCH (12 + 1) | 10 | 2 | 0 | 0 | 1 |
| T-REC (11 + 1) | 11 | 0 | 0 | 0 | 1 |
| T-LAB (3) | 3 | 0 | 0 | 0 | 0 |
| T-CAL (8 + 1) | 8 | 1 | 0 | 0 | 0 |
| T-CARD (11 + 2) | 10 | 2 | 0 | 0 | 1 |
| T-ISO (6 + 1) | 5 | 2 | 0 | 0 | 0 |
| T-SEC (8) | 5 | 0 | 1 | 2 | 0 |
| T-V1 (6) | 5 | 0 | 1 | 0 | 0 |
| T-BKT (6) | 2 | 0 | 0 | 4 | 0 |
| T-PRIV (6) | 4 | 1 | 0 | 1 | 0 |
| T-GATE (5) | 4 | 1 | 0 | 0 | 0 |
| T-EXIST (6) | 6 | 0 | 0 | 0 | 0 |
| T-E2E (4) | 2 | 0 | 0 | 2 | 0 |
| **Total (105)** | **81** | **10** | **2** | **9** | **3** |

### 17.2 Failures (impact first)

| Case | Severity | Impact | What run 1 saw | Expected | Probable cause |
|---|---|---|---|---|---|
| T-CAL-09 | medium | One typo in the dispatch `date` input pins `latest.json` to a future day, and every later daily file stays out of `latest.json` until that day. | `--date=2026-11-03` ran (exit 0) and wrote a file with zero counts for 2026-10-19..11-02 and `asOf` = run time. With `--upload`, `latest.date <= ctx.date` lets it replace `latest.json`. | A date after today (LA) is refused, or never moves `latest.json`. | `scripts/signals/snapshot.mjs:65-70` (no upper bound on `--date`), `:265` (forward-only rule trusts the date). Evidence: `cal-05.txt`, `cal05-2026-11-03/`. |
| T-SCH-06 | medium | The schema cannot catch an unsuppressed event count, so a suppression bug in a section can publish an event count of 1 to 4 next to `"<5"` installs. | `use.daily.*.events[i] = 2` with installs 7 (and with installs "<5") passes `validateSnapshot` and `judge()`. | An event count of 1 to 4 is impossible next to 5+ installs and must be `"<5"`, so `eventCell` should allow only 0, 5+ or `"<5"`. No such value is in the real file (T-SCH-08 found none). | `scripts/signals/schema.mjs:39` (`eventCell: integer >= 0`); `lib/rules.mjs` `COUNT_KEY` skips event keys, so the second guard misses it too. Evidence: `sch-06.jsonl`, `mut-use-events2.json`, `card-08.txt`. |
| T-ISO-02 | medium-low | On a day when Sentry fails, the `failures` section reads `ok` with no crash rows, so the brief would show "no crash failures". | Bad Sentry token: `card` is `partial` ("3 Sentry request(s) failed"), `crashes` is `[]`, but `failures` is `ok` with only the journey row. | `failures` is `partial` when the card's crash part is missing or incomplete. | `scripts/signals/sections/failures.mjs:398` checks only `crashes === null`; it ignores the card's failed-request note (`card.mjs:463-466`). Evidence: `iso-02.out`, `iso-02/`. |
| T-SCH-13 | medium-low | The engagement D28 retention is null for every build on every day, so the page can never show it. | `engagement.data.builds[*].retention.d28 = {share: null, matured: 0}`. `rollout-engagement.mjs --days=45` gives D28 for 1718 (0.171 of 2275) and 1717. | The spec lists "retention (all three)" for `engagement`. | `scripts/signals/sections/engagement.mjs:27` runs the script without `--days`; its header says D28 needs 32+ days. Evidence: `exist-02.json`, `exist-02-45d.json`. |
| T-ISO-07 | low-medium | A failed child script puts its command line (with the local home path and user name) and its stderr into the file's `error` field. | `health.error` = "Command failed: /Users/…/.nvm/…/node --dns-result-order=ipv4first scripts/release-health.mjs --json\n▶ release-health … ❌ Sentry 401 on /organizations/…"; `card.error` the same with the PostHog 403 body. | A fixed text, as the Play auth error has (decision 20). | `scripts/signals/lib/context.mjs:135-141` (`runScript` lets the `execFile` error through); `snapshot.mjs:107` stores `scrub(e.message)`. Evidence: `iso-02/`, `iso-03/`. |
| T-PRIV-03 | low-medium | An unknown `rewayah_id` (a UUID) appears as a riwayah label; the same code path would publish any id that the app sends, including an upload's id. | `content.*.riwayah` last row label `1ad2dd9d-…` (installs "<5"; 3 installs on 2026-09-26, builds 1717/1718; a v4 UUID, while catalog ids are v5). | Unknown ids fold into one "other (not in catalog)" row, as reciters do (decision 8: riwayah names come from the catalog). | `scripts/signals/sections/content.mjs:328-329`. Evidence: `priv.json`, `priv-03-probe.json`. |
| T-CARD-12 | low | A person who reads a broken streak day cannot see how far apart the card and the snapshot were. | `checks/2026-10-18.json` has `date, checkedAt, valid, errors, cardFound, cardUrl, match, compared, diffs`; no card time and no snapshot `generatedAt`/`card.header.measuredAt`. | Decision 12: "The check records the card's time." | `scripts/signals/check.mjs:289-298` (the result object). Evidence: `card-10.txt`. |
| T-CARD-13 | low | `--file=<missing>` with `--allow-missing` crashes with exit 1 and prints the absolute path. | "check failed: ENOENT … does-not-exist.json", exit 1. | An invalid day with a warning, exit 0, as for a missing bucket key. The workflow does not use `--file`, so CI is not affected. | `scripts/signals/check.mjs:205` (`readFileSync` without `existsSync`). Evidence: `card-07.txt`. |
| T-UNIT-04 | low | The card parser test proves one real card only, so a layout change on one day can slip through. | `scripts/__tests__/fixtures/signals/check/` holds one new-layout card (2026-10-18) and one old card. | At least 3 real card bodies with asserted numbers. (Run 1 checked 3 real cards end to end in T-CARD-01: all 30 values matched.) | Fixture set. Evidence: `unit-04.txt`. |
| T-GATE-05 | low (advisory gate) | The advisory ESLint run in CI shows new errors from Phase 1 files. | 9 errors, 2 warnings: `Buffer`/`structuredClone` no-undef (`snapshot.mjs:186`, `lib/bucket.mjs:46`, 4 test files), a literal BOM in a regex (`lib/asc-reports.mjs:55`), an empty arrow function (`sections/v1-backend.mjs:224`), two `no-shadow` warnings. | No ESLint error in new files (other scripts declare Node globals with `/* global … */`). | The listed lines. Evidence: `gate-05.txt`. |

### 17.3 Every case

| Case | Result | Detail | Evidence |
|---|---|---|---|
| T-UNIT-01 | PASS | 585 tests, 0 fail; the 5 signals files: 90 tests, 0 fail. | `unit-01.txt` |
| T-UNIT-02 | PASS | Each of the 15 sections is imported by a signals test; fixtures in `check/`, `engagement/`, `ops/`, `stores/`. | `unit-02.txt` |
| T-UNIT-03 | PASS | `schema.mjs --write` leaves the same hash. | `unit-03.txt` |
| T-UNIT-04 | FAIL | Only one real new-layout card fixture (see 17.2). The cell, isolation and streak tests exist. | `unit-04.txt` |
| T-UNIT-05 | PASS | 15 modules; required = card, active, use; `platforms.after` = active, stores, v1Backend. | `unit-05.txt` |
| T-UNIT-06 | PASS | Builds 1717 and 2027; 4 measures; end condition; no host or address. | `unit-06.txt` |
| T-UNIT-07 | PASS | `test.yml` runs `node --test scripts/__tests__/*.test.mjs`; Jest lists 0 signals files. | `unit-07.txt` |
| T-SCH-01 | PASS | Envelope correct; `asOf` 2026-10-18T18:00:00Z. Low deviations: empty `notes` left out; no `git.ref` outside CI. | `sch-01.json` |
| T-SCH-02 | PASS | card/active/use ok; stores partial (iOS pending); v1Backend not_configured; platforms partial with notes. | `sch-02.txt` |
| T-SCH-03 | PASS | 111,773 bytes compact (upload), 296,004 bytes pretty (local). | `sch-01.json` |
| T-SCH-04 | PASS | Independent ajv: valid. | `sch-04.json` |
| T-SCH-05 | PASS | `cell`: 0, 5, 6, 1000, "<5" valid; 1–4, −1, 2.5, "5", "<4", "", null, true invalid. | `sch-05.json` |
| T-SCH-06 | FAIL | Every people count fails at 1, 3, 4 in 14 sections; the `use` event count passes (see 17.2). | `sch-06.jsonl` |
| T-SCH-07 | PASS | 4 "violations" are shares of 1.0 (`crashFree*Share`); 26 reviews are surah or page numbers, a share and a release count. No people count of 1–4. | `sch-07.json` |
| T-SCH-08 | PASS | 1073 pairs; the one hit is a false positive (an object of zeros). | `sch-08.json` |
| T-SCH-09 | PASS | 352 rates, 0 problems; `lowN` false for `den` "<5". | `sch-09.json` |
| T-SCH-10 | PASS | Bookmarks and highlights `"notInstrumented"` in both windows. Note: engagement marks `meaningful_listen` "notInstrumented" on internal builds 2579 and 2620 because no organic install sent it (pre-existing inference in `rollout-engagement.mjs`). | `sch-10.txt` |
| T-SCH-11 | PASS | Card failures and crash users 1–4 → "<5"; A/B device counts suppressed; Sentry ANR day rates null. | `sch-11-raw.txt`, `card-raw.json` |
| T-SCH-12 | INFO | Funnel unknown "<5" = 11950 − 6739 − 5210 = 1; restore iOS sign-in failures "<5" = 36 − 33 = 3. Accepted (decision 9). | `sch-12.txt` |
| T-SCH-13 | FAIL | Engagement D28 always null (see 17.2). | `exist-02.json`, `exist-02-45d.json` |
| T-REC-01 | PASS | 2026-10-17: DAU 692, WAU 3167, MAU 8057; 2026-10-14: 804, 3235, 8009. Exact. | `rec-01.jsonl` |
| T-REC-02 | PASS | iOS 398 + Android 294 = 692; both person rules give the same split. | `rec-02.json` |
| T-REC-03 | PASS | All five events, events and installs, on 10-17 and 10-14: exact (for example `meaningful_listen` 2264/399). | `rec-03a.json`, `rec-03b.json` |
| T-REC-04 | PASS | Week 2026-10-05: new installs 1396, WAU 3175, listeners 1857, listens 19512, pages read 6146, completed 16303. Exact. | `rec-04a.json`, `rec-04b.json` |
| T-REC-05 | PASS | 09-28 D7 156/1127; 10-05 D2 239/1396; 09-07 D28 297/1963, came back 1080/1963; 10-05 D7 null. Exact. | `rec-05.jsonl` |
| T-REC-06 | PASS | Installs 11950, Installed 11933 (Installed only), Opened 11792, Past loading 11629, Logged in 994 (card rule 1065), Started 7974, Really used 7528, monthly 8057, churned 3893, aged30 6561 (day 0 ≤ DT − 30). Exact. | `rec-06.json` |
| T-REC-07 | PASS | Top 5 reciters, both windows: same order, listeners and events (top: 2610 / 31248 in 30 days). | `rec-07a.json`, `rec-07b.json` |
| T-REC-08 | PASS | checked 3010/1036, merged 113/108, skipped 43/42. Exact. | `rec-08.json` |
| T-REC-09 | PASS | 30-day totals exact for all 5 events; daily sums equal the totals. | `rec-09.json` |
| T-REC-10 | PASS | weekly new = cohort (1396); weekly WAU = active WAU on 10-11 (3175); funnel monthly = MAU (8057); platforms = funnel by platform (6739/5210) and = MAU by platform (4529/3527); use listeners = content listeners (4610); weekly splits sum to totals. | `rec-10b.txt` |
| T-REC-11 | INFO | Late events: 110 events / 13 installs for 2026-09-24 and 26 / 3 for 2026-08-24 arrived between the two `asOf` values. | `rec-11-cal08.jsonl` |
| T-REC-12 | PASS | `focus` PostHog build 2027 on 10-17: DAU 155, WAU 529. Exact (157/530 without `asOf`). | `rec-12.json` |
| T-LAB-01 | PASS | 10-17: 754 persons, 62 lab, 692 organic = snapshot DAU. | `lab-01.json` |
| T-LAB-02 | PASS | 10-17 `mushaf_page_opened`: all 152/1882, lab 1/2, snapshot 151/1880. | `lab-02.jsonl` |
| T-LAB-03 | PASS | `rules.lab` names the devices; engagement keeps `users` and `labUsers` apart. | `lab-03.txt` |
| T-CAL-01 | PASS | Run at 03:30 UTC 10-19: `date` 2026-10-18 (LA), `dataThrough` 2026-10-17. | `sch-01.json` |
| T-CAL-02 | PASS | active/use 120 days to 10-17; restore 30 days; no gap, no duplicate. | `cal-02.json` |
| T-CAL-03 | PASS | 24 Mondays from 2026-05-04; `partialLastWeek` 2026-10-12. | `cal-02.json` |
| T-CAL-04 | PASS | Run at 03:39 UTC (UTC date 10-19): TZ UTC, Asia/Tokyo, America/New_York, Pacific/Kiritimati all give date 10-18, DAU 692. | `cal-04.txt` |
| T-CAL-05 | PASS | `--date=2026-03-10` and `--date=2026-11-03`: day lists continuous across 03-08 and 11-01; weeks on Mondays. | `cal-05.txt` |
| T-CAL-06 | PASS | Two runs of `--date=2026-10-14`: no difference in any calendar section; differences only in card, engagement, health, failures, focus. | `cal-06.json` |
| T-CAL-07 | PASS | 24 cohorts; maturity pattern = the `dataThrough` rule; identical in both T-CAL-06 runs. | `cal-07.txt` |
| T-CAL-08 | PASS | 1584 old-day cells equal, 582 differ by 1–5 (late events between `asOf` 10-14 and 10-18). | `cal-08.txt` |
| T-CAL-09 | FAIL | A future `--date` is accepted and could move `latest.json` (see 17.2). | `cal-05.txt` |
| T-CARD-01 | PASS | Synthetic files from the real cards of 10-12, 10-15, 10-18: match, 30 values, 0 diffs each. | `card-01-*.txt` |
| T-CARD-02 | PASS | +40 DAU, +5000 month, +300 iOS, +30 Logged in: one named diff each. | `card-02.txt` |
| T-CARD-03 | PASS | 731: +21 match, +22/+23 mismatch; 8088: −242 match, −250 mismatch; 1604: +48 match, +49 mismatch. | `card-03.txt` |
| T-CARD-04 | PASS | `close("<5", 1..4)` true; 0, 5, 9 false (decision 11). | `card-03.txt` |
| T-CARD-05 | PASS | Old card 10-05: 0 values, `match: false`. (No `::warning::` line for a card with nothing to compare; INFO.) | `card-0x-2026-10-05.txt` |
| T-CARD-06 | PASS | 10-03: card missing, `match: null`, warning, exit 0. | `card-0x-2026-10-03.txt` |
| T-CARD-07 | PASS | Workflow path: missing snapshot + `--allow-missing` → warning, exit 0; without the flag → exit 1. | `card-07.txt` |
| T-CARD-08 | PASS | A people count of 3 and `schemaVersion` 2: `valid: false`, exit 1. | `card-08.txt` |
| T-CARD-09 | PASS | Sets A–E as expected (7, 3, 3, 0, 0); F gives 7 (counts to the newest check; accepted); G: a later duplicate wins. | `card-09.txt` |
| T-CARD-10 | PASS | Reads issue #510, comment of 2026-10-18; all GitHub calls are GETs. | `card-10.txt`, `gh-calls.log` |
| T-CARD-11 | INFO | Real check for 2026-10-18 (uploaded): 28 of 30 values match; `usage.Finished.day` 1844 vs 1604 and `usage.Mushaf pages.day` 2624 vs 2418. The snapshot ran 7.6 h after the card, not 40 min, so this is not the CI condition. | `card-11.txt` |
| T-CARD-12 | FAIL | No card time in `checks/<date>.json` (see 17.2). | `card-10.txt` |
| T-CARD-13 | FAIL | `--file` + `--allow-missing` crashes (see 17.2). | `card-07.txt` |
| T-ISO-01 | PASS | Bad Play key: exit 0; stores error, focus/platforms partial, card partial; canary prefix not in any file or log. | `iso-01.out`, `iso-01/` |
| T-ISO-02 | FAIL | Health error, card partial (decision 19 works), but `failures` ok (see 17.2). | `iso-02.out`, `iso-02/` |
| T-ISO-03 | PASS | Bad PostHog key: exit 1; errors ≤ 300 characters; canary absent. | `iso-03.out` |
| T-ISO-04 | PASS | Unreachable PostHog: exit 1 in 11 s. | `iso-04.out` |
| T-ISO-05 | PASS | `SIGNALS_INJECT_SMALL` in `active` and in `weekly`: schema and small-cell errors, exit 1, no upload path. | `iso-05.out`, `iso-05u.out` |
| T-ISO-06 | PASS | `SIGNALS_FAIL=weekly` → warning, exit 0; `SIGNALS_FAIL=use` → exit 1. | `iso-06a.out`, `iso-06b.out` |
| T-ISO-07 | FAIL | Child command line and stderr in `error` (see 17.2). | `iso-02/`, `iso-03/` |
| T-SEC-01 | PASS | CI without the key: `::notice::`, exit 0, no file; locally: exit 1. | `sec-01.out` |
| T-SEC-02 | PASS | No secret value (PostHog, Sentry ×3, bucket ×4, DO login, local Play key) in any output or file. | `sec-02.json`, `sec-02b.json`, `sec-02c.txt` |
| T-SEC-03 | PASS | No secret pattern. | `sec-02.json` |
| T-SEC-04 | PASS | YAML parses; cron `30 19 * * *`; input `date`; permissions exactly contents/issues read; timeout 30; concurrency; steps in order; artifact 14 days, `if-no-files-found: ignore`; secrets mapped and existing (POSTHOG_HOST left out on purpose). | `sec-04.json`, `sec-04-secrets.txt` |
| T-SEC-05 | BLOCKED | No download allowed. | — |
| T-SEC-06 | POST-MERGE | `gh workflow view signals-snapshot.yml -R omar-zarka/qariah-v2` and `gh api repos/omar-zarka/qariah-v2/actions/workflows/signals-snapshot.yml --jq '{state, path}'` | — |
| T-SEC-07 | POST-MERGE | `gh run view <id> -R omar-zarka/qariah-v2 --log > ci-run.log; node "$S/scan.mjs" secrets ci-run.log; grep -E '::(warning\|notice\|error)::' ci-run.log` | — |
| T-SEC-08 | PASS | 8 GitHub calls in the full run, all `-X GET`; none blocked. | `gh-calls.log` |
| T-V1-01 | PASS | `not_configured` with a note. | `v1-01.txt` |
| T-V1-02 | PASS | Canary URL: error after 20 s, host shown as `***`, canary absent, exit 0. | `v1-02.out` |
| T-V1-03 | PASS | The DO login has 8 roles (readWriteAnyDatabase, dbAdminAnyDatabase, restore, …) and write actions. | `v1-03.json` |
| T-V1-04 | PASS | Refused: "refused: the login can write (67 write actions)"; only `connectionStatus` and `endSessions` ran; exit 0. | `v1-04.json`, `v1-run.stderr` |
| T-V1-05 | PASS | `read` role accepted; +insert, anyAction, +changeOwnPassword, no privilege list, no user refused. Note: `V1_DB_ALLOW_WRITE_LOGIN=local-dev` bypasses the guard outside CI (by design). | `v1-05.txt` |
| T-V1-06 | BLOCKED | No read-only user exists yet (owner action). | — |
| T-BKT-01 | POST-MERGE | `gh workflow run signals-snapshot.yml -R omar-zarka/qariah-v2`; `gh run list -R omar-zarka/qariah-v2 --workflow signals-snapshot.yml --limit 1 --json databaseId,status,conclusion`; `gh run view <id> -R omar-zarka/qariah-v2 --log > bkt-01.log`; `gh run download <id> -R omar-zarka/qariah-v2 -n signals-snapshot -D artifact/`. Local equivalent passed: the upload wrote both keys (read back). | `bkt/u1.out` |
| T-BKT-02 | PASS | Second upload for 2026-10-18 replaced the dated file and `latest.json` (new `generatedAt` read back); calendar sections identical. | `bkt/u2.out` |
| T-BKT-03 | POST-MERGE | Code: `latest.json` moves only forward (`snapshot.mjs:265`), but see T-CAL-09. A dispatch with an older `date` overwrites that day's dated file with a run-time `card` section; run it only if the lead accepts that. | — |
| T-BKT-04 | POST-MERGE | `gh api repos/omar-zarka/qariah-v2/actions/runs/<id>/artifacts --jq '.artifacts[] \| {name, size_in_bytes, created_at, expires_at}'` | — |
| T-BKT-05 | PASS | `check.mjs --upload` wrote `checks/2026-10-18.json`; `--streak` read the bucket and printed "Streak: 0 … through 2026-10-18". CI confirmation post-merge. | `card-11.txt`, `bkt-05-streak.txt` |
| T-BKT-06 | POST-MERGE | `gh run list -R omar-zarka/qariah-v2 --workflow signals-snapshot.yml --event schedule --limit 5 --json createdAt,conclusion` on 3 days. | — |
| T-PRIV-01 | PASS | No email. | `priv.json` |
| T-PRIV-02 | PASS | No IP address. | `priv.json` |
| T-PRIV-03 | FAIL | A UUID riwayah label (see 17.2); the only long hex is `git.sha`. | `priv.json`, `priv-03-probe.json` |
| T-PRIV-04 | PASS | No geography key or value. | `priv.json` |
| T-PRIV-05 | PASS | Every reciter label is a catalog name or "other (not in catalog)"; `failures` holds the card's humanized Sentry titles, no GitHub titles. | `priv-05.txt` |
| T-PRIV-06 | POST-MERGE | Run T-PRIV-01..05 and T-SCH-01/04/07/08/09 on the artifact of T-BKT-01. | — |
| T-GATE-01 | PASS | URL-leak check clean. | `gate-01.txt` |
| T-GATE-02 | PASS | No hardcoded machine path. | `gate-02.txt` |
| T-GATE-03 | PASS | Branding clean. | `gate-03.txt` |
| T-GATE-04 | PASS | Duplicate-key lint clean. | `gate-04.txt` |
| T-GATE-05 | FAIL | ESLint errors in new files (advisory; see 17.2). Prettier: only the Phase 0 file `asc-reports-copy.mjs` (pre-existing). | `gate-05.txt` |
| T-EXIST-01 | PASS | "came back on a 2nd day" 12 times, "day-2" 0; D7 and D28 lines added. | `exist-01.txt` |
| T-EXIST-02 | PASS | Every build has `retention`, `retentionSample`, `retentionD7(Sample)`, `retentionD28(Sample)`. | `exist-02.json` |
| T-EXIST-03 | PASS | `retention` and `retentionSample` equal the `origin/qariah-main` version for all 16 builds. | `exist-03.txt` |
| T-EXIST-04 | PASS | stdout is one JSON value (22 releases); the table goes to stderr. | `exist-04.json` |
| T-EXIST-05 | PASS | Zero `gh` calls; nothing filed. | `gh-exist.log` |
| T-EXIST-06 | PASS | JSON with `sets` (crash and ANR rows by versionCode and apiLevel, with users). | `exist-06.json` |
| T-E2E-01 | PASS | Exit 0 in 60.6 s; statuses as T-SCH-02; slowest sections card 24.0 s, funnel 18.2 s, restore 13.7 s. | `e2e.stdout`, `e2e.stderr` |
| T-E2E-02 | PASS | No upload without `--upload`. | `e2e.stdout` |
| T-E2E-03 | POST-MERGE | The dispatched run of T-BKT-01, with `node "$S/envelope.mjs" envelope` on the artifact. | — |
| T-E2E-04 | POST-MERGE | Each day: the streak line of the scheduled run, or `node scripts/signals/check.mjs --streak --days=14` with the bucket keys. | — |

### 17.4 Observations that are not failures

- `active` counts with ClickHouse `uniq` (approximate above about 65,000 values); the other sections use exact
  counts. Run 1 matched exactly; `uniqExact` would remove the risk.
- `generatedAt` is the start of the run, not its end.
- `asOf` is the run time when a run starts before 11:00 LA, so two early runs of the same date can differ.
- A hung (not refused) PostHog host could take longer than the 30-minute job timeout: 180 s per query plus one
  30 s retry, two queries at a time.
- The card section counts an install with no OS as Android (the card's rule); the other sections use `unknown`.
- `health` uses all Sentry environments, so internal builds include development sessions.
- The upload log names the keys but not their size or ETag.
- The 2026-10-18 check in the bucket compares the first upload; the second upload replaced the dated file after it.

## 18. Results (run 2)

**Run:** 2026-10-19 04:03–04:12 UTC (2026-10-18 LA), branch `qariah/signals-phase1`, HEAD `28d7ff36`. Evidence:
`~/claude/.scratch/signals-phase1-testplan/evidence/run2/`. Bucket writes, through the code only: one more upload
of `snapshots/daily/2026-10-18.json` and `snapshots/latest.json`, and `checks/2026-10-18.json` (replaced). Nothing
else. Local check files that the tests wrote to `build/signals/` were moved to `run2/build-checks/`.

### 18.1 The 10 cases that failed in run 1

| Case | Result | What run 2 saw | Evidence |
|---|---|---|---|
| T-CAL-09 | PASS | `--date=2026-11-03` and `--date=2026-10-19` (tomorrow in LA, today in UTC) exit 1: "after today in Los Angeles (2026-10-18)"; the same with `TZ=Pacific/Kiritimati`; `--date=2026-10-18` runs. The workflow input goes through the same CLI. `latest.json` also needs `date <= today` (`snapshot.mjs:273`). See N-2 for `check.mjs`. | `cal-09.txt` |
| T-SCH-06 | PASS | An event count of 2 (installs 7) and of 3 (installs "<5") now fail both the schema and `judge()`; all 42 people-count mutations fail; the live file validates. | `sch-06.txt`, `sch-06.jsonl` |
| T-ISO-02 | PASS | Bad Sentry token: `failures` is `partial` ("crash rows may be incomplete: the card says that Sentry requests failed"); card partial; health error; exit 0. | `iso-02.out`, `iso-02/` |
| T-SCH-13 | PASS | Engagement window 45 days; D28 1718 = 388/2275 (0.1705), 1717 = 135/1428; 2027 null (too young). | `sch-13.txt` |
| T-ISO-07 | PASS | `health.error` = "release-health.mjs exited with code 1"; `card.error` = "daily-card.mjs exited with code 1"; no home path in any file. GitHub failures give "GitHub search failed" notes; a v1 SRV DNS error shows the host as `***`. | `iso-02/`, `iso-07a/`, `iso-07b/`, `v1-srv.out` |
| T-PRIV-03 | PASS | No UUID; the unknown `rewayah_id` is in "other (not in catalog)" ("<5"). See N-1. | `priv.json` |
| T-CARD-12 | PASS | `checks/2026-10-18.json` has `cardPostedAt` 2026-10-18T20:12:13Z, `snapshotGeneratedAt` 2026-10-19T04:08:11Z, `cardLagMinutes` −476. | `card-12.txt` |
| T-CARD-13 | PASS | Missing `--file` + `--allow-missing`: warning, exit 0; without the flag: exit 1 with the base name only. (A directory or a non-JSON `--file` still exits 1 with a stack-free message; acceptable for an invalid file.) | `card-13.txt` |
| T-UNIT-04 | PASS | Real card fixtures 2026-10-16, 10-17, 10-18 (byte-equal to the posted comments) with asserted numbers, plus the old format. | `scripts/__tests__/signals-check.test.mjs` |
| T-GATE-05 | PASS | ESLint (`--ext .mjs`) on `scripts/signals`, the signals tests and `asc-reports-copy.test.mjs`: 0 problems; Prettier clean. The four changed existing scripts: 0 problems. | `gate-05.txt`, `gate-05-prettier.txt` |

### 18.2 Regression set

| Case | Result | What run 2 saw | Evidence |
|---|---|---|---|
| T-UNIT-01 | PASS | 590 tests, 0 fail (signals: 95). | `unit-01.txt` |
| T-SCH-01/02/04 | PASS | Fresh live run (15 s, exit 0): envelope clean, 114,281 bytes, schema valid, `judge()` ok; statuses as in run 1. | `live/out.txt`, `sch-01.json`, `sch-02.txt`, `sch-04.json` |
| T-SCH-07 | PASS | No people count of 1–4 (the 4 "violations" are shares of 1.0). | `sch-07.txt` |
| T-REC-01 | PASS | 2026-10-17 with `asOf`: DAU 692, WAU 3167, MAU 8057 = snapshot. | `rec-01.json` |
| T-REC-05 | PASS | Week 2026-09-28: cohort 1127, D7 156 = snapshot (0.1384). | `rec-05.json` |
| T-CARD-01 | PASS | Synthetic files from the real cards 10-12, 10-16, 10-18: match, 30 values, 0 diffs each. | `card-01.txt` |
| T-PRIV-01/02 | PASS | No email, no IP; the only long hex is `git.sha`. | `priv.json` |
| T-GATE-01 | PASS | URL-leak check clean. | `gate-01.txt` |
| T-GATE-02 | **FAIL** | New: `check-portable-paths.sh` exits 1 on a literal home path with the account's user name in a test (N-3). | `gate-02.txt` |
| T-GATE-03 | PASS | Branding clean. | `gate-03.txt` |
| T-GATE-04 | PASS | Duplicate-key lint clean. | `gate-04.txt` |

### 18.3 New defects found in run 2

| Id | Severity | Impact | What run 2 saw | Expected | Probable cause |
|---|---|---|---|---|---|
| N-3 | medium | The portable-path gate is red again, and a committed test file holds the account's user name in a home path. | `scripts/__tests__/signals-core.test.mjs:120` holds `'Command failed: /Users/<the account name>/.nvm/node x\n…'` (added in `54cbe406`). `~/.claude/bin/check-portable-paths.sh` exits 1. | No literal home path; use a fake path (for example `/home/runner/…`) or mark the line `portable-paths:allow <reason>`. | `scripts/__tests__/signals-core.test.mjs:120`. |
| N-1 | low-medium (latent today) | The riwayah "other (not in catalog)" row sums installs over the unknown ids, so a group whose distinct installs are 1 to 4 can be published as a number of 5 or more, and the row can outrank real riwayah rows. | `shape()` with two unknown ids of 3 installs each (they can be the same 3 people) gives `{label: "other (not in catalog)", installs: 6, events: 7}`. Today only one unknown id exists, so the live file shows "<5". The definition says "installs summed over the ids" but not that this can lift a suppressed group above 4. | A distinct count (fold the unknown ids into one key in the query, as the reciter query does), or "<5" when any summed part is "<5". | `scripts/signals/sections/content.mjs:328-337`. Evidence: `new-riwayah-sum.txt`. |
| N-2 | low | One manual `check.mjs --date=<future> --upload` pins the streak at 0 until that date passes, so the exit criterion cannot be reached. The workflow passes "yesterday" only. | `check.mjs --date=2026-12-01 --allow-missing` runs (exit 0) and writes an invalid day for 2026-12-01. `streak()` with 7 good days plus that check gives `{days: 0, through: 2026-12-01}`. | `check.mjs` refuses a date after today (LA), as `snapshot.mjs` now does. | `scripts/signals/check.mjs:225` `parseArgs` (no upper bound on `--date`) and `streak()` (counts from the newest check). Evidence: `cal-09.txt`, `new-check-future.txt`. |

### 18.4 Observations (not defects)

- The engagement retention measures activity on the build itself, so a build that users leave by an update
  reads as low retention (1717: D28 9.5% against 1718: 17.1%, while vc2027 replaces 1717). The 45-day window also
  changed the build-level D7 (1718: 0.137 at 30 days, 0.178 at 45 days). The page should say "stayed on this build".
- `cardLagMinutes` counts from `generatedAt`, which is the start of the run; the card section is measured a few
  seconds later.
- The card's usage totals stay plain integers (the card does not report the installs behind them); a day total of
  1 to 4 would not become "<5". Very unlikely at today's volume.
- With an invalid `GH_TOKEN`, `card` stays `ok`: daily-card skips the GitHub compare for the A/B block without a note.
- A v1 server-selection timeout on an SRV cluster could name the resolved member hosts, which `scrubDb` does not
  know (it masks the URL host only). Not reproduced; the guard path was clean.

## 19. Results (post-merge, 2026-10-18)

The lead ran the post-merge cases after PR #625 merged (`1004465a`). The owner created the DigitalOcean token, so the
lead also made the read-only v1 user (`signals-readonly`, MongoDB `read` on `qariah-prod` only) and stored it as
the repository secret `V1_DB_RO_URL`. Evidence: `~/claude/.scratch/signals-phase1-testplan/evidence/post-merge/`.

| Case | Result | Detail |
|---|---|---|
| T-SEC-05 | BLOCKED | No linter download (unchanged). The YAML parses; PR #626 changes only the `env` placement. |
| T-SEC-06 | PASS | The workflow is `active` at `.github/workflows/signals-snapshot.yml`. |
| T-SEC-07 | PASS | Run 39200160724: 0 secret values or patterns in the log; 0 `::warning::` or `::error::` lines. The log shows the secret NAMES with masked values; PR #626 limits them to the two steps that use them. |
| T-V1-06 | PASS | The guard accepts `signals-readonly` (roles `read` and `do-readOnly` on `qariah-prod`; no write action). Locally and in CI the section is `ok`: 7 days 1,797 play events, 390 estimated devices; 30 days 8,549 and 1,677. |
| T-BKT-01 | PASS | Dispatches 39199094682 and 39200160724: both `success`; 15 sections; `v1Backend` `ok` in the second. |
| T-BKT-02 | PASS | The bucket holds `snapshots/daily/2026-10-18.json` and `snapshots/latest.json` with the same `generatedAt` and `git.sha` `1004465a`. |
| T-BKT-03 | PASS | A second run on the same date replaced the dated file and `latest.json` (both from the second run). |
| T-BKT-04 | PASS | Artifact `signals-snapshot`, 36,308 bytes, expires 14 days after creation. |
| T-BKT-05 | PASS | `checks/2026-10-17.json` written by CI (no snapshot for 10-17, so an invalid day with a warning, exit 0). |
| T-BKT-06 | WAIT | Needs the scheduled runs of 3 days (first: 2026-10-19 19:30 UTC). |
| T-PRIV-06 | PASS | On the bucket copy of the CI file: 0 privacy hits except the git SHA in `git.sha` (not personal data); the 4 cell "violations" are crash-free shares of 1.0, and the one pair hit is an object of zeros (both as in run 1); 367 rates, 0 problems; ajv valid; `judge()` ok. |
| T-E2E-03 | PASS | The envelope of the CI file is correct (115,320 bytes, `date` 2026-10-18, `dataThrough` 2026-10-17, `asOf` present). The tool's "notes not an array" lines are the empty `notes` that the file leaves out (accepted in run 1). |
| T-E2E-04 | WAIT | The streak counts from the first clean day pair: the snapshot of 2026-10-19 against the card of 2026-10-19, checked on 2026-10-20. 7 days in a row: about 2026-10-26. |
