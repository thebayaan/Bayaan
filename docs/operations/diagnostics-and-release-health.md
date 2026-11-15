# Diagnostics, remote flag & pre-launch release health

How to drive the freeze/hang diagnostics remotely, capture replays, and gate the
full-launch decision on real health numbers. Pairs with
`services/diagnostics/diagnostics.ts` + the `Sentry.init` block in
`app/_layout.tsx`.

---

## 1. The `diagnostics_mode` PostHog feature flag (live, no rebuild)

The diagnostics have two activation paths:

| Path | Use | Control |
|---|---|---|
| Build flag `EXPO_PUBLIC_DIAGNOSTIC_MODE=true` | one-off diagnostic APK for a single tester | baked at build |
| **PostHog flag `diagnostics_mode`** | **the whole beta population** | **live dashboard toggle** |

### Create the flag (PostHog → Feature Flags → New)

- **Key:** `diagnostics_mode`
- **Type:** Boolean (release toggle).
- **Rollout:** start at a small % (e.g. **10–20%** of users) — this is the coarse population lever.
- **Payload (JSON):** the fine, per-session control surface read at runtime:

```json
{
  "sampleRate": 0.2,
  "heartbeatOverrunMs": 3000,
  "heartbeat": true,
  "network": true,
  "nav": true
}
```

`sampleRate` (0–1) is the **remote-configurable sample rate** — the fraction of *flagged* sessions that run the heavy probes (heartbeat + network wrap). Effective coverage = rollout % × sampleRate. Device-tier context + tags attach to every flagged session regardless. Edit the payload and it takes effect on the next session — no rebuild, no republish.

To dial diagnostics **off** instantly: flip the flag off (or rollout → 0%).

> Timing: PostHog flags resolve a beat *after* launch, so the **cold-start** boot watchdog is always-on (build-independent) and not gated by this flag. The flag gates the *runtime* probes (heartbeat / network / nav), which is where post-boot freezes live.

---

## 2. Session Replay (masked) — publish-time toggle

Replay is a `Sentry.init`-time setting, so it can't wait for the PostHog flag. It's gated by env at publish:

- `EXPO_PUBLIC_SENTRY_REPLAY=true` → masked **on-error** replay (records a buffer, persists it only when an error/crash fires). All text/images/vectors masked.
- `EXPO_PUBLIC_SENTRY_REPLAY_SESSION_RATE=0.05` (optional) → also capture 5% of full sessions. Default `0` = on-error only.

**Recommended:** ON for the public beta (`EXPO_PUBLIC_SENTRY_REPLAY=true`, session rate `0`). Decide per-release for prod. A diagnostic APK turns it on automatically.

---

## 3. Release-Health gate (the go/no-go for full launch)

`enableAutoSessionTracking: true` is already set, so Sentry computes **crash-free sessions** and **crash-free users** per release. Use them as an explicit gate before promoting beta → full production.

**Where:** Sentry → Releases → `com.qariah.app@<version>+<build>`.

**Suggested gate (tune to taste):**

| Metric | Threshold |
|---|---|
| Crash-free **sessions** | ≥ 99.5% |
| Crash-free **users** | ≥ 99.0% |
| New `diagnostic-js-stall` / ANR issues affecting > 1% of users | none unresolved |
| `slow-cold-start` rate | not trending up vs prior release |

If any fails, hold the promotion and triage (the daily `sentry-triage` bot files the issues).

**Separate beta noise from prod:** filter by `dist` (the build number) or `release`. Diagnostic events carry `diagnostics_enabled:true`; the heavy-sampled ones carry `diagnostics_sampled:true`.

---

## 4. Critical-path funnel (catches the silent-hang class)

A freeze that never crashes shows up as a **drop-off**, not an error. PostHog autocapture already records screen views (`autocapture={{captureScreens:true}}`), so build a funnel on the critical path:

**PostHog → Funnels →** `app_opened` → onboarding complete → first reciter opened → first audio play → mushaf opened.

A cliff between two steps on a specific device tier / OS version is a "stuck" UX even with zero crashes. Cross-reference the drop-off cohort against the Sentry `device_tier` context.

---

## 5. Sentry query cheat-sheet

| Looking for | Filter |
|---|---|
| Everything from diagnostic sessions | `diagnostics_enabled:true` |
| Heavy-probe (sampled) sessions | `diagnostics_sampled:true` |
| One-off diagnostic APK | `diagnostic_build:true` |
| Low-RAM devices | `ram_tier:low` |
| Stuck-on-logo hangs | `message:slow-cold-start` (+ `boot_step` tag) |
| JS-thread freezes | `message:diagnostic-js-stall` (+ `stall_bucket`) |
| Native main-thread freezes, builds after #217 (evidence, not a rate) | `main_thread_stall_seen:true`; read the `main_thread_stalls` and `main_thread_stall_count` contexts and the `diag.main-thread-stall` breadcrumbs. In a next-launch ANR, numbers show as doubles (`5200.0`) |
| Native main-thread freeze RATE, builds after #217 | PostHog, not Sentry: Android `cold_start_began` with `prev_process_main_thread_stalls` > 0 ÷ Android `cold_start_began` with `prev_process_watchdog_ran`, grouped by `prev_process_build` (not by the event's own build: after an update, the first cold start reports the old build's process) |
| Native main-thread freezes, builds before #217 | `message:main-thread-stall` (+ `stall_bucket`) |
| Hung request | breadcrumb `net:start` with no `net:end` on the event |

---

## 6. Rollout sequence (recommended)

1. Create the `diagnostics_mode` flag (off, or 10–20% rollout + payload above).
2. Publish the public beta with `EXPO_PUBLIC_SENTRY_REPLAY=true`.
3. Turn the flag on for a small % → soak a day → read the dashboards.
4. Dial `sampleRate` / rollout up if signal is clean and quota is healthy; down if noisy.
5. Gate full launch on the Release-Health numbers in §3.

---

## 7. Automated triage pipeline (detection → draft-PR remediation)

Two decoupled layers turn the boards above into action without a human polling
them. **Detection is cloud + durable; remediation is local + device-gated.**

### Layer 1 — Detection (GitHub Action, once daily)

`.github/workflows/diagnostics-watch.yml` runs **08:13 UTC** (once daily since S37.2), six collector lanes + three cross-source passes + the digest. There is **no** `claude-enrich` job (the workflow header says so; an earlier version of this table listed one that never existed):

| Job | Script | What it files |
|---|---|---|
| `sentry` | `scripts/sentry-triage.mjs` | NEW production crash-class issues (error/fatal), deduped, capped, with device/OS/release breakdown + correlation note. A warning-level message issue whose events all come from lab devices (`scripts/lib/lab-exclusion.mjs`) is skipped; a mixed one gets a "Lab devices: n of m events" line (`scripts/lib/triage-lab-gate.mjs`, #646). Crashes are never gated. Labels: `sentry` `bug` `severity:*`. |
| `posthog` | `scripts/posthog-triage.mjs` | PRODUCT-HEALTH regressions that never crash. Labels: `posthog` `investigate`/`regression` `severity:*`. |
| `playstore` | `scripts/play-vitals-triage.mjs` | Android **ANR + native CRASH** issues pulled from the **Google Play Developer Reporting API** — the kernel-level / pre-JS-bridge / OEM-killed hangs Sentry can't see. Each issue carries the distinct-user count, the device/OEM + API-level spread, and the main-thread head of a sample thread dump. Labels: `play-store` `anr`/`crash` `investigate` `severity:*`. |
| `play-reviews` | `scripts/play-reviews-triage.mjs` | Google Play user reviews (≤3★ with text, or any explicit feature ask). Labels: `play-store` `user-review` `bug`/`enhancement` `severity:*` `android`. |
| `appstore-reviews` | `scripts/appstore-reviews-triage.mjs` | App Store customer reviews; paused until `V2_APPSTORE_LAUNCH_DATE` is set. Labels: `app-store` `user-review` … `ios`. |
| `testflight-feedback` | `scripts/testflight-feedback-triage.mjs` | TestFlight tester submissions, keyword-categorized. Labels: `testflight` `feedback` + a category (`audio` `download` `loading` `content-defect` `ux-regression`). |
| `incident-correlate` · `triage-lifecycle` · `release-health` | `scripts/incident-correlate.mjs` · `scripts/triage-lifecycle.mjs` · `scripts/release-health.mjs` | Cross-source passes after the six lanes: `incident:<key>` umbrellas · resolve-on-quiet / close-on-fix / reopen-on-recurrence (reads `triage-state.md`) · crash-free promote gate. |
| `digest` | `scripts/triage-digest.mjs` | Upserts the pinned "📊 Daily Triage Digest"; `--json` emits `loopQueue` for the loop and the auto-sprint. |

**What the Play-vitals lane sees (and why it's the third detector).** Sentry only
catches what the in-app crash reporter can capture; an ANR where the OS kills the
app before the JS bridge is up — or a kernel/native abort — never reaches it. The
Play Developer Reporting API aggregates those from the OS side. The dominant shape
in the current data is an ANR with the main thread idle in
`MessageQueue.nativePollOnce` / "No focused window" — a **JS-thread cold-start /
splash hang (Bug B)**, multi-OEM. The native dump can't name the JS culprit (Play's
own "Main thread idle" insight flags it as non-actionable from the stack), so the
detector's correlation note points the reader at the **boot sentinel** +
**splash-hide watchdog** telemetry instead (cross-refs
`planning/observability-gap-samsung-hang-2026-06-08.md`, TECH_DEBT #53, and issue
#67). Auth is a Google **service-account JSON** (repo secret `GOOGLE_PLAY_SA_JSON`)
with Play Developer Reporting read access; the script mints a short-lived OAuth
token locally and never logs the key or token. Dry-run locally with:
`GOOGLE_PLAY_SA_JSON=$(cat ~/.android/play-service-account.json) node scripts/play-vitals-triage.mjs --dry-run`.

Both dedup by an embedded marker, so re-runs never double-file. Run either
locally with `--dry-run` (source `.env.local` first), or from the Actions tab.

**What PostHog looks for (and why it's conservative).** PostHog here holds the
product analytics from `services/analytics/` — the diagnostic *perf* signals
(heartbeat overruns, hung requests) go to **Sentry**, not PostHog (§5). A
2026-06-07 live audit found per-build event volume too low for naive ratio
regression (ratios swing widely from small samples). So the signals are, in
order of robustness:

1. **Flag sanity** — `diagnostics_mode` disabled or at 0% rollout ⇒ telemetry
   isn't collecting. Volume-independent; always checked.
2. **Zero/near-zero tripwire** — a key event (`playback_started`,
   `mushaf_page_opened`, …) craters on a version that *does* have meaningful
   `app_opened`, vs a baseline that had it. This is the #53 (boot hang →
   `app_opened` drops) and #54 (audio stop → `playback_*` drops) shape.
3. **Health-ratio drop** — only behind a `--min-opens` floor on both the
   candidate and baseline version; below the floor it reports "watching,
   insufficient volume" and files nothing.

PostHog issues are **investigations** (no stack trace) — labelled `investigate`,
and the remediation routine deliberately does NOT auto-fix them.

### Layer 2 — Remediation (local, draft-PR only)

Skill `qariah-triage-remediate` (`/qariah-triage-remediate`) works the
`sentry`/`bug` queue: picks the highest-severity actionable issue, drafts a
minimal fix on `qariah/fix-*`, runs the static gates **plus a Pixel-3 release
smoke**, and opens a **DRAFT PR** with an explicit "device verification still
needed" checklist. The auto-sprint runs `/code-review` when it adopts the draft (`claude-code-review.yml` runs only on the `claude-review` label). **A human merges** —
the routine never merges, never force-pushes, never writes external state, and
never code-fixes a PostHog `investigate` issue.

The device gate is `scripts/android-device-smoke.sh` — installs a **release**
APK on the connected device, cold-launches, and fails on a fresh native abort /
FATAL / the bug's Sentry signature (debug builds are not a valid signal —
hard-rule #15; one device proves one device — Samsung/iOS-specific bugs still
need their own check).

### Label map

| Label | Meaning |
|---|---|
| `sentry` | filed from a Sentry crash |
| `posthog` | filed from a PostHog product-health signal |
| `play-store` | filed from a Google Play vitals ANR/crash (OS-side, not the in-app reporter) |
| `anr` | a Play-vitals App-Not-Responding (main-thread hang) |
| `crash` | a Play-vitals native crash |
| `investigate` | correlational; needs a human (no stack trace) — not auto-fixable |
| `regression` | a health ratio moved past threshold |
| `remediation-drafted` | a draft fix PR exists; adopted by the daily auto-sprint once its checks are green |
| `testflight` · `app-store` · `email` · `feedback` | user-voice lanes → bucket `feedback`; never loop-actionable on their own (2026-09-07) |
| `user-review` | a store review (Play / App Store) → bucket `review`; gets a drafted reply |
| `loop-actionable` | a human-lane issue PROMOTED into the fix loop with a validated `### Evidence` block (`scripts/lib/evidence-block.mjs`); applied by the owner, kickoff, or the loop's investigate step — never a collector |
| `needs-decision` | the fix needs an owner call (design / copy / product) → bucket `decision`; listed under HELD on the daily card; never auto-drafted |
| `investigating` | reviewed, real, no evidence yet; micro-questions posted; stays open |
| `fixed-in:<build>` | the build number that carries the fix (`scripts/stamp-fixed-in.mjs` — post-sprint Step 14b, and by hand after every hotfix or manual publish); the issue moves to bucket `awaiting-release` and is not counted as open work; the taxonomy drops the issue out of the loop queue (label OR the `triage-state.md` ledger row — the higher build wins), lifecycle closes on quiet ≥ build, `prod-close.mjs` closes at production |
| `behind-flag:<key>` | the fix in the `fixed-in:` build ships OFF behind the PostHog flag `<key>`. `prod-close.mjs` closes the issue only when production reaches the build AND the flag is on for the production build (active, and one group at 100% with no property filter, or with only an `$app_build` filter that includes that build); lifecycle never closes it. Written by `scripts/stamp-fixed-in.mjs --flag=<key>` |
| `reply-draft` → `replied` | a store-review reply is drafted / has been posted (`scripts/review-reply.mjs`) |
| `user-feedback` | **deprecated** — orphaned label the taxonomy ignores; use `feedback` |

---

## 8. End the notifications holdout

The notifications experiment (Sprint 48) keeps 15% of users without notifications. The PostHog flag
`local_notifications_holdout` (id **976784**, production project) has two variants: `holdout` 15% and `notify` 85%.
`services/notifications/holdoutEnrollment.ts` decides the arm once and writes it to MMKV
(`qariah-notifications`, keys `holdout_arm` and `holdout_enrollment`). The super property `notif_holdout`
(`holdout`, `notify` or `unenrolled`) marks each later event with the arm.

### Read the result first

Run this HogQL query in PostHog (SQL editor, or `scripts/lib/posthog-client.mjs` `hogql()`). Replace `<REAL>` with
the predicate of `labExclusionSQL()` in `scripts/lib/lab-exclusion.mjs`. Do not read `$feature_flag_called` or
`$experiment_exposure` for this flag: the PostHog filter N9 drops them since 2026-11-14
(`planning/posthog-event-cut-proposal.md`).

```sql
-- D1, D7 and D28 return by arm (real people). Day 0 is the first UTC day with an arm.
-- A person counts for day N only when day N is complete (day N is before today).
-- `dN_back` of `dN_people` came back on day N exactly.
SELECT arm,
       count() AS people,
       countIf(first_day + 1 < today()) AS d1_people,
       countIf(first_day + 1 < today() AND has(days, first_day + 1)) AS d1_back,
       countIf(first_day + 7 < today()) AS d7_people,
       countIf(first_day + 7 < today() AND has(days, first_day + 7)) AS d7_back,
       countIf(first_day + 28 < today()) AS d28_people,
       countIf(first_day + 28 < today() AND has(days, first_day + 28)) AS d28_back
FROM (
  SELECT person_id,
         argMin(properties.notif_holdout, timestamp) AS arm,
         min(toDate(timestamp)) AS first_day,
         groupUniqArray(toDate(timestamp)) AS days
  FROM events
  WHERE timestamp >= toDateTime('2026-10-20 00:00:00')
    AND properties.notif_holdout IN ('holdout', 'notify')
    AND event IN ('app_opened', 'Application Opened', 'Application Became Active',
                  'playback_started', 'mushaf_page_opened')
    AND <REAL>
  GROUP BY person_id
)
GROUP BY arm
ORDER BY arm
LIMIT 10
```

- Compare `dN_back / dN_people` of `holdout` with that of `notify` for D1, D7 and D28.
- `unenrolled` people are not in the experiment (analytics consent OFF, or no variant in 7 days). The query leaves
  them out.
- The method and the sample size are in `planning/sprint-51-data.md`, section "#329". For a D7 return of about 30%,
  about 470 `holdout` people can show a difference of about 6 percentage points.
- The query has no D28 result before 2026-11-17 (the flag started on 2026-10-20).

### End the experiment

Before you start, read the last paragraph of this section: the users in the holdout stay there (TECH_DEBT #416).

1. In PostHog, open the flag `local_notifications_holdout` (id 976784).
2. Set the variant `notify` to 100% and the variant `holdout` to 0%. Keep the flag active.
3. Save the flag. Read it back: `request('/feature_flags/976784/')` of `scripts/lib/posthog-client.mjs` shows
   `notify` at 100% in `filters.multivariate.variants`, and `active: true`.
4. Write the date and the readout in `planning/` and in TECH_DEBT #416.

**Do not turn the flag off, and do not delete it.** Then no user gets a variant. A new user with no variant counts
as the holdout: no notice, no permission card and no Notifications page. After 7 days with no variant
(`HOLDOUT_UNKNOWN_TIMEOUT_MS`, enrollment `unenrolled_timeout`) the arm becomes `notify`. So a flag that is off keeps
each new user without notifications for 7 days.

**A user who already has the arm `holdout` stays in the holdout.** The app writes the arm once and never reads the
flag again (`holdoutEnrollment.ts`). Step 2 changes the arm of new users only. A user in the holdout gets
notifications only after a reinstall or a cleared app storage. To release these users, the app needs a code change
(TECH_DEBT #416).
