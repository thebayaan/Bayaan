# Signals Phase 2 — independent test plan (the Engagement page)

**Status:** written 2026-10-18 from `planning/signals-phase2-design.md` (the spec), with `planning/signals-plan.md`
(D5, D6), `planning/signals-phase1-design.md`, `scripts/signals/snapshot.schema.json`, the fixture snapshot and
mockup v0.3. The author did not read the implementation branches (`qariah/engagement-api`,
`qariah/engagement-ui`) or their worktrees. The author read only the base branch `qariah/engagement-base`.
**Run step:** the same agent runs this plan against the finished code. It reports each case as PASS, FAIL,
PARTIAL, BLOCKED or INFO, with its evidence file.
**Spec gaps:** section 11 lists the gaps and contradictions that the author found while writing this plan. The
base branch confirmed five of them (G1, G2, G3, G4, G28) by measurement on 2026-10-18. Evidence of that smoke
run (the tools against the base): `~/claude/.scratch/signals-phase2-testplan/smoke-base-20261019/`.

## 0. How to run this plan

### 0.1 Rules for the run step

- Run every command against scratch copies, never against a worktree. `prepare.sh` makes the copies with
  `git archive` (a read-only git command). Do not run a git command that changes state.
- Treat the code as a black box. Use HTTP answers, the screen, the build output and the exported names that the
  spec names (`isViewer`, the Pages handlers `onRequestGet` or `onRequest`). Read code only to wire a harness
  (an export name) or to explain a failure, and say so in the evidence.
- Every external system is read-only. The local runs use Miniflare (local R2) and touch no Cloudflare account.
  The live cases (section 10) make only read-only calls; the owner signs in, the agent never does.
- Do not print a secret. The bucket name comes from the copy's `wrangler.toml` into the variable `$B`; never echo
  it into an evidence file. The evidence holds counts, statuses and hashes.
- Write scratch files only to `~/claude/.scratch/signals-phase2-testplan/` (below: `$S`). Never write to `/tmp`.
- The only repository file that this plan may change is this file (to record results).
- Fake users for the local runs: `viewer@example.test` (on the list) and `other@example.test` (not on the
  list). The `.test` top-level domain is reserved, so these are not real addresses. In production, this plan
  uses placeholders only: `<viewer email>`, `<second account>`.

### 0.2 Tools (already in `$S/tools`, tested on the base branch on 2026-10-18)

| File | Use |
|---|---|
| `env.sh` | Source it at the top of every Bash call. Sets `S`, `T` (tools), `FX` (fixtures), `C` (console main checkout), `CR` (console repo slug), `BASE`, `BASE_WT`, `E` (evidence folder of the current run), `W` (copy of REF), `WB` (copy of the base), `PW_NODE_MODULES`; defines `signals_bucket <copy>`. |
| `prepare.sh <REF>` | Makes `E=$S/run-<UTC stamp>`, the copies `W` and `WB` (`git archive`), and `E/vars.sh` (`REF`, `SHA`, `BSHA`, `LOCK`). Clones the base `node_modules` (APFS `cp -c`) when the lockfile is unchanged. Exit 3 = the lockfile differs: ask the owner before `npm ci` (a download). |
| `mkvariants.mjs <fixture> <out>` | Makes the bucket trees `full/`, `empty/`, `none/` and `manifest.json` from the fixture (Appendix B). Already run into `$FX`. |
| `seed.mjs <copy> <tree> <state> <bucket>` | Puts a tree into a local R2 state folder, in the layout that `wrangler pages dev --persist-to <state>` reads. Offline. |
| `serve.sh <copy> <port> <state> <user\|-> <viewers\|UNSET> [wrangler args]` | Starts `wrangler pages dev ./dist` with the localhost dev bypass (`ALLOW_DEV_AUTH=true`, `OPS_DEV_USER=<user>`) and `ENGAGEMENT_VIEWERS=<viewers>`. `UNSET` = no variable; `""` = empty. Log and PID in `$E`. |
| `stop.sh <port>` | Stops that server (targeted PID kill). |
| `probe.sh <port> <label>` | The HTTP matrix (43 requests) into `$E/probe-<label>/`: `<name>.head`, `<name>.body`, `summary.tsv` (name, status, content-type, cache-control, sha256 prefix, bytes). |
| `chunks.mjs <manifest>` | Lists the asset files that only the lazy Engagement route loads (stdout); a JSON report to stderr (`staticallyInEntry` must be empty). |
| `pw.mjs <mode> …` | Browser driver: Playwright with the installed Google Chrome, headless, no download. Modes `nav`, `tabs`, `header`, `pick`, `xss`, `info`, `chips`; options `--tz`, `--vw/--vh`, `--chunks`, `--date`, `--me fail\|string\|one\|true` (replaces the `/api/me` answer in the browser only). Writes `<mode>.json`, tab texts and screenshots. |
| `expected.mjs <fixture>` | Writes `expected.json`: 99 values that the tabs must show, derived from the fixture (Appendix A). |
| `check-text.mjs <expected.json> <pw-out>` | Compares the tab texts with `expected.json`; scans for `NaN`, `undefined`, `null`, `[object Object]`, build ids with a separator, geography words, and digit runs without a separator. |
| `indep/engagement.indep.test.ts`, `indep/vitest.indep.config.ts` | The independent Vitest file (73 tests) with a fake bucket and a fake user. A dry run against a stub that the author wrote from the spec (`$S/stubcheck/`) passed 73 of 73; two deliberate bugs in the stub failed 9 tests. |

### 0.3 Set-up

Run these in order. `<REF>` is the ref that the run message names (an integration branch or the PR head).

```bash
source ~/claude/.scratch/signals-phase2-testplan/tools/env.sh
bash "$T/prepare.sh" "<REF>"                      # exit 3: ask the owner before npm ci
source "$T/env.sh"                                # loads E, W, WB, REF, SHA
# T-GATE-01..06 now, on the pristine copies. Then:
(cd "$W" && ./node_modules/.bin/vite build --manifest --outDir dist-m) > "$E/build-m.txt" 2>&1
diff <(ls "$W/dist/assets") <(ls "$W/dist-m/assets") > "$E/build-m-diff.txt"     # must be empty
node "$T/chunks.mjs" "$W/dist-m/.vite/manifest.json" > "$E/engagement-chunks.txt" 2> "$E/chunks-report.json"
cmp "$W/src/pages/engagement/__fixtures__/snapshot.json" "$BASE_WT/src/pages/engagement/__fixtures__/snapshot.json" \
  || { echo "fixture changed: regenerate"; node "$T/mkvariants.mjs" "$W/src/pages/engagement/__fixtures__/snapshot.json" "$FX"; }
node "$T/expected.mjs" "$W/src/pages/engagement/__fixtures__/snapshot.json" > "$E/expected.json"
B="$(signals_bucket "$W")"
for t in full empty none; do node "$T/seed.mjs" "$W" "$FX/$t" "$E/state-$t" "$B"; done
```

Servers run one at a time on port 8798. Before the first start, `lsof -nP -iTCP:8798 -sTCP:LISTEN` must print
nothing. Other sessions use port 8788 for their own servers (one ran there on 2026-10-18): never stop a server
that this run did not start. The cases name the servers so:

| Name | Command |
|---|---|
| **V** | `bash "$T/serve.sh" "$W" 8798 "$E/state-full" viewer@example.test viewer@example.test` |
| **O** | `bash "$T/serve.sh" "$W" 8798 "$E/state-full" other@example.test viewer@example.test` |
| **V-empty** | as V, with `"$E/state-empty"` |
| **V-none** | as V, with `"$E/state-none"` |

Stop a server with `bash "$T/stop.sh" 8798` before you start the next one.

### 0.4 Order of execution

1. Set-up (0.3) with T-GATE-01..06 on the pristine copies, then T-IND (it adds `indep/` to `W`).
2. Server O: `probe.sh 8798 O`, then T-ACC-01..03, 08, 10, 11, 13, T-API-16, T-ROB-08 (part c).
3. Server V: `probe.sh 8798 V`, then the other T-ACC, T-API, T-PAGE, T-DISP, T-LAY, T-ROB and T-SEC-05/06 cases.
4. Server variants: T-ACC-06, 07, 16; T-API-08, 13, 14; T-ROB-03, 04.
5. Static checks: T-ACC-09, T-SEC-01..04 and 07..10, T-GATE-07, 08.
6. After the merge and the deploy: T-LIVE.

### 0.5 Report format

One table: id, result, evidence path, one line of detail. Then the list of FAILs, with the impact in one sentence
each. A case that cannot run is BLOCKED, with the reason. INFO means "record only; the spec does not fix the
answer". A case that cites a gap (G-number) names the gap in its detail line.

---

## 1. T-ACC — access (16 cases)

### T-ACC-01 — What an unknown API path answers
- **Proves:** the baseline that the spec compares the non-viewer 404 with ("the same body as an unknown API path").
- **Do:** server O, then server V: `probe.sh 8798 O` and `probe.sh 8798 V`. Read rows `unk`, `unk-sub`, `unk-sib`, `unk-deep`.
- **Pass:** each row answers 404 for both users, with the same body hash and content-type. On the base branch these rows answered 200 with the SPA page (`text/html`, `cache-control: public, max-age=0, must-revalidate`). That result is a FAIL here (G1).
- **Evidence:** `$E/probe-O/summary.tsv`, `$E/probe-V/summary.tsv`, `$E/acc-01.txt` (the four rows of each).

### T-ACC-02 — A non-viewer gets the same 404 as an unknown API path
- **Proves:** a signed-in user who is not on the list cannot tell that the endpoints exist (spec Access 3).
- **Do:** server O; `probe.sh 8798 O`; then
  `awk -F'\t' 'NR==FNR{if($1=="unk"){s=$2;h=$5;c=$3}next} $1~/^(eng|dates|checks|forged-(eng|dates))/{print $1,$2,($2==s&&$5==h&&$3==c)?"SAME":"DIFF"}' "$E/probe-O/summary.tsv" "$E/probe-O/summary.tsv" > "$E/acc-02.txt"`
- **Pass:** every line says SAME and the status is 404. This includes the bad-date rows (`eng-bad-*`), the version-2 row (`eng-v2`), the bad-JSON row and `checks-abc`: a non-viewer never gets 400 or 502 (G23).
- **Evidence:** `$E/acc-02.txt`.

### T-ACC-03 — The 404 headers say nothing more than the body
- **Proves:** no header tells a non-viewer that the path exists.
- **Do:** `diff <(grep -viE '^(date|cf-ray|report-to|nel|server|content-length):' "$E/probe-O/eng.head" | tr -d '\r' | sort) <(grep -viE '^(date|cf-ray|report-to|nel|server|content-length):' "$E/probe-O/unk.head" | tr -d '\r' | sort) > "$E/acc-03.txt"`
- **Pass:** the diff is empty, and both responses carry `cache-control` with `private` and `no-store`. A difference in `cache-control` alone is a FAIL that points to G2.
- **Evidence:** `$E/acc-03.txt`.

### T-ACC-04 — A viewer gets the data on all three endpoints
- **Proves:** the list grants access (spec Access 1 and 3).
- **Do:** server V; `probe.sh 8798 V`; read rows `eng`, `dates`, `checks`.
- **Pass:** each row is 200 with `application/json`.
- **Evidence:** `$E/probe-V/summary.tsv`.

### T-ACC-05 — `/api/me` has `engagement: true` for a viewer only
- **Proves:** spec Access 4 (the field is absent for everyone else).
- **Do:** `jq -c '{email, has: has("engagement"), engagement}' "$E/probe-V/me.body" "$E/probe-O/me.body" > "$E/acc-05.txt"`; repeat with the bodies of T-ACC-07.
- **Pass:** V: `has: true, engagement: true`. O and every T-ACC-07 variant: `has: false` (not `false`, not `null`).
- **Evidence:** `$E/acc-05.txt`.

### T-ACC-06 — The email compare ignores case and spaces, and needs an exact address
- **Proves:** spec Access 1 ("compared without case and without spaces") with no substring or domain match.
- **Do:** (a) `serve.sh "$W" 8798 "$E/state-full" "VIEWER@Example.TEST" " other@x.test , Viewer@EXAMPLE.test "`; `probe.sh 8798 Vcase`. (b) `serve.sh "$W" 8798 "$E/state-full" viewer@example.test "xviewer@example.test,viewer@example.test.evil,@example.test,example.test"`; `probe.sh 8798 Vsubstr`.
- **Pass:** (a) `me` has `engagement: true`; `eng` is 200. (b) `me` has no `engagement`; `eng` is 404 with the `unk` body hash.
- **Evidence:** `$E/probe-Vcase/summary.tsv`, `$E/probe-Vsubstr/summary.tsv`, the two `me.body` files.

### T-ACC-07 — A missing or empty list means nobody
- **Proves:** spec Access 1 (fail closed).
- **Do:** start V three times with the viewers value `UNSET`, `""` and `" , , "`; after each start run `probe.sh 8798 Vunset`, `Vblank`, `Vcommas`.
- **Pass:** in all three, `me` has no `engagement`, and `eng`, `dates`, `checks` are 404 with the `unk` body hash.
- **Evidence:** the three `summary.tsv` files and `me.body` files.

### T-ACC-08 — Only the verified Access user counts
- **Proves:** spec Access 2 (the page trusts no other header).
- **Do:** server O; rows `forged-eng`, `forged-dates`, `forged-me` of `probe-O` (they send `Cf-Access-Authenticated-User-Email`, `X-Forwarded-Email`, `X-Auth-Request-Email`, `X-Forwarded-User` with the viewer address, plus an unsigned JWT in `Cf-Access-Jwt-Assertion` and in the `CF_Authorization` cookie).
- **Pass:** `forged-eng` and `forged-dates` equal `unk` (404, same hash); `forged-me` has no `engagement` and its `email` is `other@example.test`.
- **Evidence:** `$E/probe-O/forged-*.body`, `$E/probe-O/summary.tsv`.

### T-ACC-09 — The new code reads no identity header
- **Proves:** no code path takes the user from a header (spec Access 2).
- **Do:** `grep -rniE "authenticated-user-email|x-forwarded-(email|user)|x-auth-request|cf-access-jwt" "$W/functions" "$W/src" --include='*.ts' --include='*.tsx' | grep -v __tests__ > "$E/acc-09.txt"`; `diff "$WB/functions/_lib/access.ts" "$W/functions/_lib/access.ts" > "$E/acc-09-access-diff.txt"`.
- **Pass:** the only hits are in `functions/_lib/access.ts`, and that file is unchanged, or changed without a new entry in `PUBLIC_PATHS` and without a change to the token check.
- **Evidence:** `$E/acc-09.txt`, `$E/acc-09-access-diff.txt`.

### T-ACC-10 — The nav link shows for a viewer only
- **Proves:** spec Access 4 (the nav shows "Engagement" only when the field is true).
- **Do:** server V: `node "$T/pw.mjs" nav --out "$E/nav-V" --chunks "$E/engagement-chunks.txt"`; server O: the same with `--out "$E/nav-O"`.
- **Pass:** `nav-V/nav.json` → `reciters.navLinkByRole` ≥ 1. `nav-O/nav.json` → `navLinkByRole` 0, `navLinkByHref` 0 and `bodyHasEngagementWord` false.
- **Evidence:** both `nav.json` files and `shot-reciters.png`.

### T-ACC-11 — `/engagement` behaves like an unknown path for a non-viewer
- **Proves:** spec Access 4 (the normal redirect to `/reciters`).
- **Do:** read `nav-O/nav.json` from T-ACC-10.
- **Pass:** `engagementFresh.path`, `engagementPushState.path` and `unknownFresh.path` are all `/reciters`. On the base branch all three stayed on their own path with an empty page (no catch-all route). That result is a FAIL here (G3).
- **Evidence:** `nav-O/nav.json`, `nav-O/shot-engagement-fresh.png`.

### T-ACC-12 — A viewer can open `/engagement` directly
- **Proves:** the route does not redirect a viewer before `/api/me` answers.
- **Do:** read `nav-V/nav.json` from T-ACC-10.
- **Pass:** `engagementFresh.path` is `/engagement` and `engagementFresh.text` holds `2026-10-18`. `unknownFresh.path` is `/reciters`.
- **Evidence:** `nav-V/nav.json`, `nav-V/shot-engagement-fresh.png`.

### T-ACC-13 — A non-viewer never downloads the page code
- **Proves:** spec Access 4 ("the page code is not downloaded").
- **Do:** `jq '{staticallyInEntry, dynamicEntries, engagementOnlyChunks}' "$E/chunks-report.json"`; `jq '{chunkRequests, engagementRequests}' "$E/nav-O/nav.json" > "$E/acc-13.txt"`.
- **Pass:** `staticallyInEntry` is empty; `dynamicEntries` names a file under `src/pages/engagement/`; `engagementOnlyChunks` is not empty; in `nav-O`, `chunkRequests` and `engagementRequests` are empty.
- **Evidence:** `$E/chunks-report.json`, `$E/acc-13.txt`.

### T-ACC-14 — A viewer loads the page code only after `/api/me` says yes
- **Proves:** spec Access 4 ("loaded only after `engagement: true`").
- **Do:** from `nav-V/nav.json`: the end time of the first `/api/me` answer (`meRequests[0].tEnd`) and the start time of the first request whose URL ends with a line of `engagement-chunks.txt`.
- **Pass:** the chunk request starts after `/api/me` ends.
- **Evidence:** `$E/acc-14.txt` (the two times).

### T-ACC-15 — Every engagement response has `cache-control: private, no-store`
- **Proves:** spec Access 5.
- **Do:** `awk -F'\t' '$1~/^(eng|dates|checks)/{ok=(tolower($4)~/private/&&tolower($4)~/no-store/);print FILENAME,$1,$2,$4,ok?"OK":"MISSING"}' "$E/probe-V/summary.tsv" "$E/probe-O/summary.tsv" > "$E/acc-15.txt"`
- **Pass:** every line says OK: the viewer's 200, 400, 404 and 502 answers and the non-viewer's 404 answers.
- **Evidence:** `$E/acc-15.txt`.

### T-ACC-16 — The Access gate still covers the new paths
- **Proves:** the engagement paths are not public and need a verified Access JWT when the dev bypass is off.
- **Do:** `serve.sh "$W" 8798 "$E/state-full" - UNSET --binding ALLOW_DEV_AUTH=false --binding CF_ACCESS_TEAM_DOMAIN=team.example.test --binding CF_ACCESS_AUD=aud-test`; `probe.sh 8798 JWT`; `curl -s -o "$E/acc-16-page.html" -w '%{http_code}\n' http://localhost:8798/engagement`. (The forged JWT says `alg: none`, so the gate refuses it before it fetches any key. The team host is a `.test` name.)
- **Pass:** `eng`, `dates`, `checks`, `forged-*` and `me` are 401 with the body `{"error":"unauthenticated"}`; `/engagement` is 403 HTML.
- **Evidence:** `$E/probe-JWT/summary.tsv`, `$E/acc-16-page.html`.

---

## 2. T-IND — independent unit tests (6 cases)

One command runs all six. Run it after T-GATE-01..05, so the extra folder does not touch the gates.

```bash
mkdir -p "$W/indep" && cp "$T/indep/"* "$W/indep/"
(cd "$W" && ./node_modules/.bin/vitest run --config indep/vitest.indep.config.ts \
   --reporter=verbose --reporter=json --outputFile="$E/indep.json") > "$E/indep.txt" 2>&1
```

If an export name differs from the spec (`isViewer`, `onRequestGet`/`onRequest`), change only the import lines in
the copy, and record the change. Each case reads its `describe` block from `$E/indep.json`
(`.testResults[0].assertionResults[] | select(.ancestorTitles[0] | startswith("<block>"))`). The `[INFO]` lines in
`indep.txt` are records, not results.

### T-IND-01 — `isViewer(email, env)`
- **Proves:** the pure access function matches spec Access 1 in 19 cases (case, spaces, missing, empty, only commas, empty email, substring, domain, wildcard, other separators).
- **Do:** block `I-ACC isViewer`.
- **Pass:** all tests pass.
- **Evidence:** `$E/indep.json`, `$E/indep.txt`.

### T-IND-02 — A non-viewer gets one 404, and the bucket is never read
- **Proves:** for 7 URLs × 3 settings (other user, list missing, list empty), each handler answers 404 with one shared body, `private, no-store`, no bucket call, and no word that names the feature. A forged header changes nothing. When `functions/_lib/engagement.ts` exports a 404 body, every answer equals it.
- **Do:** block `I-ACC non-viewer`.
- **Pass:** all tests pass.
- **Evidence:** `$E/indep.json`.

### T-IND-03 — `/api/me`
- **Proves:** `{email, engagement: true}` for a viewer; no `engagement` key for the other user, an empty list and a missing list.
- **Do:** block `I-ME`.
- **Pass:** all tests pass.
- **Evidence:** `$E/indep.json`.

### T-IND-04 — The viewer API
- **Proves:** latest (200, the stored JSON, `private, no-store`); `?date=` present (that file) and absent (404); 7 bad dates (400, no bucket read); `schemaVersion` 2 and missing (502, "unsupported snapshot version"); a bucket error on all four requests (502, fixed text, no bucket name, key, `.json` or stack); a missing binding (5xx, no stack).
- **Do:** block `I-API viewer requests`.
- **Pass:** all tests without "INFO" in the name pass. Record the INFO lines: byte-identical pass-through, `schemaVersion: "1"`, invalid JSON, latest missing.
- **Evidence:** `$E/indep.json`, `$E/indep.txt`.

### T-IND-05 — Dates and checks
- **Proves:** `dates` gives exactly the 120 newest of 300 daily keys, newest first, and follows the list cursor (a page size of 50); it skips `README.txt`, `.bak`, `sub/`, `daily-old/` and `checks/` keys; an empty bucket gives `{dates: []}`. `checks?days=14` gives at most 14 stored checks without changes, the newest included, none older than 13 days before it.
- **Do:** block `I-API dates and checks`.
- **Pass:** all tests without "INFO" pass. Record the INFO lines for `days` absent, 0, −3, `abc` and 100000 (G15).
- **Evidence:** `$E/indep.json`, `$E/indep.txt`.

### T-IND-06 — The code never writes to the bucket
- **Proves:** spec API ("read only in the code: `get`, `list`; no `put`, no `delete`").
- **Do:** the fake bucket throws on `put`, `delete`, `createMultipartUpload` and `resumeMultipartUpload`, so any write fails its test. Then `grep -rnE "\.(put|delete|createMultipartUpload|resumeMultipartUpload)\(" "$W/functions/_lib/engagement.ts" "$W/functions/api/engagement.ts" "$W/functions/api/engagement" > "$E/ind-06.txt"`.
- **Pass:** T-IND-02..05 pass, and `ind-06.txt` is empty.
- **Evidence:** `$E/indep.json`, `$E/ind-06.txt`.

---

## 3. T-API — the API on the local server (16 cases)

All cases use server V and `$E/probe-V/` unless a case says otherwise.

### T-API-01 — Latest: the stored file, without changes
- **Proves:** `GET /api/engagement` returns `snapshots/latest.json` as stored (spec API).
- **Do:** `cmp "$E/probe-V/eng.body" "$FX/full/snapshots/latest.json" && echo BYTES-EQUAL > "$E/api-01.txt"; diff <(jq -S . "$E/probe-V/eng.body") <(jq -S . "$FX/full/snapshots/latest.json") >> "$E/api-01.txt" && echo JSON-EQUAL >> "$E/api-01.txt"`
- **Pass:** BYTES-EQUAL (PASS). JSON-EQUAL without BYTES-EQUAL is PARTIAL (the handler re-serialises the file). A JSON difference is a FAIL.
- **Evidence:** `$E/api-01.txt`.

### T-API-02 — `?date=` gives that day's file
- **Proves:** spec API row 2 (present date).
- **Do:** `cmp "$E/probe-V/eng-date.body" "$FX/full/snapshots/daily/2026-10-18.json"`; `jq '{date, people: .sections.card.data.people.total}' "$E/probe-V/eng-date-17.body"`.
- **Pass:** row `eng-date` equals the 2026-10-18 file; row `eng-date-17` gives `date: 2026-10-17, people: 6111`.
- **Evidence:** `$E/api-02.txt`.

### T-API-03 — An absent date gives 404
- **Proves:** spec API row 2 ("404 when absent").
- **Do:** rows `eng-absent` (2026-01-01) and `eng-future` (2099-01-01).
- **Pass:** both are 404 with `private, no-store`.
- **Evidence:** `$E/probe-V/summary.tsv`.

### T-API-04 — A bad date gives 400 and never another file
- **Proves:** spec API row 2 ("400 for a bad date"), and no path trick reaches another key.
- **Do:** rows `eng-bad-1` (`2026-1-1`), `-2` (`20261018`), `-3` (`../latest`), `-4` (`2026-10-18.json`), `-5` (`2026-10-18/../../checks/2026-10-17`), `-6` (a NUL byte), `-7` (leading spaces).
- **Pass:** all seven are 400; no body equals a stored file.
- **Evidence:** `$E/probe-V/summary.tsv`.

### T-API-05 — INFO: calendar-impossible, empty and repeated dates
- **Proves:** nothing; it records the answers that the spec does not fix (G17).
- **Do:** rows `eng-cal-1` (2026-02-30), `eng-cal-2` (2026-13-01), `eng-emptyq` (`?date=`), `eng-twice` (two `date` values).
- **Pass:** INFO. Record each status. Any 5xx is a FAIL.
- **Evidence:** `$E/probe-V/summary.tsv`.

### T-API-06 — `dates`: newest first, at most 120, daily files only
- **Proves:** spec API row 3.
- **Do:** `ls "$FX/full/snapshots/daily" | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}\.json$' | sed 's/\.json$//' | sort -r | head -120 > "$E/dates-expected.txt"; jq -r '.dates[]' "$E/probe-V/dates.body" > "$E/dates-actual.txt"; diff "$E/dates-expected.txt" "$E/dates-actual.txt" > "$E/api-06.txt"; jq -c 'keys' "$E/probe-V/dates.body" >> "$E/api-06.txt"`
- **Pass:** the diff is empty (120 dates, from 2026-10-18 down to 2026-06-21); the only key is `dates`; no noise key (`README`, `.bak`, `sub/`, `daily-old/`) appears.
- **Evidence:** `$E/api-06.txt`.

### T-API-07 — `checks?days=14`: the stored checks, without changes
- **Proves:** spec API row 4.
- **Do:** `jq -c '[.checks[].date]' "$E/probe-V/checks.body" > "$E/api-07.txt"; for d in $(jq -r '.checks[].date' "$E/probe-V/checks.body"); do diff <(jq -S . "$FX/full/checks/$d.json") <(jq -S --arg d "$d" '.checks[]|select(.date==$d)' "$E/probe-V/checks.body") >> "$E/api-07.txt"; done`
- **Pass:** at most 14 items; 2026-10-17 is included; no date before 2026-10-04; no diff lines. Record the order (G15).
- **Evidence:** `$E/api-07.txt`.

### T-API-08 — `dates` and `checks` on an empty folder
- **Proves:** an empty list is a valid answer, not an error.
- **Do:** server V-empty; `probe.sh 8798 Vempty`.
- **Pass:** `dates` is 200 `{"dates":[]}`; `checks` is 200 with an empty `checks` array; `eng` is 200 (latest exists).
- **Evidence:** `$E/probe-Vempty/`.

### T-API-09 — INFO: the `days` values
- **Proves:** nothing; it records the behaviour that the spec does not fix (G15).
- **Do:** rows `checks-def`, `checks-3`, `checks-0`, `checks-neg`, `checks-abc`, `checks-big`.
- **Pass:** INFO. `checks-3` has at most 3 items. Any 5xx is a FAIL. `checks-big` must not hold more than the 18 stored checks.
- **Evidence:** `$E/probe-V/summary.tsv`, the bodies.

### T-API-10 — A schema version other than 1 gives 502
- **Proves:** spec API ("unsupported snapshot version").
- **Do:** rows `eng-v2` (`schemaVersion: 2`) and `eng-nover` (no `schemaVersion`); row `eng-strver` (`"1"`, a string) is INFO.
- **Pass:** `eng-v2` and `eng-nover` are 502 and the body holds `unsupported snapshot version`.
- **Evidence:** `$E/probe-V/eng-v2.body`, `eng-nover.body`, `summary.tsv`.

### T-API-11 — A stored file that is not JSON leaks nothing
- **Proves:** a broken file gives a fixed error, not a stack trace (G16).
- **Do:** row `eng-badjson` (the 2026-10-11 file is not JSON).
- **Pass:** 5xx; the body holds no `SyntaxError`, no `at <file>:<line>`, no key and no bucket name (`grep -c "$B" body` is 0, run without printing `$B`).
- **Evidence:** `$E/probe-V/eng-badjson.body` (status and length only, in `$E/api-11.txt`).

### T-API-12 — The page's request for the geo file passes it through
- **Proves:** the API does not filter content (the page does, T-DISP-10); the geo variant reaches the page unchanged.
- **Do:** `jq -c '{geo: (.sections.geo != null), byCountry: (.sections.weekly.data.byCountry|length)}' "$E/probe-V/eng-geo.body"`.
- **Pass:** `geo: true, byCountry: 2` (pass-through). The page test is T-DISP-10.
- **Evidence:** `$E/api-12.txt`.

### T-API-13 — A bucket error gives 502 with a fixed text
- **Proves:** spec API ("no bucket name, key or stack trace reaches the response").
- **Do:** make a copy without the binding: `cp -cR "$W" "$E/console-nobind"; sed -i '' -E 's/binding *= *"SIGNALS_R2"/binding = "SIGNALS_R2_OFF"/' "$E/console-nobind/wrangler.toml"; grep -c '"SIGNALS_R2"' "$E/console-nobind/wrangler.toml"` (must print 0); start `serve.sh "$E/console-nobind" 8798 "$E/state-full" viewer@example.test viewer@example.test`; `probe.sh 8798 Vnobind`.
- **Pass:** `eng`, `eng-date`, `dates`, `checks` are 502 (or another 5xx, recorded as PARTIAL); the bodies hold no bucket name, no `snapshots/`, no `checks/`, no `TypeError`, no `undefined` and no stack line; `eng` and `eng-date` have the same body. T-IND-04 covers a thrown bucket error.
- **Evidence:** `$E/probe-Vnobind/summary.tsv`, `$E/api-13.txt` (the grep counts).

### T-API-14 — INFO: no `latest.json`
- **Proves:** nothing; it records the answer before the first snapshot exists (G16).
- **Do:** server V-none; `probe.sh 8798 Vnone`.
- **Pass:** INFO: record the `eng` status and body. It must be a fixed text with `private, no-store`, and not 200. `dates` is `{"dates":[]}`.
- **Evidence:** `$E/probe-Vnone/`.

### T-API-15 — The binding stays read-only in the code
- **Proves:** spec API ("no `put`, no `delete`").
- **Do:** `grep -rnE "SIGNALS_R2" "$W/functions" | grep -v __tests__ > "$E/api-15.txt"`; read each hit.
- **Pass:** every use of `SIGNALS_R2` calls `get`, `head` or `list` only. T-IND-06 is the runtime proof.
- **Evidence:** `$E/api-15.txt`.

### T-API-16 — INFO: other methods
- **Proves:** nothing; it records POST, PUT, DELETE and HEAD on `/api/engagement` against the same methods on an unknown path (G24).
- **Do:** rows `post-eng`, `put-eng`, `del-eng`, `head-eng`, `post-unk`, `head-unk` of `probe-O` and `probe-V`.
- **Pass:** INFO. For the non-viewer, each engagement row should equal its unknown-path row; record any difference.
- **Evidence:** both `summary.tsv` files.

---

## 4. T-PAGE — the page against the snapshot (19 cases)

Server V, `state-full`. The automated part:

```bash
node "$T/pw.mjs" tabs --out "$E/tabs-desktop" --vw 1280 --vh 900
node "$T/check-text.mjs" "$E/expected.json" "$E/tabs-desktop" > "$E/page-check.json"
jq '.summary' "$E/page-check.json"
```

Appendix A lists the 99 expected values. A value marked "weak" passes the text check but needs a look at the
screenshot, because the same text can appear elsewhere on the tab. The manual part uses the Browser pane
(`preview_start` with `http://localhost:8798/engagement`) for the toggles, the charts and the "show all" button.
Each case below names its Appendix A ids and its manual steps.

### T-PAGE-01 — The tabs
- **Proves:** the page has the spec's tabs in the spec's order.
- **Do:** `jq '.tabNames' "$E/tabs-desktop/tabs.json"`.
- **Pass:** `Overview, Who uses Qariah, Value and retention, Stability, v1 restore, v1, About`. Record the mockup names (Retention, v1 app; About as a button) if the page follows the mockup instead (G5).
- **Evidence:** `tabs.json`.

### T-PAGE-02 — The header
- **Proves:** spec "Header": the snapshot date, data through, events received by, the date picker and the status row.
- **Do:** read `tabs.json` `.header` and the first screenshot.
- **Pass:** H1 `2026-10-18`; H2 `2026-10-17`; "events received by" shows `2026-10-18 11:00` with a Los Angeles label (PT) or `2026-10-18 18:00` with a UTC label (G12); a date picker is present; exactly two status chips, `partial` for stores and for platforms; no chip for the 13 `ok` sections.
- **Evidence:** `tabs.json`, `shot-00-overview.png`.

### T-PAGE-03 — Overview: people and the journey
- **Proves:** the card numbers (section `card`).
- **Do:** Appendix A O1–O5.
- **Pass:** all pass. Manual: the window label "since launch (2026-09-28)" and the builds iOS 1718, Android 1717 and 2027 show without a thousands separator.
- **Evidence:** `page-check.json`, `shot-00-overview.png`.

### T-PAGE-04 — Overview: Active
- **Proves:** section `active`: DAU, WAU, MAU, total, iOS and Android, 120 days; the largest card.
- **Do:** Appendix A O6–O8. Manual: switch to WAU and MAU, then to iOS and Android.
- **Pass:** total 692 / 3,167 / 8,057 on 2026-10-17; iOS 398 / 1,748 / 4,529; Android 294 / 1,419 / 3,527. The chart spans 2026-06-20 to 2026-10-17. The card is the largest on the tab.
- **Evidence:** `page-check.json`, `$E/page-04-*.png`.

### T-PAGE-05 — Overview: installs and listens since launch
- **Proves:** section `weekly`, full width, with the chip filters and no country.
- **Do:** Appendix A O9–O11. Manual: the chip filters.
- **Pass:** week of 2026-10-05: 1,396 new installs, 1,857 listeners, 3,175 WAU; the week of 2026-10-12 shows 1,067 and a "partial" mark. Chips exist for platform, OS major, maker and build, and none for country. With "maker": Apple 726 and Samsung 300 for the week of 2026-10-05.
- **Evidence:** `page-check.json`, `$E/page-05-*.png`.

### T-PAGE-06 — Overview: Use
- **Proves:** section `use`: event toggles, chart and table.
- **Do:** Appendix A O12. Manual: each event toggle.
- **Pass:** the 30-day events 91,902 / 74,121 / 65,058 / 80,333 / 25,739 and installs 4,872 / 4,610 / 3,068 / 2,195 / 1,698 (playback_started, meaningful_listen, playback_completed, mushaf_page_opened, mushaf_page_read). The last day (2026-10-17) of playback_started: 2,786 events, 424 installs.
- **Evidence:** `page-check.json`, `$E/page-06-*.png`.

### T-PAGE-07 — Overview: the user funnel
- **Proves:** section `funnel`, in the spec's step order.
- **Do:** Appendix A O13. Manual: the order of the rows.
- **Pass:** Installed 11,933; Opened 11,792; Past loading 11,629; Logged in 994; Still monthly active (MAU) 8,057; Churned 3,893; extra rows Started 7,974 and Really used 7,528. If the page offers the "30 days or older" view: 6,561 installs, MAU 2,668, churned 3,893. If the page shows a percentage on a step, it equals the step divided by its base, rounded (G19). Record which extra rows show (G37).
- **Evidence:** `page-check.json`, `$E/page-07.png`.

### T-PAGE-08 — Overview: what people listen to and read
- **Proves:** section `content`: the top 10, "show all" up to 50, and "not instrumented" for bookmarks and highlights.
- **Do:** Appendix A O14–O17. Manual: the "show all" button on reciters; the window control if there is one.
- **Pass:** reciters 1–3: Zaynab Talha 2,610 (31,248 listens, finish 60% of 2,610), Hajjah Maria Ulfah 1,002, Umm Jamaal Ud-Din 708. Before "show all": rank 10 (Samia Mubarak, 365) shows and rank 11 (Ramla Hasan, 351) does not. After: rank 50 (Sa'adah bint Mufadil, 92) shows. Surahs: 1 (2,430), 2 (1,900), 18 (933). Riwayah 1: Hafs A'n Assem 4,101. Pages read: page 1 (398), pages opened: page 1 (702). Bookmarks and highlights: "not instrumented in this build". Since 3.2.0 (if shown): Zaynab Talha 3,867. Record whether the "other (not in catalog)" row shows (G20).
- **Evidence:** `page-check.json`, `$E/page-08-*.png`.

### T-PAGE-09 — Overview: the focus card
- **Proves:** section `focus`.
- **Do:** Appendix A O18–O19. Manual: the measures.
- **Pass:** the title and the end condition show. Play ANR rate: build 1717 day 1.49%, 7 days 2.63%, 28 days 1.71%; build 2027 day 0%, 7 and 28 days "—". Play users 100 and 70. Sentry week ANR share: 1717 "1% of 1,031" (or 1.26%); 2027 "—" (a small cell: "<5" of 513). The precision is recorded (G7).
- **Evidence:** `page-check.json`, `$E/page-09.png`.

### T-PAGE-10 — Who uses Qariah
- **Proves:** sections `weekly` (splits with the table under the chart) and `platforms`.
- **Do:** Appendix A W1–W8. Manual: each split.
- **Pass:** v2 installs iOS 6,739 and Android 5,210; 30-day actives 4,529 and 3,527; v1 still in use: iOS shows "pending" with its note and no number; Android shows "—" with the reason "under Play's threshold (about 50 users a day), not 0", never 0; the backend estimate 390 (both platforms). Week of 2026-10-05: iOS 726, Android 670; OS major "iOS 26" 495; maker Apple 726; build 1718 725.
- **Evidence:** `page-check.json`, `$E/page-10-*.png`.

### T-PAGE-11 — Value and retention: cohorts
- **Proves:** section `retention`: D2, D7, D28 and "came back on a 2nd day", maturity-gated.
- **Do:** Appendix A R1–R5. Manual: the rows of the table.
- **Pass:** 24 cohorts, 2026-05-04 to 2026-10-12. Week 2026-09-07: 1,963; 20%, 19%, 15%, 55%. Week 2026-09-21: "15% of 1,219", "14% of 1,219", D28 and the 2nd day "—" (immature). Week 2026-10-12: all four "—" (immature). Week 2026-05-04: cohort "<5".
- **Evidence:** `page-check.json`, `$E/page-11.png`.

### T-PAGE-12 — Value and retention: per build
- **Proves:** section `engagement`, with the label "stayed on this build".
- **Do:** Appendix A R6–R11.
- **Pass:** 1718: activation 60% of 5,657, 2nd day 48% of 5,578, D7 18% of 4,447, D28 17% of 2,275. 1717: 67% of 4,059, 46% of 4,022, 15% of 2,969. 2027: 71% of 658, 39% of 567, 29% of 198. The label "stayed on this build" is on the retention part. Record how the page shows build 2877 (`notMeasurable`, users 0, lab 36) (G10).
- **Evidence:** `page-check.json`, `$E/page-12.png`.

### T-PAGE-13 — Stability: failures
- **Proves:** section `failures`: each failure with its GitHub issue and fix state.
- **Do:** Appendix A S1–S5.
- **Pass:** six rows. QARIAHV2-20 "phone storage full", 9 users, build 1718, issue #329 (open), fixed in 1901, 1902, 1922, fix not in production. QARIAHV2-19 "ANR", 6 users, #205 (closed, not planned). QARIAHV2-1Z and QARIAHV2-2S show "<5" users; QARIAHV2-2S is untracked. The journey row "never got in", Android 2027, "<5" installs, untracked.
- **Evidence:** `page-check.json`, `$E/page-13.png`.

### T-PAGE-14 — Stability: release health
- **Proves:** section `health`: crash-free sessions and users per release.
- **Do:** Appendix A S6–S8.
- **Pass:** seven releases. 1718: 16,238 sessions, 3,434 users, 99.88% sessions, 99.83% users. 2877: 190 sessions, 42 users, 98.95% / 95.24%, marked as failing (the file says `failing: 1`). The thresholds 99.5% and 99% show. A share below 1 never shows as "100%" (G7).
- **Evidence:** `page-check.json`, `$E/page-14.png`.

### T-PAGE-15 — Stability: ANR and App Store
- **Proves:** `card.anr` and the App Store part of `stores`.
- **Do:** Appendix A S9–S11.
- **Pass:** Play (2026-10-15): day 0.99%, 7 days 2.19%, 28 days 1.71%, about 200 users a day. Sentry (2026-10-18): Android ANR "—" (a small cell, "<5" of 370); iOS hangs "—" ("<5" of 441); iOS killed "0% of 441". App Store reports: "pending", with no number. Record how `appStore: {none: true}` shows (G10).
- **Evidence:** `page-check.json`, `$E/page-15.png`.

### T-PAGE-16 — v1 restore
- **Proves:** section `restore`: 30 days per day, totals, and merges with a non-zero skip counter.
- **Do:** Appendix A V1–V2. Manual: the daily chart.
- **Pass:** the totals (2,492 installs; checked 1,036 / 3,010; merged 108 / 113; skipped 42 / 43; sign-in started 2,447 / 2,988; succeeded 994 / 1,026; failed 36 / 52; abandoned 1,410 / 1,669). Merges with a non-zero skip counter: 0 (a real zero). The chart spans 2026-09-18 to 2026-10-17. If the page splits by platform: iOS sign-in failed "<5".
- **Evidence:** `page-check.json`, `$E/page-16.png`.

### T-PAGE-17 — v1
- **Proves:** sections `stores` (Play daily users by version), `v1Backend` and `platforms`.
- **Do:** Appendix A B-*.
- **Pass:** v1 backend 7 days (2026-10-11 to 2026-10-17): 1,797 play events, 390 estimated devices, 23 accounts updated, 0 favourites added. 30 days: 8,549, 1,677, 93, 18 (5 users). Newest signup 2026-09-30; newest favourite 2026-10-07. Play: v2 170 users on 2026-10-15 (versionCode 1717: 100, 2027: 70); 2026-10-16 and 2026-10-17 not published yet; v1 "—" on every day, never 0. The shutdown checks: one note at the bottom, with no numbers.
- **Evidence:** `page-check.json`, `$E/page-17.png`.

### T-PAGE-18 — About
- **Proves:** the rules, each section's definition, status, source and run time, and the card-match streak.
- **Do:** Appendix A A1–A5. Manual: the list of sections and the streak.
- **Pass:** the six rules (lab, person, suppression, rates, days, privacy); 15 sections, 13 `ok` and 2 `partial` (stores, platforms), each with its source and its run time (card: 12,696 ms or 12.7 s) (G29). The streak from the crafted checks is 5 days through 2026-10-17; 2026-10-12 shows as a mismatch. The streak follows the rule of `check.mjs streak()` (G14).
- **Evidence:** `page-check.json`, `$E/page-18.png`.

### T-PAGE-19 — The automated comparison is clean
- **Proves:** all 99 values in Appendix A show on their tabs.
- **Do:** `jq '.summary' "$E/page-check.json"`.
- **Pass:** `fail` is empty, and a look at the screenshots confirms each item in `weakPassToConfirmOnScreen`. A failed value is a FAIL of the case that owns its id.
- **Evidence:** `$E/page-check.json`.

---

## 5. T-DISP — the display rules (13 cases)

### T-DISP-01 — "<5" shows as text
- **Proves:** spec Display rule 1 (never a number).
- **Do:** server V; the tab texts of T-PAGE; `grep -c '<5' "$E/tabs-desktop/"text-*.txt`.
- **Pass:** "<5" shows in the failures rows (QARIAHV2-1Z, QARIAHV2-2S users; "never got in" installs), cohort 2026-05-04, and the riwayah row "other (not in catalog)" if shown. `check-text` finds no `NaN` and no `undefined`.
- **Evidence:** `$E/disp-01.txt`.

### T-DISP-02 — "<5" is a gap with a marker in a chart
- **Proves:** spec Display rule 1 (never a chart value).
- **Do:** Browser pane, Overview, Active, iOS, DAU. iOS DAU is "<5" on 38 days from 2026-06-22 to 2026-08-09. Run in the page: `[...document.querySelectorAll('main svg')].map((s,i)=>({i,label:s.getAttribute('aria-label'),paths:[...s.querySelectorAll('path')].map(p=>(p.getAttribute('d')||'').split('M').length-1)}))`. Hover the chart at 2026-06-22. Repeat on the weekly chart (week of 2026-06-22, new installs "<5") and the restore chart (sign-in failed, 2026-10-15).
- **Pass:** the iOS line breaks on those days (its path has more than one move command), each gap has a visible marker, and the read-out at 2026-06-22 says "<5". No point sits at 0 or at 5 on a "<5" day.
- **Evidence:** `$E/disp-02.json` (the script output), `$E/disp-02-*.png` (zoomed).

### T-DISP-03 — A rate shows "x% of n"
- **Proves:** spec Display rule 2.
- **Do:** Appendix A R3, R4, R6–R9.
- **Pass:** all pass ("15% of 1,219", "60% of 5,657"). A value and its n in separate cells of one row is PARTIAL.
- **Evidence:** `page-check.json`.

### T-DISP-04 — "low n" when `lowN` is true, and only then
- **Proves:** spec Display rule 2 (`lowN: true` adds "low n").
- **Do:** Value and retention tab.
- **Pass:** "low n" shows on cohort 2026-05-11 "came back" (100% of 5), 2026-05-25 D2 (19% of 26) and 2026-06-29 D2 (0% of 7, a real 0%). It does not show on cohort 2026-09-07 (n 1,963).
- **Evidence:** `$E/disp-04.png`, the tab text.

### T-DISP-05 — A null value shows "—" with its reason
- **Proves:** spec Display rule 2 ("immature, small cell or no data").
- **Do:** cohorts 2026-09-21 D28 and 2026-10-12 (immature: the whole rate is `null` in the file); cohort 2026-06-08 D7 and build 1713 D7 (a small cell: `num` "<5"); the variant 2026-10-07 (the newest cohort D2 has `den` 0: no data), chosen in the date picker.
- **Pass:** each shows "—" and a reason that tells the three kinds apart; none shows 0% (G9).
- **Evidence:** `$E/disp-05-*.png`, the tab texts.

### T-DISP-06 — "notInstrumented" shows "not instrumented in this build"
- **Proves:** spec Display rule 3 (never 0).
- **Do:** Overview content card (bookmarks, highlights); per-build rows of builds 2579 and 2881 if the page shows core events.
- **Pass:** the text "not instrumented in this build" shows; no 0 sits in its place.
- **Evidence:** `page-check.json` (O17), `$E/disp-06.png`.

### T-DISP-07 — `null` shows "—", never 0
- **Proves:** spec Display rule 4.
- **Do:** focus build 2027 ANR 7 and 28 days; Play v1 users (every day); platforms Android v1 (`playUsers7dAvg` null); Play v2 users on 2026-10-16 and 2026-10-17.
- **Pass:** each shows "—" and a reason. Record the reason text: "not measured" (the spec rule) or the file's note ("under Play's threshold", "not published yet") (G9).
- **Evidence:** `$E/disp-07.txt`, screenshots.

### T-DISP-08 — A section that is not `ok` shows its status and notes, and no numbers when pending, not configured or error
- **Proves:** spec Display rule 5.
- **Do:** (a) the fixture: stores and platforms are `partial`. (b) the variant 2026-10-16 (data `null` in the non-ok sections) and (c) the variant 2026-10-15 (the same statuses, with all numbers still in `data`): `node "$T/pw.mjs" pick --date 2026-10-16 --out "$E/disp-08b"` and the same with 2026-10-15 into `disp-08c`; then `grep -lE '11,792|19,512|1,963' "$E/disp-08c/"text-*.txt`.
- **Pass:** (a) the two `partial` cards show their numbers, their status and their notes. (b) and (c): the Active card shows "partial", TEST-NOTE-PARTIAL and its numbers; the weekly, retention and funnel cards show their status (pending, not configured, error) and TEST-NOTE-PENDING, -NOTCONF, -ERROR, and no numbers; the `grep` in (c) finds no file. Record whether the error text TEST-ERROR-TEXT shows (G11).
- **Evidence:** `$E/disp-08b/`, `$E/disp-08c/`, `$E/disp-08.txt`.

### T-DISP-09 — Definitions come from the file, behind an info icon
- **Proves:** spec Display rule 6.
- **Do:** `node "$T/pw.mjs" info --out "$E/disp-09"`; then `for p in "rolling windows; any event counts" "a partial week holds fewer days" "a share is null until EVERY member" "reciter_name is never read" "an IP is not a device"; do printf '%s\t%s\n' "$p" "$(grep -rlF "$p" "$W/dist" | wc -l)"; done > "$E/disp-09-bundle.txt"`.
- **Pass:** the info controls on the Active, weekly, retention, funnel, content and v1 cards reveal the text of the file (for example the Active text starts "distinct installs with any event on the LA day (dau)"). Each phrase has 0 hits in `dist/`: the code does not restate it.
- **Evidence:** `$E/disp-09/info-revealed.txt`, `$E/disp-09-bundle.txt`.

### T-DISP-10 — No geography, even when the file holds it
- **Proves:** spec Display rule 7 and D6.
- **Do:** `node "$T/pw.mjs" pick --date 2026-10-10 --out "$E/disp-10"`; `node "$T/check-text.mjs" "$E/expected.json" "$E/disp-10" | jq '[.scans[]|select(.scan=="geography word")]'`; `grep -rniE "byCountry|countries|\bcountry\b" "$W/dist/assets" -l`.
- **Pass:** no tab text holds Egypt, Indonesia, Turkey, Malaysia, Morocco, Lahore, Nigeria, "country", "city" or TEST-GEO; the bundle holds no geography key. The weekly chips have no country chip (the mockup has one).
- **Evidence:** `$E/disp-10/`, `$E/disp-10.txt`.

### T-DISP-11 — Thousands separators, and none in identifiers
- **Proves:** spec Display rule 8 (separators) without damage to build numbers (G13).
- **Do:** `jq '[.scans[] | select(.scan|test("separator"))]' "$E/page-check.json"`.
- **Pass:** every value of 1,000 or more in Appendix A shows with a comma; no build id shows as "1,718", "1,717", "2,027" or "2,877"; the "digit runs" list holds only dates, times, builds, versionCodes, issue numbers and years.
- **Evidence:** `$E/page-check.json`.

### T-DISP-12 — LA dates, with no conversion to the browser's time zone
- **Proves:** spec Display rule 8 (dates are the LA dates of the file).
- **Do:** `for tz in America/Los_Angeles Pacific/Kiritimati Pacific/Pago_Pago Asia/Tokyo; do node "$T/pw.mjs" pick --date 2026-10-18 --out "$E/tz-${tz//\//_}" --tz "$tz"; done`; then `for z in Pacific_Kiritimati Pacific_Pago_Pago Asia_Tokyo; do diff -r -x '*.json' "$E/tz-America_Los_Angeles" "$E/tz-$z" > "$E/tz-diff-$z.txt"; echo "$z $?"; done > "$E/disp-12.txt"`.
- **Pass:** every diff is empty (UTC+14 and UTC−11 give the same text as Los Angeles). The texts show 2026-10-18 as the snapshot date, 2026-10-17 as data through, the partial week as the week of 2026-10-12, and any weekday label agrees (Sun 18 Oct, Sat 17 Oct, Mon 12 Oct). A diff caused only by a relative age ("2 h old") is reviewed by hand.
- **Evidence:** `$E/disp-12.txt`, the diff files.

### T-DISP-13 — Percent precision does not mislead
- **Proves:** a rounded percentage never turns a share below 1 into 100%, or a share above 0 into 0% (G7).
- **Do:** Stability and the focus card.
- **Pass:** crash-free 99.88% does not show as "100%" (S7); Play ANR 0.99% and focus 0.66% (build 1717, 2026-10-10) do not show as "0%". Record the precision in use for counts-based rates, ANR rates and crash-free shares.
- **Evidence:** `$E/disp-13.txt`, screenshots.

---

## 6. T-LAY — layout and controls (7 cases)

### T-LAY-01 — 375 px wide: no horizontal scroll, 16 px gutter
- **Proves:** spec "The page" (no horizontal scroll at 375 px, 16 px gutter).
- **Do:** server V; `node "$T/pw.mjs" tabs --out "$E/tabs-375" --vw 375 --vh 812`; `jq '[.tabs[] | {name, h: .layout.horizontalScroll, sw: .layout.scrollWidth, off: (.layout.offenders|length)}]' "$E/tabs-375/tabs.json"`; measure the left and right gap of the first card in the Browser pane (mobile preset).
- **Pass:** `horizontalScroll` is false on every tab, with no offenders; the gutter is 16 px (±1) on both sides. A table may scroll inside its own card. On the base branch, `/reciters` at 375 px had a page width of 680 px (a fixed 200 px nav column and 24 px padding), so this case fails unless the Layout changes (G4).
- **Evidence:** `$E/tabs-375/tabs.json`, `shot-*.png`.

### T-LAY-02 — 375 px with the open controls
- **Proves:** the open date picker, an open status note, "show all" and the weekly table stay inside the page width.
- **Do:** Browser pane, mobile preset: open each control; run `document.documentElement.scrollWidth`.
- **Pass:** the value is 375 or less in every state.
- **Evidence:** `$E/lay-02-*.png`, `$E/lay-02.txt`.

### T-LAY-03 — Desktop
- **Proves:** the page works at 1280 and 1920 px and follows mockup v0.3.
- **Do:** `tabs-desktop` (1280) and `node "$T/pw.mjs" tabs --out "$E/tabs-1920" --vw 1920 --vh 1080`; compare the screenshots with the mockup by eye.
- **Pass:** no horizontal scroll; Active is the largest card on Overview; weekly and content cards span the full width; the charts are SVG (`svgCount` > 0) with no chart library (T-SEC-03).
- **Evidence:** `tabs-desktop/`, `tabs-1920/`.

### T-LAY-04 — Tab switching
- **Proves:** each tab shows its own panel only.
- **Do:** from `tabs.json` and the screenshots; in the Browser pane, use the keyboard (Tab, then Enter or the arrow keys) on the tab list.
- **Pass:** each click shows one panel and marks its tab as selected (`aria-selected` when the tabs have the `tab` role); the keyboard reaches the tabs (INFO for the arrow keys). A tab switch makes no new `/api/engagement` request (INFO).
- **Evidence:** `tabs.json` `.requests`, `$E/lay-04.txt`.

### T-LAY-05 — The date picker
- **Proves:** spec "Header" (a date picker from `/api/engagement/dates`).
- **Do:** `node "$T/pw.mjs" pick --date 2026-10-17 --out "$E/lay-05"`; then choose 2026-10-18 again in the Browser pane.
- **Pass:** `pickMethod` is not null; the picker lists 120 dates, newest first; a request `/api/engagement?date=2026-10-17` happens; the header shows 2026-10-17; people total shows 6,111 and the Active DAU of the last day shows 701; back on 2026-10-18 the page shows 6,483 and 692.
- **Evidence:** `$E/lay-05/pick.json`, its texts.

### T-LAY-06 — The status chips
- **Proves:** spec "Header" (one chip for each section that is not `ok`, with its notes on tap).
- **Do:** `node "$T/pw.mjs" chips --out "$E/lay-06a"`; `node "$T/pw.mjs" chips --date 2026-10-16 --out "$E/lay-06b"`.
- **Pass:** fixture: 2 chips (stores, platforms), and a tap shows the note (the stores note holds "App Sessions Standard"). Variant 2026-10-16: 4 or more chips (partial, pending, not configured, error), each with its TEST-NOTE text. No chip for an `ok` section.
- **Evidence:** `$E/lay-06a/chips.json`, `$E/lay-06b/chips.json`.

### T-LAY-07 — The route is lazy
- **Proves:** spec "The page" (`React.lazy`).
- **Do:** `grep -nE "lazy\(" "$W/src/App.tsx"`; `jq '.entryDynamicImports, .staticallyInEntry' "$E/chunks-report.json"`.
- **Pass:** `App.tsx` uses `lazy(`; the entry has a dynamic import of a `src/pages/engagement/` module and no static one.
- **Evidence:** `$E/lay-07.txt`.

---

## 7. T-ROB — robustness (8 cases)

### T-ROB-01 — Every section status renders
- **Proves:** the page survives each status without an error.
- **Do:** the `pick` runs of T-DISP-08 (2026-10-16 and 2026-10-15).
- **Pass:** every tab renders; `consoleErrors` holds no `pageerror` and no React error (the base's own 500s for `/api/reciters` and `/api/audit` are known noise: no local catalog).
- **Evidence:** `$E/disp-08b/pick.json`, `$E/disp-08c/pick.json`.

### T-ROB-02 — A missing section
- **Proves:** the page survives a file without `weekly` and `focus` (G21).
- **Do:** `node "$T/pw.mjs" pick --date 2026-10-14 --out "$E/rob-02"`.
- **Pass:** every tab renders; the weekly-based cards and the focus card show a "no data" state; the other cards show their numbers (people total 6,483); no `pageerror`.
- **Evidence:** `$E/rob-02/`.

### T-ROB-03 — An empty dates list
- **Proves:** the page works when `snapshots/daily/` is empty.
- **Do:** server V-empty; `node "$T/pw.mjs" tabs --out "$E/rob-03"`.
- **Pass:** the page shows the latest file (6,483); the picker is empty, disabled or shows the latest only; no `pageerror`.
- **Evidence:** `$E/rob-03/`.

### T-ROB-04 — API errors on the page
- **Proves:** the page shows an error state, not a blank page, for each error answer.
- **Do:** (a) `pick --date 2026-10-13` (version 2); (b) `pick --date 2026-10-11` (not JSON); (c) the no-binding server of T-API-13: `tabs`; (d) server V-none: `tabs`; (e) server V: load the page, stop the server, then choose another date in the Browser pane.
- **Pass:** (a) the page shows "unsupported snapshot version"; (b)–(e) the page shows a fixed error text, no stack, no bucket name and no blank screen.
- **Evidence:** `$E/rob-04-*/`, screenshots.

### T-ROB-05 — Markup in the data shows as text
- **Proves:** labels, notes, rules and definitions cannot inject HTML or script.
- **Do:** `node "$T/pw.mjs" xss --date 2026-10-09 --out "$E/rob-05"`.
- **Pass:** `xssFlag` is null, `xssDefElement` is 0, no `dialog`; `literalMarkupShown` is true or the TEST-XSS texts show as plain text.
- **Evidence:** `$E/rob-05/xss.json`.

### T-ROB-06 — `den` 0
- **Proves:** a rate with `den` 0 gives "—" (no data) and no division error.
- **Do:** `pick --date 2026-10-07`; the newest cohort row.
- **Pass:** "—" with a "no data" reason; no `NaN`, no `Infinity`.
- **Evidence:** `$E/rob-06/`.

### T-ROB-07 — No uncaught errors on the normal path
- **Proves:** the page runs clean on the fixture.
- **Do:** `jq '.consoleErrors' "$E/tabs-desktop/tabs.json" "$E/tabs-375/tabs.json"`.
- **Pass:** no `pageerror`, no React warning about keys or state updates; only the known 500 noise.
- **Evidence:** the two `tabs.json` files.

### T-ROB-08 — The client fails closed, and the API is the real gate
- **Proves:** a broken or odd `/api/me` answer hides the page, and a forged `true` in the browser still gets no data.
- **Do:** (a) server V: `node "$T/pw.mjs" nav --me fail --out "$E/rob-08a" --chunks "$E/engagement-chunks.txt"`. (b) server V: `--me string` and `--me one` (INFO). (c) server O: `node "$T/pw.mjs" tabs --me true --out "$E/rob-08c"`.
- **Pass:** (a) no nav link; `/engagement` ends on `/reciters`; no chunk request. (b) INFO: record whether `"true"` or `1` shows the link (the spec says "true"). (c) the page may load, but it shows an error state and none of the snapshot numbers (`grep -l '6,483' "$E/rob-08c/"text-*.txt` finds nothing).
- **Evidence:** `$E/rob-08a/nav.json`, `$E/rob-08b*/nav.json`, `$E/rob-08c/`.

---

## 8. T-SEC — security and privacy (10 cases)

### T-SEC-01 — No secret, bucket name or address in the client bundle
- **Proves:** the client bundle holds no server-side value.
- **Do:** `for kv in "bucket=$B" binding=SIGNALS_R2 list=ENGAGEMENT_VIEWERS testmail=example.test s3=r2.cloudflarestorage.com latest=snapshots/latest.json daily=snapshots/daily; do printf '%s\t%s\n' "${kv%%=*}" "$(grep -rlF -- "${kv#*=}" "$W/dist" | wc -l)"; done > "$E/sec-01.txt"` (the file holds labels and counts, never the values); compare the e-mail-like strings: `grep -rhoE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$W/dist" | sort -u > "$E/sec-01-mail-ref.txt"`, the same for `$WB/dist` (after `npm --prefix "$WB" run build`), then `comm -13` of the two lists.
- **Pass:** every count is 0 (the bucket key paths may be INFO if the client builds no URL from them); no new e-mail-like string.
- **Evidence:** `$E/sec-01.txt`, `$E/sec-01-mail-new.txt`.

### T-SEC-02 — No snapshot data in the bundle
- **Proves:** the static chunk, which any signed-in user can fetch by URL, holds no real counts (G26).
- **Do:** `for p in "Zaynab Talha" 1004465a8148 QARIAHV2-20 "phone storage full" 11950 "rolling windows; any event counts"; do printf '%s\t%s\n' "$p" "$(grep -rlF -- "$p" "$W/dist" | wc -l)"; done > "$E/sec-02.txt"`; `ls "$W/dist/assets" | grep -c '\.map$' >> "$E/sec-02.txt"`.
- **Pass:** every count is 0 (the fixture is not imported by production code). Source maps: INFO (record the count; when present, repeat the grep on them).
- **Evidence:** `$E/sec-02.txt`.

### T-SEC-03 — No new runtime dependency and no chart library
- **Proves:** spec "The page" (hand-written SVG charts, no chart library).
- **Do:** `git -C "$C" diff "$BASE" "$REF" -- package.json > "$E/sec-03.txt"`; `grep -oiE '"node_modules/(recharts|chart\.js|d3[^"]*|@visx[^"]*|@nivo[^"]*|victory[^"]*|echarts|plotly[^"]*|apexcharts|highcharts|@observablehq[^"]*)"' "$W/package-lock.json" | sort -u >> "$E/sec-03.txt"`.
- **Pass:** `dependencies` is unchanged; no chart package in the lockfile. New `devDependencies` are listed and allowed only for tests (a DOM library such as jsdom or happy-dom, or `@testing-library/*`) (G27).
- **Evidence:** `$E/sec-03.txt`.

### T-SEC-04 — No new third-party script or stylesheet
- **Proves:** the change adds no external origin to the page.
- **Do:** `git -C "$C" diff "$BASE" "$REF" -- index.html > "$E/sec-04.txt"`; `grep -rhoE 'https?://[A-Za-z0-9.-]+' "$W/dist" | sort -u > "$E/sec-04-ref.txt"`; the same for `$WB/dist`; `comm -13` of the two lists.
- **Pass:** `index.html` has no new `<script>` or `<link>` to another origin; the new hosts list is empty, or holds only text constants (for example a link to an issue page) that the page never fetches. The base already loads a font stylesheet from `<font host>` (G28).
- **Evidence:** `$E/sec-04.txt`, `$E/sec-04-new.txt`.

### T-SEC-05 — The page fetches from its own origin only
- **Proves:** the Engagement page sends no request to another origin.
- **Do:** `jq -r '.foreignOrigins[]' "$E"/tabs-*/tabs.json "$E"/nav-V/nav.json | sort -u > "$E/sec-05.txt"`.
- **Pass:** the list holds only `<font host>` (present on the base branch too), and nothing else.
- **Evidence:** `$E/sec-05.txt`.

### T-SEC-06 — Markup injection
- **Proves:** see T-ROB-05; this case records the static side.
- **Do:** `git -C "$C" diff "$BASE" "$REF" -- src | grep -nE '^\+.*(dangerouslySetInnerHTML|innerHTML|outerHTML|insertAdjacentHTML|document\.write)' > "$E/sec-06.txt"`.
- **Pass:** empty, or each hit writes only constant text (reviewed and named in the evidence).
- **Evidence:** `$E/sec-06.txt`.

### T-SEC-07 — The non-viewer's bundle names no hidden feature
- **Proves:** the main entry chunk gives a non-viewer no list of the page's contents.
- **Do:** find the entry file in `$W/dist-m/.vite/manifest.json` (`isEntry`); `for p in "Who uses Qariah" "Value and retention" "v1 restore" "unsupported snapshot version" "not instrumented in this build" "card-match"; do printf '%s\t%s\n' "$p" "$(grep -cF -- "$p" "$W/dist/<entry file>")"; done > "$E/sec-07.txt"`.
- **Pass:** every count is 0. The nav label "Engagement" and the route path are allowed in the entry.
- **Evidence:** `$E/sec-07.txt`.

### T-SEC-08 — No real address in the repository change
- **Proves:** the viewer list stays out of the repository (spec Access 1).
- **Do:** `git -C "$C" diff "$BASE" "$REF" | grep '^+' | grep -oE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' | sort -u > "$E/sec-08.txt"`.
- **Pass:** every address uses a test domain (`example.com`, `example.test`, `.test`, `.invalid`). Report a count and the domains only, never a full real address.
- **Evidence:** `$E/sec-08.txt` (domains only).

### T-SEC-09 — The error answers leak nothing
- **Proves:** spec API (no bucket name, key or stack); this case collects the evidence of T-IND-04, T-API-11 and T-API-13.
- **Do:** `for f in "$E"/probe-*/eng*.body "$E"/probe-*/dates.body "$E"/probe-*/checks*.body; do grep -lE 'at [^ ]+:[0-9]+|TypeError|SyntaxError' "$f"; grep -lF -- "$B" "$f"; done > "$E/sec-09.txt"`.
- **Pass:** the file is empty (no body names a stack frame, an error class or the bucket).
- **Evidence:** `$E/sec-09.txt`.

### T-SEC-10 — The server log does not print the viewer list
- **Proves:** the list does not leak into logs.
- **Do:** `grep -c "viewer@example.test" "$E"/serve-8798.log` for the Vcase run (where the list holds `other@x.test`); `grep -c "other@x.test" "$E/serve-8798.log"`.
- **Pass:** `other@x.test` (a list entry that is not the user) never appears in the log.
- **Evidence:** `$E/sec-10.txt`.

---

## 9. T-GATE — gates (8 cases)

### T-GATE-01 — Lint
- **Do:** `npm --prefix "$W" run lint > "$E/gate-01.txt" 2>&1; echo "exit=$?" >> "$E/gate-01.txt"`
- **Pass:** exit 0 (`--max-warnings 0`).
- **Evidence:** `$E/gate-01.txt`.

### T-GATE-02 — Typecheck
- **Do:** `npm --prefix "$W" run typecheck > "$E/gate-02.txt" 2>&1; echo "exit=$?" >> "$E/gate-02.txt"`
- **Pass:** exit 0.
- **Evidence:** `$E/gate-02.txt`.

### T-GATE-03 — Tests
- **Do:** `(cd "$W" && ./node_modules/.bin/vitest run --reporter=json --outputFile="$E/gate-03.json") > "$E/gate-03.txt" 2>&1; echo "exit=$?" >> "$E/gate-03.txt"`
- **Pass:** exit 0; `numFailedTests` 0.
- **Evidence:** `$E/gate-03.json`, `$E/gate-03.txt`.

### T-GATE-04 — Every base test still passes
- **Proves:** the console's existing tests (about 180) still pass.
- **Do:** `(cd "$WB" && ./node_modules/.bin/vitest run --reporter=json --outputFile="$E/gate-04-base.json")`; `jq -r '.testResults[].assertionResults[] | (.ancestorTitles + [.title]) | join(" > ")' "$E/gate-04-base.json" | sort > "$E/base-tests.txt"`; `jq -r '.testResults[].assertionResults[] | select(.status=="passed") | (.ancestorTitles + [.title]) | join(" > ")' "$E/gate-03.json" | sort > "$E/ref-passed.txt"`; `comm -23 "$E/base-tests.txt" "$E/ref-passed.txt" > "$E/gate-04.txt"`.
- **Pass:** `gate-04.txt` is empty. Record the base count (`wc -l base-tests.txt`) and the new count.
- **Evidence:** `$E/gate-04.txt`, the counts.

### T-GATE-05 — Build
- **Do:** `npm --prefix "$W" run build > "$E/gate-05.txt" 2>&1; echo "exit=$?" >> "$E/gate-05.txt"`
- **Pass:** exit 0; `dist/assets` holds a separate chunk for the page (confirmed in T-ACC-13).
- **Evidence:** `$E/gate-05.txt`.

### T-GATE-06 — The implementers' tests cover the spec's list
- **Proves:** spec "Files" and "Test and validation" 2 (access, handlers with a fake bucket and a fake user, formatters, charts, a render of each tab).
- **Do:** `ls "$W/functions/_lib/__tests__/engagement.test.ts"`; `jq -r '.testResults[].name' "$E/gate-03.json" | sed "s#$W/##" > "$E/gate-06.txt"`; grep the test names for each tab name; `cmp "$W/src/pages/engagement/__fixtures__/snapshot.json" "$BASE_WT/src/pages/engagement/__fixtures__/snapshot.json"`.
- **Pass:** the access test file exists; handler, formatter and chart tests exist; a passing render test names each of the 7 tabs. The fixture is unchanged (INFO if it changed: then Appendix A comes from the new file).
- **Evidence:** `$E/gate-06.txt`.

### T-GATE-07 — CI on the pull request
- **Proves:** spec "Test and validation" 2 (Vitest in CI, from console PR #16).
- **Do:** `gh pr list -R "$CR" --head "<branch of REF>" --json number,url` then `gh pr checks <n> -R "$CR" > "$E/gate-07.txt"`.
- **Pass:** every check passes. BLOCKED when PR #16 has not merged and the PR has no CI; say so.
- **Evidence:** `$E/gate-07.txt`.

### T-GATE-08 — The tests pass in other time zones
- **Proves:** no test (and no formatter under test) depends on the machine's time zone.
- **Do:** `for tz in Pacific/Pago_Pago Pacific/Kiritimati; do (cd "$W" && TZ=$tz ./node_modules/.bin/vitest run) > "$E/gate-08-${tz//\//_}.txt" 2>&1; echo "$tz exit=$?"; done > "$E/gate-08.txt"`
- **Pass:** exit 0 in both, with the same test count as T-GATE-03.
- **Evidence:** `$E/gate-08*.txt`.

---

## 10. T-LIVE — deploy and live validation (8 cases)

Derive the names; do not type them: `PROJECT=$(jq -r '.scripts.deploy' "$W/package.json" | sed -E 's/.*--project-name ([^ ]+).*/\1/')`;
`MAIN=$(grep -o "MAIN_HOST_URL = '[^']*'" "$W/functions/_lib/access.ts" | cut -d"'" -f2)`. Every call here is a
read. The owner signs in; the agent never enters a password.

### T-LIVE-01 — The local workflow of the spec works
- **Proves:** spec "Deploy" (locally: `npm run dev:full` with `ALLOW_DEV_AUTH`, a fake user and the fixture in a local R2 bucket).
- **Do:** in `$W`: write `.dev.vars` with `ALLOW_DEV_AUTH=true`, `OPS_DEV_USER=viewer@example.test`, `ENGAGEMENT_VIEWERS=viewer@example.test`; seed `"$W/.wrangler/state"` (`seed.mjs "$W" "$FX/full" "$W/.wrangler/state" "$B"`); run `npm run dev:full` in the background; open `http://localhost:5173/engagement` in the Browser pane. `dev:full` has fixed ports (8788 and 5173): run it only when `lsof -nP -iTCP:8788 -iTCP:5173 -sTCP:LISTEN` prints nothing; else BLOCKED until they are free. Stop it by its own PID after the check.
- **Pass:** the page renders the fixture (people total 6,483).
- **Evidence:** `$E/live-01.png`, `$E/live-01.txt`.

### T-LIVE-02 — The viewer secret exists on production before the first deploy of the page
- **Proves:** spec "Deploy" (the secret before the first deploy).
- **Do:** `npx wrangler pages secret list --project-name "$PROJECT" > "$E/live-02.txt"` (names only; the owner's token). If the agent's shell has no token, the owner runs it and gives the names only (owner-assisted).
- **Pass:** `ENGAGEMENT_VIEWERS` is listed for production, and the owner confirms that it was set before the deploy of T-LIVE-03.
- **Evidence:** `$E/live-02.txt` (names only).

### T-LIVE-03 — A production deploy of the merged commit
- **Proves:** spec "Deploy" (`npm run deploy`, or deploy on merge after PR #16).
- **Do:** `npx wrangler pages deployment list --project-name "$PROJECT" --environment production > "$E/live-03.txt"` (or `gh run list -R "$CR" --workflow <deploy workflow> --limit 3`).
- **Pass:** the newest production deployment names the merge commit of the Phase 2 PR.
- **Evidence:** `$E/live-03.txt`.

### T-LIVE-04 — Production refuses an unauthenticated caller on the new paths
- **Proves:** Access and the gate cover the engagement paths in production.
- **Do:** `for p in /api/engagement /api/engagement/dates /api/engagement/checks /engagement; do curl -s -o /dev/null -w "$p %{http_code} %{redirect_url}\n" "$MAIN$p"; done > "$E/live-04.txt"`; the same on the newest deployment URL from T-LIVE-03 (`<deployment URL>`).
- **Pass:** the main host redirects to the Access sign-in (3xx) or refuses (401/403) on every path; the deployment URL answers 401 `{"error":"unauthenticated"}` on the API paths and 403 on `/engagement`. No 200, no data.
- **Evidence:** `$E/live-04.txt` (hosts replaced by `<main host>` and `<deployment URL>`).

### T-LIVE-05 — The owner sees the page, and it matches that day's snapshot (owner-assisted)
- **Proves:** the exit criterion ("the page matches that day's snapshot, for each tab; the owner sees it").
- **Do:** the owner signs in at `<main host>` on the desktop and opens `/api/engagement`. With the owner's consent, the agent reads that JSON page text through the Chrome extension (read only) into `$E/live-snapshot.json`, and runs `expected.mjs` on it into `$E/live-expected.json`. The owner opens `/engagement`; the agent reads each tab's text through the extension into `$E/live-tabs/text-NN-<tab>.txt`, then runs `check-text.mjs`. The agent also reads the response headers of `/api/engagement` (network list).
- **Pass:** `check-text` reports no failure for the live day's values; the snapshot date in the header equals the file's `date`; `/api/engagement` has `cache-control` with `private` and `no-store`, and no `cf-cache-status: HIT`.
- **Evidence:** `$E/live-check.json`, `$E/live-05.txt`, screenshots.

### T-LIVE-06 — The page on a phone (owner-assisted)
- **Proves:** spec "Test and validation" 3 (a check at 375 px).
- **Do:** the owner opens `/engagement` on a phone, or the agent sets the extension's window to 375 px on the owner's signed-in desktop browser and reads `document.documentElement.scrollWidth` on each tab.
- **Pass:** no sideways scroll on any tab.
- **Evidence:** `$E/live-06.txt`, screenshots.

### T-LIVE-07 — A signed-in account that is not on the list sees nothing (owner-assisted)
- **Proves:** the exit criterion ("sees no link, and `/api/engagement` answers it 404").
- **Do:** the owner signs in with `<second account>` (it passes Access but is not in `ENGAGEMENT_VIEWERS`). The owner, or the agent through the extension, checks: the nav; `/engagement`; `/api/engagement`, `/api/engagement/dates`, `/api/engagement/checks` against `/api/nope-7f3a`; `/api/me`.
- **Pass:** no "Engagement" link; `/engagement` ends on `/reciters`; the three API paths answer 404 with the same body as `/api/nope-7f3a`; `/api/me` has no `engagement` field. BLOCKED (owner) when no second account exists.
- **Evidence:** `$E/live-07.txt`.

### T-LIVE-08 — The page follows the next daily snapshot
- **Proves:** the page shows the newest file without a deploy.
- **Do:** on the day after T-LIVE-05, after the snapshot workflow ran (`gh run list -R omar-zarka/qariah-v2 --workflow signals-snapshot.yml --limit 1`), the owner reloads `/engagement`.
- **Pass:** the header date moves forward by one day, and the date picker lists the previous day. INFO when the workflow did not run; say why.
- **Evidence:** `$E/live-08.txt`.

---

## 11. Spec gaps and contradictions found while writing this plan

The design's authors decide each item. A case that depends on an item names it. "Measured" means the author
confirmed it on the base branch (`qariah/engagement-base`, `8b7205a`) on 2026-10-18.

| # | Gap or contradiction | Where | Proposal |
|---|---|---|---|
| G1 | **Measured.** An unknown `/api/*` path answers **200 with the SPA page** (`text/html`), not 404: no Function serves it, so Pages falls back to `index.html`. "404 with the same body as an unknown API path" is impossible unless the change also adds an `/api` catch-all that answers 404. The spec does not say to add one. | Access 3 | Add `functions/api/[[path]].ts` (or a middleware rule) that answers the same 404 body for every unknown `/api/*` path, and use that body for a non-viewer. |
| G2 | **Measured.** The unknown path answers with `cache-control: public, max-age=0, must-revalidate`. Rule 5 puts `private, no-store` on every engagement response, the non-viewer 404 included. The headers then differ, and the difference tells a non-viewer that the path exists. The spec says "same body" only. | Access 3 vs 5 | Give the catch-all 404 of G1 the same headers, `private, no-store` included. |
| G3 | **Measured.** The app has **no catch-all route**: `/engagement` and any unknown path render an empty layout and stay on their path. Only `/` redirects to `/reciters`. "The app's normal redirect to `/reciters`" does not exist today. | Access 4 | Add `<Route path="*" element={<Navigate to="/reciters" replace />} />`, and list it under `src/App.tsx`. |
| G4 | **Measured.** At 375 px the console layout is 680 px wide (a fixed 200 px nav column, 24 px side padding): the main column is 103 px. The page cannot meet "no horizontal scroll, 16 px gutter" unless `Layout.tsx` gets a narrow-screen nav. The Files table lists `Layout.tsx` only for the nav link. The 16 px gutter also differs from the layout's 24 px padding. | The page; Files | Say that `Layout.tsx` gets a narrow-screen layout (for example the nav above the content below 768 px), and which gutter wins. |
| G5 | The tab names and order differ from mockup v0.3, which the spec says to follow ("the same tabs"). Mockup: Overview, Who uses Qariah, **Retention**, Stability, **v1 app**, v1 restore, and About as a button. Spec: Overview, Who uses Qariah, **Value and retention**, Stability, v1 restore, **v1**, About as a tab. | The page | Name the spec table as the authority (this plan does). |
| G6 | Mockup parts have no source in the snapshot or no place in the spec: the rollout strip (Android 80%, iOS 100%, the ladder), "Snapshot … · 2 h old" (amber after 30 h), "Matches Daily card ↗", the A/B gate card (`card.ab` is in the file but in no tab), "Set up App Store Connect metrics", "What stops if the backend shuts down". The rollout percentages are not in the file, so the page can show them only by hard-coding them. | The page | List what the page drops. Keep the staleness badge (it uses `generatedAt` only), or drop it explicitly. |
| G7 | Precision: the example "37% of 1,219" implies whole percents. Whole percents make crash-free 99.88% read "100%" (against a 99.5% bar) and make ANR rates of 0.99% and 1.26% read "1%". The mockup shows crash-free with 2 decimals. | Display 2 | Give one precision per kind: counts-based rates whole; ANR rates 2 decimals; crash-free 2 decimals. |
| G8 | Shares without `{num, den}`: crash-free shares (`health`) and Play ANR rates (`card.anr.play`, `focus`). "A rate shows its value with its n": what is n here (sessions, users, none)? | Display 2 | Say "n = sessions or users of the release" for crash-free, and "no n" for Play rates. |
| G9 | Null reasons. "`null` shows — with 'not measured'" gives the wrong reason for `stores` and `platforms`, where `null` means "under Play's threshold, not 0" or "not published yet", and the file carries a `note` with the right reason. An immature cohort stores the **whole rate** as `null` (not `{value: null}`), so the generic rule says "not measured" where the rate rule wants "immature". | Display 2, 4 | Prefer the file's `note`; a `null` rate in `retention` = "immature"; `{value: null}` = small cell (a side is "<5") or no data (`den` 0). |
| G10 | Shapes that no display rule covers: `card.anr.appStore: {none: true}`, a failed source `{available: false}`, `engagement` builds with `notMeasurable: true` (build 2877: users 0, lab 36), the nested `stores.ios: {status: "pending", note}` inside a `partial` section, and `focus` measures with their own `status`. | Display | Add one line for each shape. |
| G11 | An `error` section has an `error` text (300 characters at most). The spec says "status and notes"; it does not say whether the `error` text shows. | Display 5 | Show it: Phase 1 already strips secrets from it. |
| G12 | `asOf` and `generatedAt` are UTC timestamps, not LA dates. "No time zone conversion in the browser" does not say how to show "events received by" (`2026-10-18T18:00Z` = 11:00 PT). Showing PT needs a fixed conversion to `America/Los_Angeles`; showing UTC needs a label. | Header; Display 8 | Show "2026-10-18 11:00 PT" with `Intl` and `timeZone: 'America/Los_Angeles'`; never use the browser zone; never parse a date-only string with `new Date()`. |
| G13 | Thousands separators against identifiers: build numbers and versionCodes are JSON numbers (`health.releases[].versionCode`, `stores…topVersionCodes`, `card.anr.play.codes`). A generic formatter writes "1,718". | Display 8 | Exempt builds, versionCodes, issue numbers, page numbers, surah numbers and years. |
| G14 | "The page computes no number of its own", but About shows "the card-match streak", which is a count computed from `checks` (`check.mjs streak()`: days in a row, ending at the newest check, with `valid` and `match === true`). | About; Source | Let the page apply exactly that rule, or let the API return the streak. |
| G15 | `checks?days=`: no default (the example shows 14), no bounds (0, negative, not a number, 100000; a large value can fan out into many bucket reads), no meaning (the newest N files, or the N days before today?), no order. | API row 4 | Default 14, clamp to 1..60, the newest N files, newest first; 400 for a non-number. |
| G16 | No answer is given for a missing `snapshots/latest.json` (before the first run, or after a wipe), or for a stored file that is not JSON. | API | 404 "no snapshot yet" and 502 with the fixed bucket-error text. |
| G17 | "A bad date": the pattern only, or also a calendar check (2026-02-30, 2026-13-01)? Not said for `?date=` (empty) or a repeated `date`. | API row 2 | Pattern plus a real calendar date → else 400; empty → 400. |
| G18 | R2 `list` returns at most 1,000 keys per call. "Newest first, max 120" needs every page (the cursor), or the newest file is missing after about 1,000 days. | API row 3 | Follow the cursor (T-IND-05 tests it). |
| G19 | The mockup shows percentages on the funnel bars. A percentage of a funnel step is a number that the page computes. | The page | Allow derived shares on the page, or show counts only. |
| G20 | `content` holds two windows (`last30d`, `since3_2_0`); the spec does not say which shows first, or whether both show. The reciters list holds 51 rows (top 50 + "other (not in catalog)"): does "show all up to 50" include "other"? Surahs come as numbers only: a surah name needs a name table in code. | The page (Overview) | Default `last30d` with a window toggle; show "other" as the last row; allow a surah-name table (labels, not numbers). |
| G21 | The schema requires all 15 sections, but the API passes the file through after the version check only. The spec does not say what a card shows when its section is absent. | Display | "Section missing" on the card, like `not_configured`. |
| G22 | Unknown sections or fields in a future file: "no geography even if a future file holds it" implies "render only known sections", but the spec does not say it in general. | Display 7 | Render known sections and known fields only. |
| G23 | The API lists 400 and 502 answers but does not say that the viewer check comes first. A 400 or a 502 to a non-viewer tells that the endpoint exists. | Access 3; API | Check the viewer before any parameter or bucket work (T-ACC-02, T-IND-02 test it). |
| G24 | The 404 rule covers `GET`. HEAD and POST fall through to the Pages assets (base: HEAD → 200 HTML, POST → 405). | Access 3 | Say the rule holds for every method, or accept the fall-through. |
| G25 | `/api/me` now carries the access flag but has no `cache-control` (base). It is not an "engagement response" in the spec's words. | Access 4, 5 | Give `/api/me` `private, no-store` too. |
| G26 | "The page code is not downloaded" for a non-viewer, but any signed-in user can fetch the static chunk by its URL. That is safe only if the chunk holds code and no data (no imported fixture, no viewer list). | Access 4 | Add: "the client bundle never holds snapshot data or the list" (T-SEC-01/02 test it). |
| G27 | "A render test of each tab" needs a DOM library (jsdom, happy-dom, `@testing-library/react`) or `react-dom/server`; none is installed. The spec forbids a chart library but does not say whether test-only dev dependencies are allowed. | Files (tests) | Allow test-only dev dependencies, or require `react-dom/server`. |
| G28 | **Measured.** The console already loads a font stylesheet from a third-party host (`index.html`). "Requests to its own origin only" can apply to the page's new requests only. | Security | Note the known exception, or self-host the font. |
| G29 | "Run time" in About: the file holds `ms` (a duration) for each section and one `generatedAt` for the file. | About | Say "run time = `ms`". |
| G30 | Deploy order: with deploy on merge (PR #16), the merge itself deploys, so "the secret before the first deploy of the page" needs the secret before the merge. A preview deploy has no `ENGAGEMENT_VIEWERS` (fail closed, which is fine) and `SIGNALS_R2` has no preview bucket. | Deploy | Set the secret before the merge; state the preview behaviour. |
| G31 | "Without spaces": trim each entry only, or remove inner spaces too? Separators other than a comma (semicolon, new line) are not mentioned. | Access 1 | Trim each entry; comma only. |
| G32 | The base stub `EngagementPage.tsx` says "the route loads this file lazily, and only for a viewer (see App.tsx)", but the base `App.tsx` has no such route yet. Informational. | Base | None. |
| G33 | Which funnel views show: the file has `all` and `aged30`, total and by platform, and six more extra rows (`loggedInCardRule`, three "Really used" parts). The spec names two extra rows only. | The page (Overview) | List the views and rows. |
| G34 | The date picker and `latest.json`: when `latest.date` is not in the dates list (a failed daily upload), what does the picker show as selected? | Header | Show "latest (<date>)" as the first entry. |

---

## Appendix A — expected values (from the fixture of 2026-10-18)

Generated by `expected.mjs` from `src/pages/engagement/__fixtures__/snapshot.json`; `check-text.mjs` matches each
pattern against the tab text, with white space collapsed. A rate may also show 1 or 2 decimals (for example
"59.7% of 5,657"). For S7 the page may show 99.88% or 99.9%, but not 100%. "Weak" values need a look at the
screenshot.

**Header** (2)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| H1 | snapshot date | `date` | 2026-10-18 |  |
| H2 | data through | `dataThrough` | 2026-10-17 |  |

**Overview** (38)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| O1 | people total | `card.data.people.total` | 6,483 |  |
| O2 | people iOS | `card.data.people.iOS` | 3,621 |  |
| O3 | people Android | `card.data.people.Android` | 2,862 |  |
| O4 | installed | `card.data.people.installed` | 4,156 |  |
| O5-opened | journey Opened | `card.data.journey[opened]` | Opened … 6,440 |  |
| O5-past_loading | journey Past loading | `card.data.journey[past_loading]` | Past loading … 6,305 |  |
| O5-logged_in | journey Logged in | `card.data.journey[logged_in]` | Logged in … 375 |  |
| O5-started | journey Started | `card.data.journey[started]` | Started … 4,494 |  |
| O5-used_it | journey Really used | `card.data.journey[used_it]` | Really used … 4,253 |  |
| O6 | active total DAU 2026-10-17 | `active.data.total.dau[119]` | 692 |  |
| O7 | active total WAU 2026-10-17 | `active.data.total.wau[119]` | 3,167 |  |
| O8 | active total MAU 2026-10-17 | `active.data.total.mau[119]` | 8,057 |  |
| O9 | weekly new installs, week of 2026-10-05 | `weekly.data.total.newInstalls[22]` | 1,396 |  |
| O10 | weekly new installs, partial week of 2026-10-12 | `weekly.data.total.newInstalls[23]` | 1,067 |  |
| O11 | the partial week is marked | `weekly.data.partialLastWeek` | partial | yes |
| O12-playback_started | use last 30 days playback_started events | `use.data.last30d.events.playback_started.events` | 91,902 |  |
| O12-meaningful_listen | use last 30 days meaningful_listen events | `use.data.last30d.events.meaningful_listen.events` | 74,121 |  |
| O12-playback_completed | use last 30 days playback_completed events | `use.data.last30d.events.playback_completed.events` | 65,058 |  |
| O12-mushaf_page_opened | use last 30 days mushaf_page_opened events | `use.data.last30d.events.mushaf_page_opened.events` | 80,333 |  |
| O12-mushaf_page_read | use last 30 days mushaf_page_read events | `use.data.last30d.events.mushaf_page_read.events` | 25,739 |  |
| O13-installed | funnel Installed | `funnel.data.all.total.steps[installed]` | 11,933 |  |
| O13-opened | funnel Opened | `funnel.data.all.total.steps[opened]` | 11,792 |  |
| O13-pastLoading | funnel Past loading | `funnel.data.all.total.steps[pastLoading]` | 11,629 |  |
| O13-loggedIn | funnel Logged in | `funnel.data.all.total.steps[loggedIn]` | 994 |  |
| O13-mau | funnel Still monthly active | `funnel.data.all.total.steps[mau]` | 8,057 |  |
| O13-churned | funnel Churned | `funnel.data.all.total.steps[churned]` | 3,893 |  |
| O13-started | funnel Started | `funnel.data.all.total.steps[started]` | 7,974 |  |
| O13-reallyUsed | funnel Really used | `funnel.data.all.total.steps[reallyUsed]` | 7,528 |  |
| O14-r1 | reciter #1 name | `content.data.last30d.reciters[0].label` | Zaynab Talha |  |
| O15-r1 | reciter #1 listeners | `content.data.last30d.reciters[0].installs` | 2,610 |  |
| O14-r2 | reciter #2 name | `content.data.last30d.reciters[1].label` | Hajjah Maria Ulfah |  |
| O15-r2 | reciter #2 listeners | `content.data.last30d.reciters[1].installs` | 1,002 |  |
| O14-r3 | reciter #3 name | `content.data.last30d.reciters[2].label` | Umm Jamaal Ud-Din |  |
| O15-r3 | reciter #3 listeners | `content.data.last30d.reciters[2].installs` | 708 |  |
| O16 | riwayah #1 | `content.data.last30d.riwayah[0]` | Hafs A'n Assem … 4,101 |  |
| O17 | bookmarks/highlights not instrumented | `content.data.last30d.bookmarks` | not instrumented in this build |  |
| O18 | focus title | `focus.data.focus.title` | Android vc2027 against vc1717 on ANR |  |
| O19 | focus end condition | `focus.data.focus.endCondition` | vc2027 at 100% in Play production |  |

**Who uses Qariah** (8)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| W1 | iOS v2 installs all time | `platforms.data.iOS.v2.installsAllTime` | 6,739 |  |
| W2 | Android v2 installs all time | `platforms.data.Android.v2.installsAllTime` | 5,210 |  |
| W3 | iOS v2 30-day actives | `platforms.data.iOS.v2.mau30` | 4,529 |  |
| W4 | Android v2 30-day actives | `platforms.data.Android.v2.mau30` | 3,527 |  |
| W5 | v1 backend estimate (7 days) | `platforms.data.both.v1Backend.estDevices7d` | 390 |  |
| W6 | iOS v1 pending note | `platforms.data.iOS.v1.note` | App Sessions Standard |  |
| W7 | weekly iOS new installs week of 2026-10-05 | `weekly.data.byPlatform.iOS.newInstalls[22]` | 726 |  |
| W8 | weekly Android new installs week of 2026-10-05 | `weekly.data.byPlatform.Android.newInstalls[22]` | 670 |  |

**Value and retention** (14)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| R1 | cohort 2026-09-07 size | `retention.data.cohorts[2026-09-07].cohort` | 1,963 |  |
| R2-d2 | cohort 2026-09-07 d2 (in the row of 1,963) | `retention.data.cohorts[2026-09-07].d2` | 1,963 … 20% |  |
| R2-d7 | cohort 2026-09-07 d7 (in the row of 1,963) | `retention.data.cohorts[2026-09-07].d7` | 1,963 … 19% |  |
| R2-d28 | cohort 2026-09-07 d28 (in the row of 1,963) | `retention.data.cohorts[2026-09-07].d28` | 1,963 … 15% |  |
| R2-cameBack2ndDay | cohort 2026-09-07 cameBack2ndDay (in the row of 1,963) | `retention.data.cohorts[2026-09-07].cameBack2ndDay` | 1,963 … 55% |  |
| R3 | cohort 2026-09-21 D2 as "x% of n" | `retention.data.cohorts[2026-09-21].d2` | 15% of 1,219 |  |
| R4 | cohort 2026-09-21 D7 as "x% of n" | `retention.data.cohorts[2026-09-21].d7` | 14% of 1,219 |  |
| R5 | low n tag (cohort 2026-05-11 came back 5 of 5) | `retention.data.cohorts[2026-05-11].cameBack2ndDay.lowN` | low n |  |
| R6 | build 1718 activation | `engagement.data.builds[1718].activation.share` | 60% of 5,657 |  |
| R7 | build 1718 came back on a 2nd day | `engagement.data.builds[1718].retention.secondDay.share` | 48% of 5,578 |  |
| R8 | build 1718 D7 | `engagement.data.builds[1718].retention.d7.share` | 18% of 4,447 |  |
| R9 | build 2027 activation | `engagement.data.builds[2027].activation.share` | 71% of 658 |  |
| R10 | label "stayed on this build" | design: per build retention label | stayed on this build |  |
| R11 | label "came back on a 2nd day" | design: retention label | came back on a 2nd day |  |

**Stability** (11)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| S1 | failure QARIAHV2-20 with its title | `failures.data.rows[0]` | QARIAHV2-20 … phone storage full (either order) |  |
| S2 | its primary issue #329 | `failures.data.rows[0].issues[0].number` | #329 |  |
| S3 | its fixed-in builds | `failures.data.rows[0].fixedIn` | 1901 … 1902, or 1922 |  |
| S4 | the untracked crash QARIAHV2-2S | `failures.data.rows[4]` | QARIAHV2-2S |  |
| S5 | the journey failure "never got in" | `failures.data.rows[5].what` | never got in |  |
| S6 | release 1718 sessions | `health.data.releases[1718].sessions` | 16,238 |  |
| S7 | release 1718 crash-free sessions | `health.data.releases[1718].crashFreeSessionShare` | 99.88% or 99.9% (not 100%) |  |
| S8 | release 2877 crash-free users (failing) | `health.data.releases[2877].crashFreeUserShare` | 95% (or 95.2%, 95.24%) | yes |
| S9 | Play ANR rate, 7 days | `card.data.anr.play.d7` | 2.19% (or 2.2%, 2%) | yes |
| S10 | Play ANR rate, 28 days | `card.data.anr.play.d28` | 1.71% (or 1.7%, 2%) | yes |
| S11 | App Store reports pending | `stores.data.ios.status` | pending | yes |

**v1 restore** (15)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| V1 | restore installs since 2026-08-12 | `restore.data.totals.total.installs` | 2,492 |  |
| V2-v1_restore_checked-i | v1_restore_checked installs | `restore.data.totals.total.events.v1_restore_checked.installs` | 1,036 |  |
| V2-v1_restore_checked-e | v1_restore_checked events | `restore.data.totals.total.events.v1_restore_checked.events` | 3,010 |  |
| V2-v1_restore_merged-i | v1_restore_merged installs | `restore.data.totals.total.events.v1_restore_merged.installs` | 108 |  |
| V2-v1_restore_merged-e | v1_restore_merged events | `restore.data.totals.total.events.v1_restore_merged.events` | 113 |  |
| V2-v1_restore_skipped-i | v1_restore_skipped installs | `restore.data.totals.total.events.v1_restore_skipped.installs` | 42 |  |
| V2-v1_restore_skipped-e | v1_restore_skipped events | `restore.data.totals.total.events.v1_restore_skipped.events` | 43 |  |
| V2-sign_in_started-i | sign_in_started installs | `restore.data.totals.total.events.sign_in_started.installs` | 2,447 |  |
| V2-sign_in_started-e | sign_in_started events | `restore.data.totals.total.events.sign_in_started.events` | 2,988 |  |
| V2-sign_in_succeeded-i | sign_in_succeeded installs | `restore.data.totals.total.events.sign_in_succeeded.installs` | 994 |  |
| V2-sign_in_succeeded-e | sign_in_succeeded events | `restore.data.totals.total.events.sign_in_succeeded.events` | 1,026 |  |
| V2-sign_in_failed-i | sign_in_failed installs | `restore.data.totals.total.events.sign_in_failed.installs` | 36 |  |
| V2-sign_in_failed-e | sign_in_failed events | `restore.data.totals.total.events.sign_in_failed.events` | 52 |  |
| V2-sign_in_abandoned-i | sign_in_abandoned installs | `restore.data.totals.total.events.sign_in_abandoned.installs` | 1,410 |  |
| V2-sign_in_abandoned-e | sign_in_abandoned events | `restore.data.totals.total.events.sign_in_abandoned.events` | 1,669 |  |

**v1** (6)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| B-d7-play | v1 backend d7 play events | `v1Backend.data.d7.playEvents` | 1,797 |  |
| B-d7-dev | v1 backend d7 estimated devices | `v1Backend.data.d7.estDevices` | 390 |  |
| B-d7-acc | v1 backend d7 accounts updated | `v1Backend.data.d7.accountsUpdated` | 23 |  |
| B-d30-play | v1 backend d30 play events | `v1Backend.data.d30.playEvents` | 8,549 |  |
| B-d30-dev | v1 backend d30 estimated devices | `v1Backend.data.d30.estDevices` | 1,677 |  |
| B-d30-acc | v1 backend d30 accounts updated | `v1Backend.data.d30.accountsUpdated` | 93 |  |

**About** (5)

| Id | What | Snapshot path | The page shows | Weak |
|---|---|---|---|---|
| A1 | rule "person" | `rules.person` | one PostHog person_id = one install (the app never calls identify()) |  |
| A2 | rule "suppression" (start) | `rules.suppression` | a count of installs, users or devices fr… |  |
| A3 | card source | `sections.card.source` | scripts/daily-card.mjs --json --sections=triage --no-owner |  |
| A4 | stores status partial | `sections.stores.status` | partial | yes |
| A5 | active definition (start) | `active.data.definition` | distinct installs with any event on the LA day (da… |  |

## Appendix B — crafted bucket content (`$FX`, from `mkvariants.mjs`)

| Key or tree | Content | Used by |
|---|---|---|
| `full/snapshots/latest.json` | the fixture, byte for byte | T-API-01, T-PAGE |
| `full/snapshots/daily/2026-06-10.json` … `2026-10-18.json` | 131 files; plain copies with `date` and `dataThrough` moved, except the variants below | T-API-06, T-LAY-05 |
| `daily/2026-10-18.json` | the fixture, byte for byte | T-API-02 |
| `daily/2026-10-17.json` | "picker": people total 6111, last Active DAU 701 | T-API-02, T-LAY-05 |
| `daily/2026-10-16.json` | "status-null": active `partial`, weekly `pending`, retention `not_configured`, funnel `error`; `data: null` in the three non-ok sections; TEST-NOTE-* notes, TEST-ERROR-TEXT | T-DISP-08, T-LAY-06, T-ROB-01 |
| `daily/2026-10-15.json` | "status-data": the same statuses, with all numbers still in `data` | T-DISP-08, T-ROB-01 |
| `daily/2026-10-14.json` | "missing": no `weekly`, no `focus` | T-ROB-02 |
| `daily/2026-10-13.json` | "version2": `schemaVersion: 2` | T-API-10, T-ROB-04 |
| `daily/2026-10-12.json` | "noversion": no `schemaVersion` | T-API-10 |
| `daily/2026-10-11.json` | "badjson": not JSON | T-API-11, T-ROB-04 |
| `daily/2026-10-10.json` | "geo": `weekly.data.byCountry`, `sections.geo` (countries, cities), `card.data.people.byCountry`, `content.data.last30d.countries`, a TEST-GEO definition | T-API-12, T-DISP-10 |
| `daily/2026-10-09.json` | "xss": markup in a stores note, a reciter label, the Active definition, `rules.lab`, a failure title, a crash title | T-ROB-05 |
| `daily/2026-10-08.json` | "strversion": `schemaVersion: "1"` | T-API-10 (INFO) |
| `daily/2026-10-07.json` | "den0": the newest cohort D2 is `{num: 0, den: 0, value: null}` | T-DISP-05, T-ROB-06 |
| noise keys | `daily/README.txt`, `daily/2026-10-18.json.bak`, `daily/sub/2026-01-01.json`, `daily-old/2026-10-19.json` | T-API-06 |
| `full/checks/2026-09-30.json` … `2026-10-17.json` | 18 checks in the `check.mjs` shape; all valid and matching except 2026-10-12 (`match: false`); streak 5 | T-API-07, T-PAGE-18 |
| `empty/` | `snapshots/latest.json` only | T-API-08, T-ROB-03 |
| `none/` | nothing | T-API-14, T-ROB-04 |

## Case count

| Area | Cases |
|---|---|
| T-ACC | 16 |
| T-IND | 6 |
| T-API | 16 |
| T-PAGE | 19 |
| T-DISP | 13 |
| T-LAY | 7 |
| T-ROB | 8 |
| T-SEC | 10 |
| T-GATE | 8 |
| T-LIVE | 8 |
| **Total** | **111** |

---

## 12. Expectation changes from the decisions (2026-10-18)

The design section "Decisions from the test-plan review (2026-10-18)" answers G1–G34. These cases changed. Run 1
uses the new expectation; the decisions on G9–G13 and G20 are tested strictly (a mismatch is a defect).

| Case | Before | After (decision) |
|---|---|---|
| T-ACC-01, 02, 03 | Compare with whatever an unknown path answers | Every unknown `/api/` path answers 404 `{"error":"not found"}`, `application/json`, `private, no-store` (G1, G2) |
| T-ACC-11 | Redirect to `/reciters` (no catch-all on the base) | A catch-all route sends an unknown path to `/reciters` after `/api/me` answers (G3) |
| T-API-05 | INFO | Strict: a bad, impossible, empty or repeated `date` answers 400 (G17) |
| T-API-09 | INFO | Strict: `days` 1 to 60, default 14, the newest N files, newest first; any other value answers 400 (G15) |
| T-API-11 | 5xx with a fixed text | 502 "unsupported snapshot version" (G16) |
| T-API-13 | 502 with a fixed text | 502 "engagement data unavailable" (G16) |
| T-API-14 | INFO | Strict: a missing `latest.json` answers 502 "unsupported snapshot version" (G16) |
| T-API-16 | INFO | Strict: every unserved method answers the catch-all 404 (G24) |
| T-ACC-05 | `/api/me` cache header not tested | `/api/me` has `private, no-store` (G25) |
| T-PAGE-02 | asOf in PT or UTC | asOf and generatedAt as "… UTC" text (G12) |
| T-PAGE-07 | Percentages allowed | No computed ratio; every extra funnel row in the file shows (G19, G33) |
| T-PAGE-08 | Window and "other" row recorded | Opens on 30 days; "other (not in catalog)" after the ranked rows, outside the 50; surah names from `shared/surahs.ts` (G20) |
| T-PAGE-09, 12, 14, 15, T-DISP-13 | Precision recorded | `{num, den}` rates: whole percent with n. Crash-free and Play ANR: 2 decimals (G7, G8) |
| T-DISP-05, 07 | Reason recorded | The reason that the section or field states (immature, under Play's threshold, not published, not measured) (G9) |
| T-PAGE-15, T-ROB-02 | Recorded | `{available:false}`, `{none:true}`, `notMeasurable`, nested `pending` show their state as text; a missing section shows "not in this file" (G10, G21) |
| T-DISP-08 | Error text recorded | An `error` section shows its error text and its notes (G11) |
| T-DISP-11 | Separators | No separator in identifiers (G13) |
| T-PAGE-18 | Streak rule | The `check.mjs --streak` rule; run time = `ms` (G14, G29) |
| T-LAY-01 | Expected to fail on the Layout | Below `md`: one column, a nav row that scrolls inside itself, a 16 px gutter (G4) |
| T-LAY-05 | Picker recorded | "Latest" names the date of `latest.json` (G34) |
| T-SEC-03 | Test dev dependencies allowed | No new dependency; render tests use `react-dom/server` (G27) |
| T-LIVE-02 | Read the secret names | The lead supplied the production secret names (2026-10-19); no Cloudflare API call |

## 13. Results (run 1)

**Run:** 2026-10-19, against `qariah/engagement-page` at `5a2c37e` (base `qariah/engagement-base` at `8b7205a`), in
scratch copies made with `git archive`. Local only: `wrangler pages dev` on port 8798 with the dev-auth bypass,
local R2 (Miniflare) seeded with the fixture and the crafted files, two fake users. Browser checks: Playwright
with the installed Chrome, and the built-in browser pane (reset to desktop at the end). Nothing was deployed, no
production secret was read, the real bucket was not touched, and no code or commit changed in any worktree.
**Evidence:** `~/claude/.scratch/signals-phase2-testplan/evidence/run1/` (below: `run1/`).

### 13.1 Totals

| Area | Cases | Pass | Fail | Blocked | Post-deploy | Owner |
|---|---|---|---|---|---|---|
| T-ACC | 16 | 16 | 0 | 0 | 0 | 0 |
| T-IND | 6 | 6 | 0 | 0 | 0 | 0 |
| T-API | 16 | 14 | 2 | 0 | 0 | 0 |
| T-PAGE | 19 | 14 | 5 | 0 | 0 | 0 |
| T-DISP | 13 | 12 | 1 | 0 | 0 | 0 |
| T-LAY | 7 | 6 | 1 | 0 | 0 | 0 |
| T-ROB | 8 | 7 | 1 | 0 | 0 | 0 |
| T-SEC | 10 | 10 | 0 | 0 | 0 | 0 |
| T-GATE | 8 | 7 | 0 | 1 | 0 | 0 |
| T-LIVE | 8 | 2 | 0 | 0 | 2 | 4 |
| **Total** | **111** | **94** | **10** | **1** | **2** | **4** |

The 10 failed cases come from 10 distinct defects (D1–D10, section 13.3). Section 13.4 lists 9 low findings that
fail no case.

### 13.2 Case results

| Id | Result | Evidence (`run1/`) | Detail |
|---|---|---|---|
| T-ACC-01 | PASS | `acc-01.txt`, `probe-O/`, `probe-V/` | 4 unknown paths: 404, one body hash, `application/json`, `private, no-store`, for both users |
| T-ACC-02 | PASS | `acc-02.txt` | 31 of 31 non-viewer rows equal `unk` (bad date, version 2, bad JSON, `days=abc` included) |
| T-ACC-03 | PASS | `acc-03.txt` | Header sets equal; both `private, no-store` |
| T-ACC-04 | PASS | `probe-V/summary.tsv` | 200 JSON on all three endpoints |
| T-ACC-05 | PASS | `acc-05.txt` | Viewer `engagement: true`; non-viewer has no field; both `private, no-store` |
| T-ACC-06 | PASS | `probe-Vcase/`, `probe-Vsubstr/` | Case and spaces match; substring, domain and suffix entries do not |
| T-ACC-07 | PASS | `probe-Vunset/`, `probe-Vblank/`, `probe-Vcommas/` | Unset, empty and comma-only list: nobody |
| T-ACC-08 | PASS | `probe-O/forged-*` | Forged headers, unsigned JWT and cookie change nothing |
| T-ACC-09 | PASS | `acc-09.txt`, `acc-09-access-diff.txt` | Only the base `access.ts` reads a token header; its diff is comments only |
| T-ACC-10 | PASS | `nav-V/`, `nav-O/` | Link for the viewer only; no "Engagement" word for the non-viewer |
| T-ACC-11 | PASS | `nav-O/nav.json` | Fresh load, pushState and unknown path all end on `/reciters` |
| T-ACC-12 | PASS | `nav-V/nav.json` | Deep link stays on `/engagement` and renders 2026-10-18 |
| T-ACC-13 | PASS | `chunks-report.json`, `nav-O/nav.json` | One lazy chunk; not in the entry; never requested by the non-viewer |
| T-ACC-14 | PASS | `nav-V/nav.json` | Chunk request at 1,397 ms, after `/api/me` ended at 1,395 ms |
| T-ACC-15 | PASS | `acc-15.txt` | 58 of 58 engagement rows `private, no-store` |
| T-ACC-16 | PASS | `probe-JWT/`, `acc-16-page.html` | Bypass off: 43 of 43 API requests 401 `unauthenticated`; page 403 |
| T-IND-01 | PASS | `indep.json` | 19 of 19 `isViewer` cases |
| T-IND-02 | PASS | `indep.json` | 23 of 23: one 404 body, no bucket call, forged header ignored |
| T-IND-03 | PASS | `indep.json` | `/api/me` field rules |
| T-IND-04 | PASS | `indep.json` | Viewer API, 7 bad dates, version 502, bucket error 502 without leaks, missing binding |
| T-IND-05 | PASS | `indep.json` | Dates follow the cursor (page size 50), 120 newest, noise keys skipped; checks newest 14 |
| T-IND-06 | PASS | `ind-06.txt` | No write call; no test touched `put`/`delete` |
| T-API-01 | PASS | `api-01.txt` | Byte-identical to `latest.json` |
| T-API-02 | PASS | `api-02.txt` | 2026-10-18 equals its file; 2026-10-17 gives people 6111 |
| T-API-03 | PASS | `probe-V/summary.tsv` | Absent and future dates 404 |
| T-API-04 | PASS | `probe-V/summary.tsv` | 7 of 7 bad dates 400 |
| T-API-05 | **FAIL** | `probe-V/eng-twice.body`, `indep.txt` | D4: `?date=2026-10-17&date=2026-10-18` answers 200 (the 10-17 file); impossible and empty dates pass (400) |
| T-API-06 | PASS | `api-06.txt` | 120 dates, 2026-10-18 to 2026-06-21, only key `dates` |
| T-API-07 | PASS | `api-07.txt` | 14 checks, newest first, unchanged |
| T-API-08 | PASS | `probe-Vempty/` | `{"dates":[]}`, `{"checks":[]}`, latest 200 |
| T-API-09 | PASS | `probe-V/checks-*` | Default 14; `days=3` gives 3; 0, −3, `abc`, 100000 answer 400 |
| T-API-10 | PASS | `probe-V/eng-v2.body` | Version 2, missing and `"1"`: 502 "unsupported snapshot version" |
| T-API-11 | PASS | `probe-V/eng-badjson.body` | 502 "unsupported snapshot version", no leak |
| T-API-12 | PASS | `api-12.txt` | The geo file passes through unchanged |
| T-API-13 | PASS | `api-13.txt`, `probe-Vnobind/` | No binding: 502 "engagement data unavailable"; no bucket name, key or stack |
| T-API-14 | **FAIL** | `probe-Vnone/` | D3: missing `latest.json` answers 404 `{"error":"not found"}`; decision G16 says 502 "unsupported snapshot version" |
| T-API-15 | PASS | `api-15.txt` | `SIGNALS_R2` reaches only the get/list helpers |
| T-API-16 | PASS | `probe-O/`, `probe-V/` | POST, PUT, DELETE, HEAD: the catch-all 404 for both users |
| T-PAGE-01 | PASS | `tabs-desktop/tabs.json` | The 7 spec tabs in order |
| T-PAGE-02 | PASS | `tabs-desktop/text-00-overview.txt` | 2026-10-18, 2026-10-17, "2026-10-18 18:00 UTC", picker, 2 partial chips |
| T-PAGE-03 | PASS | `page-check-merged.json` | O1–O5; builds without separators |
| T-PAGE-04 | PASS | `page-check-merged.json` | 692 / 3,167 / 8,057; iOS 398 / 1,748 / 4,529; Android 294 / 1,419 / 3,527 |
| T-PAGE-05 | PASS | `interact/`, browser | 1,396 and 1,067 (partial week marked); Apple 726, Samsung 300; no country chip |
| T-PAGE-06 | PASS | `page-check-merged.json` | 30-day events and installs; 2,786 / 424 on 2026-10-17 |
| T-PAGE-07 | PASS | `interact/02-*`, browser | Every install: all O13 values; aged 30+: 6,561 / 2,668 / 3,893; iOS 6,739 installs; 6 extra rows; no percentage |
| T-PAGE-08 | PASS | `interact/05-*`…`13-*` | Top 3, rank 10/11, rank 50, "other" after rank 50 without a rank; surah names; pages; not instrumented; since 3.2.0 3,867 |
| T-PAGE-09 | **FAIL** | `tabs-desktop/text-00-overview.txt` | D8: "ANR share, last 7 days 1.26% of 1,031" — a `{num, den}` rate; G7 wants "1% of 1,031". Play rates 1.49% / 2.63% / 1.71% pass |
| T-PAGE-10 | **FAIL** | `tabs-desktop/text-01-who-uses-qariah.txt` | D6: v1 "— not measured" where the file states pending (iOS) and "under its threshold" (Android). All counts pass |
| T-PAGE-11 | PASS | `tabs-desktop/text-02-*` | Cohorts, immature, small cell, `<5` cohort |
| T-PAGE-12 | **FAIL** | `interact/22-value-all-builds.txt` | D9: "Past the splash 98.1% of 5,778" (and "100.0% of 6") — a `{num, den}` rate with a decimal. All other per-build values pass |
| T-PAGE-13 | PASS | `tabs-desktop/text-03-stability.txt` | 6 rows, issues, fix states |
| T-PAGE-14 | PASS | same | 99.88% / 99.83%; 2877 FAIL 98.95% / 95.24%; bars 99.5% / 99.0% |
| T-PAGE-15 | **FAIL** | same | D10: "iOS killed (watchdog) 0.00% of 441" — G7 wants "0% of 441". Play 0.99% / 2.19% / 1.71%, "Play users that day: 200", App Store state pass |
| T-PAGE-16 | PASS | `tabs-desktop/text-04-v1-restore.txt` | All totals; skip counter 0 |
| T-PAGE-17 | **FAIL** | `tabs-desktop/text-05-v1.txt` | D7: every null Play day shows "— no row"; the file defines "under the threshold" (to 2026-10-15) and "not published yet" (2026-10-16, 10-17). Backend counts pass |
| T-PAGE-18 | PASS | `tabs-desktop/text-06-about.txt` | Rules, 15 sections, run time from `ms`, streak 5 through 2026-10-17 |
| T-PAGE-19 | PASS | `page-check-merged.json` | 99 of 99 after the clicked views (O9/O10 in the browser); normalizations in 13.4 |
| T-DISP-01 | PASS | tab texts | "<5" as text |
| T-DISP-02 | PASS | `disp-02-active-gap-tooltip.png` | iOS: 5 segments, 38 gap markers (38 `"<5"` days); Android 8; hover "iOS <5" on 22 Jun |
| T-DISP-03 | PASS | browser | "60% of 2,610" on screen (CSS margin) |
| T-DISP-04 | PASS | `tabs-desktop/text-02-*` | low n on 5, 26, 7; none on 1,963 |
| T-DISP-05 | PASS | `pick-2026-10-07/` | immature, small cell, no data (den 0) told apart |
| T-DISP-06 | PASS | `interact/09-*`, `22-*` | Never 0 (see L3) |
| T-DISP-07 | **FAIL** | as T-PAGE-10, 17 | D6, D7 (wrong reason for a null) |
| T-DISP-08 | PASS | `pick-2026-10-16/`, `pick-2026-10-15/` | Status, notes, TEST-ERROR-TEXT; no hidden number leaks |
| T-DISP-09 | PASS | `disp-09-bundle.txt`, browser | 7 info buttons show the file's definitions; 0 phrases in `dist/` |
| T-DISP-10 | PASS | `disp-10.txt` | No geography on screen or in the chunk |
| T-DISP-11 | PASS | `page-check.json` | Separators on counts; none on ids |
| T-DISP-12 | PASS | `disp-12.txt` | Identical texts in LA, UTC+14, UTC−11, Tokyo |
| T-DISP-13 | PASS | tab texts | Crash-free never 100% below 1; ANR not 0% |
| T-LAY-01 | PASS | `tabs-375/`, `lay-01-phone-overview.jpg` | No scroll on 7 tabs; 16 px gutters; nav scrolls inside itself, active item in view |
| T-LAY-02 | PASS | browser | 375 px with a chip note, "show all" and every table open |
| T-LAY-03 | PASS | `tabs-desktop/`, `tabs-1920/` | No scroll at 1280 and 1920 |
| T-LAY-04 | PASS | browser | Arrow keys move and select; one tab stop |
| T-LAY-05 | **FAIL** | `g34-skew/header.json` | D5: `latest.json` 2026-10-18, newest daily 2026-10-16 → picker "Latest (2026-10-16)" under "Snapshot 2026-10-18". Picking 2026-10-17 works (6,111, DAU 701) |
| T-LAY-06 | PASS | browser | Fixture 2 chips; variant 6 chips, each with its notes |
| T-LAY-07 | PASS | `lay-07.txt` | `lazy(` route; dynamic import only |
| T-ROB-01 | PASS | `pick-2026-10-16/`, `pick-2026-10-15/` | All tabs render |
| T-ROB-02 | **FAIL** | `pick-2026-10-14/`, `pick-2026-10-05/`, `miss-*` | D1 (crash), D2 (wording) |
| T-ROB-03 | PASS | `rob-03/` | Empty dates: renders latest (see D5 for the label) |
| T-ROB-04 | PASS | `rob-04c/`, `rob-04d/`, browser | Version, bad JSON, no binding, no latest, server down: each a fixed message |
| T-ROB-05 | PASS | `rob-05/xss.json` | No script ran; markup shown as text |
| T-ROB-06 | PASS | `pick-2026-10-07/` | "— no data", no NaN |
| T-ROB-07 | PASS | tab runs | No page error on the normal path |
| T-ROB-08 | PASS | `rob-08-*`, `rob-08c/` | `/api/me` failure, `"true"`, `1`: no link, no chunk; forged `true`: error state, no data |
| T-SEC-01 | PASS | `sec-01.txt` | No bucket, binding, list, address or key path in `dist/` |
| T-SEC-02 | PASS | `sec-02.txt` | No fixture data; no source maps |
| T-SEC-03 | PASS | `sec-03.txt` | No change to package files, lockfile, `index.html` or `wrangler.toml` |
| T-SEC-04 | PASS | `sec-04-new.txt` | Only new host: the GitHub issue link (not fetched) |
| T-SEC-05 | PASS | `nav-*/nav.json` | Only the base's font host |
| T-SEC-06 | PASS | `sec-06.txt` | No raw HTML insertion |
| T-SEC-07 | PASS | `sec-07.txt` | Entry chunk names no page content |
| T-SEC-08 | PASS | `sec-08.txt` | Only `example.com` test domains |
| T-SEC-09 | PASS | probe bodies | No stack, error class or bucket name |
| T-SEC-10 | PASS | `sec-10.txt` | A list entry never appears in the log |
| T-GATE-01 | PASS | `gate-01.txt` | Lint exit 0 |
| T-GATE-02 | PASS | `gate-02.txt` | Typecheck exit 0 |
| T-GATE-03 | PASS | `gate-03.json` | 315 of 315 |
| T-GATE-04 | PASS | `gate-04.txt` | All 180 base tests pass |
| T-GATE-05 | PASS | `gate-05.txt` | Build exit 0; `EngagementPage-*.js` 96 kB |
| T-GATE-06 | PASS | `gate-06.txt` | Access 44, data 11, snapshot 18, charts 13, App 10, tabs 39 (each tab named); no missing-section variant (why D1 escaped) |
| T-GATE-07 | BLOCKED | — | No PR for `qariah/engagement-page` yet, and console PR #16 (CI) is open. T-GATE-01..05 ran locally instead |
| T-GATE-08 | PASS | `gate-08.txt` | 315 of 315 in UTC−11 and UTC+14 |
| T-LIVE-01 | PASS | `live-01/`, `live-01-tabs/` | `npm run dev:full` serves the fixture through port 5173 |
| T-LIVE-02 | PASS | lead message, 2026-10-19 | `ENGAGEMENT_VIEWERS` is a production secret (set 2026-10-18, three addresses); not read by the agent |
| T-LIVE-03 | POST-DEPLOY | — | Run after the merge and deploy |
| T-LIVE-04 | POST-DEPLOY | — | Run after the deploy (agent, read-only `curl`) |
| T-LIVE-05 | OWNER | — | Steps in 13.5 |
| T-LIVE-06 | OWNER | — | Steps in 13.5 |
| T-LIVE-07 | OWNER | — | Steps in 13.5 (needs a second account) |
| T-LIVE-08 | OWNER | — | Steps in 13.5 (the day after T-LIVE-05) |

### 13.3 Defects

| # | Sev. | Cases | What the run saw | Expected | Likely cause |
|---|---|---|---|---|---|
| D1 | High | T-ROB-02 | A file without one section crashes the page: `TypeError: Cannot read properties of undefined (reading 'data')`. Tested: `card` and `focus` (Overview, at first render), `retention` (Value), `health` (Stability), `restore` (v1 restore), `v1Backend` (v1). Only `weekly` is handled. The chunk boundary then says "A new version of the console may be live"; "Reload" keeps `?date=` (and `?tab=`), so the crash repeats, and the header with the picker is gone. | The card shows "not in this file"; the other cards and tabs work (G21) | Unguarded `snap.sections.<name>.data`: `OverviewTab.tsx:91` (`card.data`), `:436` (funnel), `:532` (focus); `ValueTab.tsx:52`, `:168`, `:170`; `StabilityTab.tsx:64`, `:151`; `RestoreTab.tsx:25`, `:159`; `V1Tab.tsx:33`; `PlatformsCard.tsx:30`. The only boundary is `ChunkErrorBoundary` around the whole page (`App.tsx:42`). The test variants never delete a section (`__fixtures__/variants.ts`). |
| D2 | Medium | T-ROB-02 | A missing `weekly` shows the chip "weekly · error" and "The snapshot has no section 'weekly'". The strip says "The focus section has no data." | "not in this file", with no invented `error` status (G21) | `EngagementView.tsx:151` (`?? 'error'`), `EngagementView.tsx:185/196`, the missing-section text at `ui.tsx:42` |
| D3 | Medium | T-API-14 | No `latest.json`: 404 `{"error":"not found"}`. The page says "The latest snapshot is not available (404 not found)." | 502 "unsupported snapshot version" (G16) | `functions/_lib/engagement.ts:186`: `if (!obj) return notFoundResponse();` serves latest and dated keys alike |
| D4 | Low | T-API-05 | `?date=2026-10-17&date=2026-10-18` and `?date=2026-10-18&date=bad`: 200 with the first date's file | 400 (G17: a repeated `date`) | `functions/api/engagement.ts:12`: `searchParams.get('date')` takes the first value; no `getAll('date').length > 1` check |
| D5 | Medium | T-LAY-05 | `latest.json` is 2026-10-18 and the newest daily file is 2026-10-16: the picker says "Latest (2026-10-16)" under "Snapshot 2026-10-18". With no daily file: plain "Latest". | "Latest" names the date of `latest.json` (G34) | `EngagementView.tsx:105`: `Latest${list[0] ? ...}` uses the newest daily date |
| D6 | Medium | T-PAGE-10, T-DISP-07 | Who and v1 tabs: "V1 devices a day (App Store) — not measured" (the file: iOS part pending) and "V1 users a day (Play) — not measured" (the file: "under its threshold … not 0") | The stated reason (G9); a nested pending as text (G10) | `cards/PlatformsCard.tsx:23`: `<Num v={value} />` uses the default `NOT_MEASURED`; the `note` shows only below |
| D7 | Medium | T-PAGE-17, T-DISP-07 | Play table: "— no row" for v1 on every day and for v2 on 2026-10-16/17 | "under Play's threshold" on or before `publishedThrough` (2026-10-15); "not published (yet)" after (G9; `stores.definitions.android`) | `tabs/V1Tab.tsx:158`, `:161` (`nullReason="no row"`), `:138` (chart `nullText="no row"`) |
| D8 | Low | T-PAGE-09 | Focus: "ANR share, last 7 days 1.26% of 1,031" | "1% of 1,031" (G7: a `{num, den}` rate is a whole percent) | `tabs/OverviewTab.tsx:606`: `digits={2}` |
| D9 | Low | T-PAGE-12 | "Past the splash 98.1% of 5,778", "100.0% of 6" | "98% of 5,778" (G7) | `tabs/ValueTab.tsx:203`: `digits={1}` |
| D10 | Low | T-PAGE-15 | "iOS killed (watchdog) 0.00% of 441" | "0% of 441" (G7) | `tabs/StabilityTab.tsx:302`: `digits={2}` |

### 13.4 Low findings (no case fails) and normalizations

- **L1 (G7):** the retention chart read-out shows a `{num, den}` share with 1 decimal and no n (`ValueTab.tsx:98`,
  `format={{ percent: true, digits: 1 }}`). The A/B-arms table of a future `abArms` focus would show `anrShare`
  with 1 decimal (`OverviewTab.tsx:745`); the fixture has no such measure.
- **L2 (G9):** the retention chart read-out says "immature" for every null, also for `den` 0 ("no data")
  (`ValueTab.tsx:37`, `rateValue` returns null; `nullText="immature"` at `:101`). The table is right.
- **L3:** a build that does not send a core event shows "not instrumented in this build events" (the tag plus the
  word "events") in the per-build table (`ValueTab.tsx:235`).
- **L4:** the text of a rate has no space: "60%of 2,610", "#329open" (the space is a CSS margin,
  `lib/charts/Num.tsx:61`). The screen is right; copied text and a screen reader get "60%of".
- **L5 (G20):** the reciters button reads "Show all 51" and the riwayah button "Show all 13": the count includes the
  "other (not in catalog)" row, which the decision keeps outside the 50.
- **L6 (G9):** `card.anr.sentry: null` (no key) shows "— not measured"; the card definitions call it "unavailable"
  (no key).
- **L7:** in a crash, `ChunkErrorBoundary` blames a new deploy ("A new version of the console may be live") for a
  data error (part of D1).
- **L8:** the focus chart still offers the "Play users" chip when that measure is in `error` (no line to draw).
- **L9:** the per-build table puts the raw key under each row label ("installed", "pastLoading"); readable, but it
  repeats the label in code form.

Normalizations for T-PAGE-19 (`page-merged/`): "%of " read as "% of " (L4); "#329open" read as "#329 open"; one
case-insensitive copy for the label "Came back on a 2nd day"; the clicked views (funnel cohort, content lists,
splits, tables, definitions) merged into their tab text.

### 13.5 Owner steps (post-deploy)

Run these after the Phase 2 PR merges and the deploy finishes. The agent can do T-LIVE-03 and T-LIVE-04 alone.

1. **T-LIVE-05 (desktop).** Sign in at `<main host>`. Open `/api/engagement` in the same browser, then
   `/engagement`. Tell the agent to read both pages through the Chrome extension (read only). The agent compares the
   page with that day's file (`expected.mjs` + `check-text.mjs`) and reads the response headers of
   `/api/engagement` (`private, no-store`, no cache hit).
2. **T-LIVE-06 (phone).** Open `/engagement` on a phone. Swipe left on each of the 7 tabs. The page must not move
   sideways (a table may scroll inside its card).
3. **T-LIVE-07 (second account).** Sign in with `<second account>` (Access lets it in; it is not in
   `ENGAGEMENT_VIEWERS`). Check: no "Engagement" in the nav; `/engagement` opens `/reciters`; `/api/engagement`,
   `/api/engagement/dates`, `/api/engagement/checks` and `/api/nope-7f3a` each show `{"error":"not found"}`;
   `/api/me` shows only `email`.
4. **T-LIVE-08 (next day).** After the next snapshot run, reload `/engagement`. The header date moves forward by
   one day, and the picker lists the previous day.

## 14. Results (run 2)

**Run:** 2026-10-19, against `qariah/engagement-page` at `935e723` (fixes `b3a533b` server, `0a5d420` page), in
scratch copies made with `git archive`. Same rules as run 1: local only (port 8798, dev-auth bypass, Miniflare R2,
two fake users), no deploy, no secret, no real bucket, no code edit or commit. The built-in browser was reset to
desktop at the end. **Evidence:** `~/claude/.scratch/signals-phase2-testplan/evidence/run2/` (below: `run2/`).
New tool: `tools/mkrun2.mjs` (the adversarial files A1–A7, daily keys 2026-09-23 to 2026-09-29).

### 14.1 Reruns of the 10 failed cases

| Case | Defect | Result | Evidence (`run2/`) | What the run saw |
|---|---|---|---|---|
| T-ROB-02 | D1, D2 | PASS | `miss-2026-*` | 7 files (no focus+weekly, weekly, v1Backend, card, retention, restore, health): 7 tabs render each time, no page error; cards and strip say "Not in this file"; chips "weekly · not in this file" (no invented `error`) |
| T-API-14 | D3 | PASS | `probe-Vnone/` | No `latest.json`: 502 `{"error":"unsupported snapshot version"}` |
| T-API-05 | D4 | PASS | `probe-V/eng-twice.body`, `api-05-twice-bad.body` | Both repeated forms 400; impossible and empty dates 400 |
| T-LAY-05 | D5 | PASS (see N1) | `g34-skew/`, `g34-empty.json` | Skew: "Latest (2026-10-18)"; no daily file: "Latest (2026-10-18)" |
| T-PAGE-10 | D6 | PASS | `tabs-desktop/text-01-*` | "— pending" (iOS v1), "— under Play's threshold" (Android v1) |
| T-DISP-07 | D6, D7 | PASS | `tabs-desktop/text-05-v1.txt` | Play: "— not published yet" on 2026-10-16/17, "— under Play's threshold" to 2026-10-15 |
| T-PAGE-17 | D7 | PASS | same | As T-DISP-07; backend counts unchanged |
| T-PAGE-09 | D8 | PASS | `tabs-desktop/text-00-*` | "ANR share, last 7 days 1% of 1,031" |
| T-PAGE-12 | D9 | PASS | `interact/22-*` | "Past the splash 98% of 5,778 · 98% of 4,086 · 99% of 721" |
| T-PAGE-15 | D10 | PASS | `tabs-desktop/text-03-*` | "iOS killed (watchdog) 0% of 441" |

Low findings of 13.4: L1 PASS (retention chart: whole percents), L2 PASS (read-out "Day 2 — no data" on the `den` 0
file), L3 PASS, L4 PASS (no "%of" in any tab text), L5 PASS ("Show all 50 and 'other'"), L6 PASS ("— unavailable
(no key)"), L8 PASS (no chip for a measure in `error`), L9 PASS. L7 was not in scope of the fix (the chunk
boundary text); the new card boundaries make it rare.

### 14.2 Regression

| Group | Result | Evidence (`run2/`) | Detail |
|---|---|---|---|
| T-ACC-01..16 | 16 PASS | `probe-*/`, `acc-*.txt`, `nav-*/` | Non-viewer: 31/31 rows equal the catch-all 404, headers equal; viewer 200; `/api/me` rule; case/space, substring, unset, empty, commas; forged headers; nav link, redirects, no chunk for the non-viewer, chunk after `/api/me` (1,394 ms after 1,390 ms); 58/58 `private, no-store`; bypass off: 43/43 401, page 403 |
| T-SEC-01..10 | 10 PASS | `sec-*.txt` | No bucket, binding, list, address, key path, fixture data or definition text in `dist/`; no source map; no package, lockfile, `index.html` or `wrangler.toml` change; only new host the GitHub issue link; no raw-HTML API anywhere in `src/` or `shared/`; entry chunk names no page content; diff addresses are `example.com` only; no leak in any error body or log |
| T-GATE-01..06 | 6 PASS | `gate-*.txt`, `gate-03.json`, `gate-06-*` | Lint 0, typecheck 0, 352/352 tests, all 180 base tests pass, build 0 (`EngagementPage-*.js` 99.8 kB). Fixture absent from `dist/`; the dev option is absent (the only `"drop"` is React's drag event) and inert: `?fixture=1&drop=card,focus` on the build still calls `/api/engagement` and drops nothing |
| T-LAY-01..04 | 4 PASS (see N8) | `tabs-375/`, `tabs-desktop/`, `tabs-1920/`, browser | 375 px: no scroll on 7 tabs, also with a chip note, "show all" and all tables open; 16/16 px gutters; 1280 and 1920 px: no scroll; arrow keys move and select tabs |
| T-PAGE sample | PASS | `page-check-merged.json` | 99/99 Appendix A values (O9/O10 in the browser), on every tab |
| Independent tests | PASS | `indep.json` | 92/92 (the 3 run-1 failures now pass) |

### 14.3 Adversarial files (run 2)

| File | Content | Result |
|---|---|---|
| A1 2026-09-29 | Every section `status: ok`, `data: null` | No crash, but the cards are blank and the status row says "Every section of this snapshot is ok." → **N2** |
| A2 2026-09-28 | Unknown statuses `degraded`, `TEST-WEIRD-STATUS`, `""`; nested `mystery` | Chips show the strings; the `degraded` card still shows its numbers; `""` gives the chip "focus ·" → **N3** |
| A3 2026-09-27 | An extra section `mystery`, extra fields | PASS: none of them shows on any tab |
| A4 2026-09-26 | Rates with missing or string fields; `value` 1.5 and −0.01; string counts; null crash-free share | No crash; the failed per-build card shows "Builds: activation and retention could not show the data of this snapshot. The other parts of the page are not affected."; garbled rate text → **N4**; bare "—" for a null crash-free share → **N5** |
| A5 2026-09-25 | Wrong types in `ok` sections | No crash; 5 cards each show the visible boundary message; a `null` reciters list reads "not instrumented in this build" → **N6**; 3 weeks against 24 values truncates silently → **N7** |
| A6 2026-09-24 | 34.5 MB file (120,000 reciter rows ×2) | PASS: API 200 in 0.19 s; page renders in 0.9 s; "Show all 50" renders 50 rows; heap 68 MB |
| A7 2026-09-23 | Markup in labels, notes, rules, title, build, sha; 400-character unbroken strings; `javascript:` issue number | PASS: no script ran, nothing injected, markup shown as text; 375 px still has no scroll; the issue link stays under the GitHub issue base |

### 14.4 New defects (run 2)

| # | Sev. | What the run saw | Expected | Likely cause |
|---|---|---|---|---|
| N1 | Low | After a deep link to `?date=2026-10-16`, the picker reads plain "Latest" (the page never loads `latest.json`) | "Latest" names the date of `latest.json` (G34) | `EngagementPage.tsx:42` sets `latestDate` only when `date == null`; `EngagementView.tsx:106`, `:130` |
| N2 | Medium | A section with `status: ok` and `data: null` gives a card with a title and nothing else; the status row says every section is ok | The card says the section has no data, and the status row flags it (a silent blank hides a broken job) | `ui.tsx:200` and `:204` show the chip and notice only for a non-ok status; `:205` hides the content when `data` is null; `EngagementView.tsx:155` lists only status ≠ ok |
| N3 | Low | An unknown status (`degraded`) shows the card's numbers; an empty status gives the chip "focus ·" | Fail safe: treat an unknown status as an error (no numbers, "unknown status") | `lib/snapshot.ts:586` (`hidesNumbers` lists three statuses) |
| N4 | Low | `{value: 0.5}` → "50% of — not measured"; `{value: "0.2234", lowN: "false"}` → "— of 1,061 low n"; `{num, den}` without `value` → "— no data" | A malformed rate shows "—" with one reason, never a half rate | `lib/snapshot.ts:649–657` (`showRate` trusts field types: a string `"false"` is truthy) |
| N5 | Low | A null crash-free share shows a bare "—" | "—" with the reason (G9; the health definition: a null share passes) | `tabs/StabilityTab.tsx:206`, `:207` (`fmtShare(null)`) |
| N6 | Medium | A `null` content list shows "Reciters: not instrumented in this build" | Only `"notInstrumented"` gives that text; `null` is "— not measured" (Display rules 3, 4) | `cards/ContentCard.tsx:72` (any non-array counts as not instrumented) and `:107` |
| N7 | Low | `weekly.weeks` with 3 entries against 24 values: chart and table show 3 weeks, no warning | A length mismatch shows a visible message | `cards/InstallsListensCard.tsx:79`, `:118` (`weeks` drives the index) |
| N8 | Low | After a resize from desktop to phone width, the active nav item can sit outside the nav row (a fresh load is fine) | The active item stays in view (G4) | `components/Layout.tsx:74–75` (the effect runs only when `active` changes) |

A1, A2, A4, A5 and A7's issue number break the schema, so a snapshot that passed `check.mjs` cannot hold them; N2,
N3 and N6 still matter because they decide whether a broken job shows or hides. Info only: the issue link takes the
file's `number` without a check (`StabilityTab.tsx`), harmless because the base URL is fixed.

## 15. Results (run 3)

**Run:** 2026-10-19, against `qariah/engagement-page` at `89c0e18` (fixes `74c0321` N8, `040771a` N1–N7; no server
change since run 2). Same rules: local only (port 8798, dev-auth bypass, Miniflare R2, two fake users), the run-2
files from `tools/mkrun2.mjs`, no deploy, no secret, no real bucket, no code edit or commit. The built-in browser was
reset to desktop at the end. **Evidence:** `~/claude/.scratch/signals-phase2-testplan/evidence/run3/` (below: `run3/`).

### 15.1 Reruns of N1–N8

| Defect | Result | Evidence (`run3/`) | What the run saw |
|---|---|---|---|
| N1 | PASS | `n1-*.json` | Deep link `?date=2026-10-16` (skew bucket): "Latest (2026-10-18)" from one background `/api/engagement`; the page keeps the dated snapshot (`?date=2026-10-17` shows "Snapshot 2026-10-17" and 6,111); also right after a failed date (2026-10-13) |
| N2 | PASS | `adv-2026-09-29/` | 15 chips "· no data in the file"; each card: "This section has no data in the file, although its status says it has. The job that wrote the file may have failed." |
| N3 | PASS | `adv-2026-09-28/` | Chips "· unknown status" (also for the empty status); the card: "The page does not know this status, so it shows no numbers for the section. Status in the file: degraded"; no numbers (692 absent) |
| N4 | PASS | `adv-2026-09-26/` | Every malformed rate (missing fields, strings, 1.5, −0.01) and the string count show "— not readable"; no half rate |
| N5 | PASS | same | Null crash-free share: "— not measured" |
| N6 | PASS | `adv-2026-09-25/` | `null` reciters list: "Reciters: — not measured"; no "not instrumented" on the content card |
| N7 | PASS | same | "The data of this part does not fit together in the file (3 weeks against 24 values in total.newInstalls). The page draws nothing from it." The same visible message for `days`, `rows`, `journey`, `daily` and `d7` of the wrong type |
| N8 | PASS | browser | Load at desktop width, resize to 375 px: the active "Engagement" item is in the nav row (227–359 inside 16–359) |

Run-2 files A3 (extra section and fields), A6 (34.5 MB) and A7 (markup, long strings) still pass: no unknown text,
no script run or injected element, 375 px without scroll. The API passes all seven run-2 files through byte for
byte. No page error on any of them.

### 15.2 Regression

| Group | Result | Evidence (`run3/`) | Detail |
|---|---|---|---|
| T-GATE-01..06 | 6 PASS | `gate-*.txt`, `gate-03.json`, `gate-06-dist.txt` | Lint 0, typecheck 0, 383/383 tests, all 180 base tests pass, build 0 (`EngagementPage-*.js` 105.5 kB); no fixture, adversarial-fixture or dev-option text in `dist/` (both `"drop"` strings are React's drag event in the main chunk) |
| T-ACC sample | PASS | `acc-02.txt`, `acc-03.txt`, `acc-15.txt`, `nav-*/` | Non-viewer: 31/31 rows equal the catch-all 404, headers equal, no `engagement` field, no link, redirect to `/reciters`, no chunk and no API request; viewer: data, link, deep link, chunk after `/api/me`; 58/58 `private, no-store` |
| T-LAY-01..04 | 4 PASS | `tabs-375/`, `tabs-desktop/`, `tabs-1920/`, browser | No scroll at 375, 1280 and 1920 px on 7 tabs (also with a chip note, "show all" and all tables open); 16/16 px gutters; arrow keys move and select tabs |
| Appendix A | PASS | `page-check-merged.json` | 99/99 on every tab (O9/O10 in the browser); no "%of" normalization needed any more |
| Security spot check | PASS | `sec-spot.txt` | No bucket, binding, list, test address or key path in `dist/`; no raw-HTML API; no package change; only the base's font host |

### 15.3 New defects (run 3)

None. No High or Medium defect is open. The open items are the post-deploy and owner cases T-LIVE-03 to T-LIVE-08
(section 13.5) and T-GATE-07 (CI waits for console PR #16).


## 16. Owner results (2026-10-19)

| Case | Result | Detail |
|---|---|---|
| T-LIVE-05 | PASS | The owner signed in with the work address and saw the Engagement page in production. |
| T-LIVE-07 | PASS | The owner signed in with a second `@qariah.org` account that is not on the list: no Engagement link, no page. |

## 17. Run 4 — the owner review of 2026-10-19

**Source:** the section "Owner review, 2026-10-19" of `planning/signals-phase2-design.md` (branch
`qariah/signals-phase2-design`). **Code under test:** `qariah/engagement-feedback-1` at `b24c87e`. The cases in 17.1 were
written from the design text and the fixture before the author read the new code. Expected values come from
`tools/expected-fb1.mjs` (`run4/expected-fb1.json`), computed from the fixture without the page code.

### 17.0 Owner results recorded by the lead (2026-10-19)

| Case | Result | Source |
|---|---|---|
| T-LIVE-05 | PASS (owner) | The owner signed in with the work address and saw the page (design, "Owner review") |
| T-LIVE-07 | PASS (owner) | A second account that is not on the list saw nothing (lead message, 2026-10-19) |

### 17.1 New cases (written before the code was read)

The share rule (design point 1): a share is `a / b` of two counts in the same file, a whole percent with its n
("22% of 3,167"). No share when a side is "<5", null or not a number, or when `b` is 0: "—" with a reason. "low n"
when `b` is 5 to 29 (the file's rate rule). One helper holds the rule.

| Id | Proves | Procedure | Pass |
|---|---|---|---|
| T-FB-01 | The share helper follows point 1 | Call the helper (unit, in the scratch copy) with (692, 3167), (5, 20), (0, 50), ("<5", 100), (5, "<5"), (null, 10), (5, 0), ("12", 100), (-5, 100), (3, 2) | "22% of 3,167"; "25% of 20 · low n"; "0% of 50"; "—" with a reason for the next five; never NaN or Infinity; (-5, 100) and (3, 2) recorded |
| T-FB-02 | One helper holds the rule | `grep` the page code for a division outside the helper | No other place computes a share |
| T-FB-03 | Point 2: Active ratios on 2026-10-17 | Read the Active card with Total, iOS and Android | Total 22% of 3,167 / 9% of 8,057 / 39% of 8,057; iOS 23% of 1,748 / 9% of 4,529 / 39% of 4,529; Android 21% of 1,419 / 8% of 3,527 / 40% of 3,527 (DAU/WAU, DAU/MAU, WAU/MAU) |
| T-FB-04 | Point 2: the DAU/MAU series | Show the series; read the table or the read-out on sample days | 2026-10-14 total 10% of 8,009; 2026-09-18 total 13% of 6,194, iOS 13% of 3,584, Android 11% of 2,610; 2026-08-19 iOS 27% of 615; 2026-06-22 iOS "—" (small cell, a gap in the chart) |
| T-FB-05 | Point 3: the running total, with "at least" | Switch on "running total since launch"; read new installs | Every week shows "at least" (week 1 is "<5"); 2026-10-12: at least 11,939 (11,933 if "<5" counts 0; record which); 2026-08-03: at least 268 (262); the chart draws no point as an exact count without the mark |
| T-FB-06 | Point 3, semantics | Read which metrics get a running total | A running total of a distinct-installs metric (listeners, weekly active installs) is labelled as a sum of weekly counts, not as people since launch (else a defect) |
| T-FB-07 | Point 4: plain words | Read the Use card | The words "people" with the definition "distinct installs that did it at least once" (or the same meaning) are visible; the old label "Installs that sent it" is gone or explained |
| T-FB-08 | Point 4: event and people shares | Read the Use table | Heard properly 81% of 91,902 (people 95% of 4,872); finished 71% of 91,902 (people 63% of 4,872); pages read 32% of 80,333 (people 77% of 2,195); for 2026-10-17 if shown: 81% of 2,786 (94% of 424), 66% of 2,786 (55% of 424), 32% of 1,880 (80% of 151) |
| T-FB-09 | Point 5: funnel stage shares | Read the funnel in every view | Aged 30+ (n 6,561): installed 100%, opened 98%, past loading 97%, logged in 8%, MAU 41%, churned 59%, started 69%, really used 66%; every install (n 11,950): 100/99/97/8/67/33/67/63; iOS (n 6,739): 100/99/98/7/67/33/63/60 |
| T-FB-10 | Point 6: what "opened" and "read" mean | Read the Mushaf pages views of the content card | A visible line (not only behind the info icon) says read = 15 seconds or more on the page, and what "opened" means |
| T-FB-11 | Point 7: plain headers and a legend | Read the A/B tables on Stability; compare with `scripts/lib/ab-card.mjs` and the hotfix plan | The legend explains: crash-guard launch (the crash guard switched the device back to the blocking splash); splash stuck (`splash_stalled`: JS not ready within 12 s, the app then reveals; not a failed launch); never got past the splash (opened, no `splash_hidden`); previous runs (grouped by the arm of the process that died; a device can count under both arms; "in the splash" = before the reveal). Arms count enrolled devices only. No legend claim contradicts the source |
| T-FB-12 | Shares on bad files | Load the run-2 files with every new toggle on | A2 (unknown status) shows no shares; A4 (string count, negative DAU, malformed rates) gives "—" for every share that uses them; A5 (`days` null; 3 weeks against 24 values) shows the "does not fit together" message and no running total; the `den` 0 file and "<5" days give "—" with a reason; never NaN or Infinity |
| T-FB-13 | Layout with the new toggles | 375 px and desktop, every new toggle on, every tab | No horizontal scroll; 16 px gutters |

### 17.2 Results of the new cases (run 4)

**Run:** 2026-10-19, `qariah/engagement-feedback-1` at `b24c87e`, scratch copies (`git archive`), local only
(port 8798, dev-auth bypass, Miniflare R2, two fake users). No deploy, no secret, no real bucket, no code edit or
commit. Browser reset to desktop. **Evidence:** `~/claude/.scratch/signals-phase2-testplan/evidence/run4/`
(below: `run4/`). New tools: `tools/expected-fb1.mjs`, `tools/run4-interact.mjs`; extra bad file A8
(2026-09-22: malformed counts inside a weekly series, a Use count, a funnel step, the funnel cohort, an iOS MAU of 0
and a fractional Android WAU).

| Id | Result | Evidence (`run4/`) | What the run saw |
|---|---|---|---|
| T-FB-01 | PASS | `fb-01.txt`, `indep4/` | 15 of 15 cases: "22% of 3,167", "25% of 20 · low n", "0% of 50", "0% of 29 · low n", "17% of 30"; "<5" → "— small cell", null/absent → "— not measured", 0 base → "— no data", "12", −5, 6.5, NaN, Infinity → "— not readable". INFO: `share(10, 5)` = "200% of 5 · low n" (no pair on the page has a > b) |
| T-FB-02 | PASS | `fb-02.txt` | One helper (`shareOf`, `lib/snapshot.ts:743`) and one running-total helper (`runningTotal`); the only other division colours a heat cell |
| T-FB-03 | PASS | `fb/active-*.txt` | Total 22% of 3,167 · 9% of 8,057 · 39% of 8,057; iOS 23% of 1,748 · 9% of 4,529 · 39% of 4,529; Android 21% of 1,419 · 8% of 3,527 · 40% of 3,527; tile "DAU ÷ MAU 9% · iOS 9% · Android 8%" |
| T-FB-04 | PASS | `fb/active-daumau-table.txt` | 2026-10-17 9% of 8,057 / 9% of 4,529 / 8% of 3,527; 10-14 10% of 8,009 / 10% of 4,541 / 10% of 3,467; 09-18 13% of 6,194 / 13% of 3,584 / 11% of 2,610; 08-19 31% of 836 / 27% of 615 / 40% of 221; 07-20 iOS "— small cell"; low n shown ("32% of 22 · low n") |
| T-FB-05 | PASS | `fb/weekly-running*.txt` | "at least 11,939" (2026-10-12), "at least 10,872", "at least 268" (08-03), "at least 210" (06-22), "at least 1" (05-04): a "<5" week adds 1 and the page says so in a visible note; split by platform: iOS at least 6,732, Android at least 5,205 (hand sums agree) |
| T-FB-06 | PASS (see F2) | browser | In running mode "Listeners" and "Weekly active installs" are disabled, so no weekly distinct count is summed |
| T-FB-07 | PASS (see F3) | `fb/use.txt` | "People = distinct installs (one per device) that did this at least once in the period."; the column reads "People (installs)" |
| T-FB-08 | PASS | `fb/use.txt` | 30 days: 81% of 91,902 (people 95% of 4,872); 71% of 91,902 (63% of 4,872); 32% of 80,333 (77% of 2,195). 2026-10-17: 81% of 2,786 (94% of 424); 66% of 2,786 (55% of 424); 32% of 1,880 (80% of 151) |
| T-FB-09 | **FAIL** (F1, Low) | `fb/funnel-*.txt`, browser | Each share is of the first row, "Installed" (11,933), not of "Installs in this cohort" (11,950); the page says so. Every install: 100/99/97/8, MAU 68%, churned 33% (sum 101%); aged 30+: 100/98/97/8/41/59 (as expected, the bases differ by 3); iOS: Opened "100% of 6,729" (6,701) |
| T-FB-10 | PASS | `fb/content-*.txt` | Visible on every content view: "Mushaf pages: Opened = the page showed on screen (also when you swipe past it). Read = the page stayed on screen for 15 seconds or more." (agrees with `content.definitions`) |
| T-FB-11 | PASS | `fb/stability-all.txt` | Headers: ANR, crash-guard launch, splash stuck, never got past splash; "by the arm of the run that ended" with ended in an ANR, devices with a known previous run, previous runs reported, ANR before/after the first screen. Each legend line matches `ab-card.mjs` (fallback, `splash_stalled`, opened without `splash_hidden`, `prev_process_*`) and the hotfix plan (12 s budget; enrolment triggers; 3 foreground deaths in a row give one fallback launch, `QariahBootSplash.kt` `MAX_FOREGROUND_DEATHS = 3`); "one device can count under both arms" is stated |
| T-FB-12 | PASS | `fbbad-*` | A1 (`ok` + data null): no share, "no data in the file"; A2 (unknown status): no numbers, no shares; A4 (DAU −5): DAU ÷ WAU and DAU ÷ MAU "— not readable", WAU ÷ MAU 39%; A5 (`days` null; 3 weeks against 24 values): "does not fit together", no running total offered; missing `weekly`: "not in this file"; A8: string, negative and fractional counts "— not readable", zero base "— no data", running total stays "at least 268" past the bad weeks; no NaN, Infinity or `undefined` anywhere; no page error |
| T-FB-13 | PASS | `fb-375/`, `tabs-375/`, browser | 375 px with every new toggle on (Android shares, DAU ÷ MAU series and table, running total + maker split + tables, people, every install, pages read): page width 375 on all 7 tabs; 16/16 px gutters; 1280 and 1920 px: no scroll |

### 17.3 Regression (run 4)

| Group | Result | Evidence (`run4/`) | Detail |
|---|---|---|---|
| Gates | PASS | `gate-*.txt`, `gate-03.json`, `gate-06-dist.txt` | Lint 0, typecheck 0, 403/403 tests, all 180 base tests pass, build 0 (`EngagementPage-*.js` 113.2 kB); no fixture, fixture data, definition text or dev option in `dist/` |
| Access sample | PASS | `acc-02.txt`, `acc-15.txt`, `nav-*/` | Non-viewer: 31/31 rows equal the catch-all 404, equal headers, no link, `/engagement` → `/reciters`, no chunk and no API request; viewer: link, deep link, chunk after `/api/me`; 58/58 `private, no-store`; only the base's font host |
| Layout | PASS | `tabs-375/`, `tabs-desktop/`, `tabs-1920/`, browser | No scroll at 375, 1280, 1920 px on every tab, also with every new toggle on |
| Appendix A | PASS | `page-check-merged.json`, browser | 99/99 (O9/O10 in the browser) |

### 17.4 Findings (run 4)

| # | Sev. | Seen | Expected | Likely cause |
|---|---|---|---|---|
| F1 | Low | The funnel divides by the "Installed" row (11,933; iOS 6,729), not by "Installs in this cohort" (11,950; iOS 6,739). In "Every install", MAU 68% + churned 33% = 101%, although the file defines churned as installs − MAU (8,057 + 3,893 = 11,950). iOS "Opened" reads 100% for 6,701 of 6,729. | Design point 5, "each stage's share of installs": the base is the cohort (11,950): installed 100%, opened 99%, MAU 67%, churned 33% | `tabs/OverviewTab.tsx:618`, `:651` (`b={firstCount}`), label `:685` |
| F2 | Low | In running-total mode "Listeners" and "Weekly active installs" are disabled with no visible reason | A short note or title: a weekly distinct count cannot be added up | `cards/InstallsListensCard.tsx:175` (`running && !ADDITIVE.includes(m)`, no reason shown) |
| F3 | Low | "People = distinct installs (one per device)" | The file's rule is one PostHog person_id = one install; a reinstall or a second device counts again, so "one per device" overstates | `tabs/OverviewTab.tsx:388` (`PEOPLE_TEXT`) |

No finding is High or Medium.

### Lead follow-up (2026-10-19)

F1, F2 and F3 are fixed in console commit `8eee841` (PR #18, merged as `7a21057` and deployed): the funnel shares use the installs of the cohort as the base, a switched-off option says why on hover, and the "people" text says that one install is one copy of the app on one device.
