# Sentry → GitHub issue triage bot

Automated daily triage that turns new production crashes in Sentry into
deduplicated, pre-triaged GitHub issues.

- **Engine:** [`scripts/sentry-triage.mjs`](../scripts/sentry-triage.mjs)
- **Schedule:** [`.github/workflows/sentry-triage.yml`](../.github/workflows/sentry-triage.yml) — daily at 08:00 UTC + manual `workflow_dispatch`.
- **Origin:** built 2026-06 alongside [`planning/user-feedback-triage-2026-06.md`](user-feedback-triage-2026-06.md), which seeded the correlation map.

## What it does each run

1. **Query** Sentry (`qariah/qariahv2`, EU region) for `is:unresolved`,
   `environment=production` issues in the last 24h, sorted by frequency.
2. **Filter** deterministically:
   - keep only `level` in `error` / `fatal` (add `--include-warnings` to widen),
   - drop known best-effort-sync noise via `IGNORE_PATTERNS` (the QF
     `/posts/*` + `postsRestore` + `QfApiError` family, Metro asset 404s,
     synthetic crash tests).
   - The `environment=production` query param is what drops the iOS
     **simulator-only** dev crashes (e.g. the `swift_abortRetainUnowned`
     SIGABRT) without a per-issue check.
3. **Dedup** against already-filed GitHub issues — every filed issue embeds
   `<!-- sentry-triage-id:QARIAHV2-XXX -->` and carries the id in its title;
   the bot reads all `sentry`-labeled issues (any state) and skips ids it has
   already filed. An issue is filed **once**; resolve it in Sentry to stop it
   recurring.
4. **Cap** at `--max=10` per run (sorted fatal-first, then by user reach).
   Overflow is **logged, never silently dropped** — it's filed on the next run.
5. **Enrich** each survivor with its `environment` / `release` / `os` /
   `device` tag breakdown and a **triage** block: category, severity
   (fatal→critical; ≥5 users→high; ≥2→medium; else low), platform, and a
   correlation note from the built-in `KNOWLEDGE` map.
6. **File** a GitHub issue: title `[Sentry QARIAHV2-XXX] …`, labels
   `sentry` + `bug` + `severity:*` + `android`/`ios`.

## The correlation map (`KNOWLEDGE` in the script)

Seeded from CLAUDE.md / TECH_DEBT / the user-feedback triage. Current entries:

| Pattern | Category | Correlation |
|---|---|---|
| `ExpoKeepAwake` / `ExpoSystemUI…rejected` / "current activity no longer available" | android activity lifecycle | Sprint-24 FB-1 OS-kills-foreground-service; tester "audio stops mid-ayah" |
| `ANR` / `ApplicationNotResponding` | boot / main-thread hang | "stuck on logo" tester cluster; heavy cold-start (Sprint 30/31 perf) |
| `DigitalKhatt` / `typeface` / `fontMgr` | mushaf / font load | `useMushafFontMgr` race |
| `swift_abortRetainUnowned` / `RNSTabBar` | iOS native (env artifact) | simulator-only DerivedData/ABI skew (hard-rule #13) |
| `EXC_BAD_ACCESS` / `SIGSEGV` / `SIGABRT` | native crash | read first app/RN/Skia frame |
| `Network request failed` / `5xx` | network / transient | only actionable if concentrated |

Add a row whenever a recurring issue gets a known root cause — it makes every
future occurrence self-explaining in the filed issue.

## Setup (one-time)

The workflow needs a **read-scoped** Sentry token as a repo secret — the
existing `SENTRY_AUTH_TOKEN` is `org:ci` only (source-map upload) and returns
403 on issue reads.

1. Create an Org or User auth token at `https://qariah.sentry.io/settings/auth-tokens/`
   with scopes **`org:read` + `project:read` + `event:read`**.
2. Add it as repo secret **`SENTRY_READ_TOKEN`**
   (`gh secret set SENTRY_READ_TOKEN`).

That's the only required secret; org/project/region default to
`qariah` / `qariahv2` / `de.sentry.io` in the script (override via
`vars.SENTRY_ORG` etc. if needed).

## Running it manually / locally

```bash
# Local preview — files nothing
set -a && source .env.local && set +a    # provides SENTRY_READ_TOKEN
export GH_REPO=omar-zarka/qariah-v2
node scripts/sentry-triage.mjs --dry-run --window=14d

# In CI: Actions tab → "Sentry Triage" → Run workflow → tick "dry run" first.
```

Flags: `--dry-run`, `--window=24h|14d`, `--max=N`, `--include-warnings`,
`--emit-candidates=FILE`.

## Optional: Claude root-cause comments

Set repo variable `SENTRY_TRIAGE_CLAUDE=true` to enable the second workflow
job. After the deterministic bot files issues, it runs `claude-code-action`
(reusing the existing `CLAUDE_CODE_OAUTH_TOKEN`) to post one
**"## Root-cause analysis"** comment per freshly-filed issue — a deeper
hypothesis + suggested code area + next debugging steps. It only comments;
it never creates, labels, or closes issues. Off by default — the
deterministic triage is complete without it.

## Dashboard hygiene (one-shot, done)

`scripts/sentry-hygiene.mjs` resolved the fixed issues (`QARIAHV2-A/B/6`) and
muted the sync/dev noise cluster (`-7/-8/-E/-D/-4/-5`). A read-only check on
2026-10-24 found `-7`, `-D` and `-E` archived forever and the others gone, so
divergence batch C7 deleted the script (git history keeps it). The
`beforeSend` filter in `app/_layout.tsx` keeps the QF-sync noise from
recurring.

## Tuning

- **Too noisy?** Add a substring to `IGNORE_PATTERNS`, or raise the level bar.
- **Missing a class?** Remove a pattern from `IGNORE_PATTERNS`, or add
  `--include-warnings`.
- **Better correlations?** Add a `KNOWLEDGE` entry.
- **Wrong severity?** Tune the thresholds in `classify()`.
