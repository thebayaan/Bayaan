# PostHog dashboards — testing-stats setup

**Goal:** monitor internal + external tester behavior on TestFlight + Play Store internal track. Sprint 7 sets up the wiring; this doc is the source-of-truth for dashboard definitions.

**Project:** Qariah (PostHog Cloud, EU region per the DSN host).
**Project API key:** in `.env.local` as `EXPO_PUBLIC_POSTHOG_API_KEY` (read by `app/_layout.tsx` PostHogProvider).

---

## Setup once

1. **Verify events flow.** After installing the new TestFlight build, open the app + play one surah. In PostHog → **Activity** (or Live Events), filter by your device id (the one PostHog assigned). You should see `app_opened`, `reciter_selected`, `playback_started`, `meaningful_listen`, etc., within seconds.
2. **Identify internal testers** (so they can be filtered out of public dashboards later). Create a Person Property `is_internal_tester=true` for your own device id + the 4 internal admin tester device ids. PostHog → People → Find by `$device_id` → Edit Properties.
3. **Create a "TestFlight + Internal Track" filter** (re-usable cohort). PostHog → Cohorts → New Cohort → Definition: `app_version IS one of [3.1.0]` (or newer). Name: `Sprint 7 testers`.

---

## Dashboard 1: Tester health

**Purpose:** "Are testers using the app at all?"

| Insight | Type | Definition | Notes |
|---|---|---|---|
| Daily active users | Trends | Unique users with `app_opened` event, last 30 days, daily granularity | Single number for today + sparkline |
| Sessions per day | Trends | Count of `app_opened` events, daily | Distinguish from DAU — heavy users open the app multiple times/day |
| First-launch funnel | Funnels | Step 1: `app_opened` → Step 2: `reciter_selected` (within 24h) → Step 3: `playback_started` (within 24h) → Step 4: `meaningful_listen` (within 7d) | Conversion %s tell us where new testers drop off |
| Avg events per user | Trends | Total events / unique users, last 7 days | Engagement proxy. Compare new-tester week vs returning-tester week |
| Active testers (last 7 days) | Insights | Unique users with any event in last 7d | Health of the tester pool |

**Filter applied to the whole dashboard:** Cohort = "Sprint 7 testers" (so we only see internal/external testers, not random PostHog noise).

## Dashboard 2: Listening behavior

**Purpose:** "What are testers actually listening to?"

| Insight | Type | Definition | Notes |
|---|---|---|---|
| Plays per surah (top 20) | Trends | `playback_started` count, breakdown by `surah_id`, last 14 days | Top surahs surface the most-loved content |
| Plays per reciter (top 20) | Trends | `playback_started` count, breakdown by `reciter_id`, last 14 days | Validates whether new reciters from the catalog backfill get attention |
| Plays per riwāyāh | Trends | `playback_started` count, breakdown by `rewayah_id`, last 14 days | Hafs vs Warsh vs Qālūn vs Sūsī etc. — which traditions resonate |
| Meaningful-listen rate | Funnels | Step 1: `playback_started` → Step 2: `meaningful_listen` (within session) | Stickiness. Below 40% = audio fails to engage; above 70% = great |
| Avg completion percentage | Trends | Average of `playback_completed.completion_pct`, last 14 days | If <50%, surahs feel too long or interruption-prone |
| Most-skipped surahs | Trends | `playback_skipped` count, breakdown by `surah_id`, last 14 days | High skip rate on a specific surah = audio quality issue or bad track |
| Favorite-add rate | Trends | `favorite_toggled.action=added` count, daily | Indicates personal-curation engagement |
| Reciter-profile engagement | Trends | `reciter_selected` count (no playback yet), grouped by reciter_id | Sprint 6 added reciter profile screens — shows discovery |

**Filter applied:** Cohort = "Sprint 7 testers".

## Dashboard 3: Errors + quality (cross-link to Sentry)

**Purpose:** "Are testers hitting bugs?"

PostHog isn't the primary error tracker (Sentry is) but a few PostHog signals correlate:

| Insight | Type | Definition |
|---|---|---|
| Skip rate (potential audio failures) | Trends | `playback_skipped` count / `playback_started` count, daily |
| Sessions with zero plays | Trends | Sessions where `app_opened` fired but no `playback_started` |
| Cross-link to Sentry: open issues this release | External link | https://qariah.sentry.io/issues/?project=... — pin a tile to it |

Filter = "Sprint 7 testers".

---

## Optional: programmatic setup

If we want to recreate these on every fresh PostHog project (e.g., for prod when we leave the dev project), use PostHog's Dashboard API:

```bash
# One-time, requires a Personal API Token from PostHog → Settings → Personal API Keys
curl -X POST https://eu.posthog.com/api/projects/<PROJECT_ID>/dashboards/ \
  -H "Authorization: Bearer <PERSONAL_API_TOKEN>" \
  -H "Content-Type: application/json" \
  -d @scripts/posthog/tester-health-dashboard.json
```

Defer building those JSON files until we know the dashboards are stable — easier to iterate in the UI first.

---

## Common PostHog gotchas (from experience)

- **Event volumes look low?** Check that `EXPO_PUBLIC_POSTHOG_API_KEY` is in the build's env, not just dev shell. EAS builds need it set in `eas.json` → env. Local Xcode archive picks up from `.env.local` via the `[Expo] Configure project` build phase.
- **EU region** — our DSN's `eu.posthog.com` domain matters for some integrations (e.g., S3 export). Use `https://eu.posthog.com` not `https://app.posthog.com` in dashboard URLs.
- **Test devices showing as "anonymous"** — that's expected; we don't have user identities (Option A). Track by `$device_id` for now.
- **Old test events polluting analytics** — filter out events from before `2026-05-07` (when the analytics keys came back online) until you have enough real-tester data to dilute them.
