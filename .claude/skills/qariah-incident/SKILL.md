---
name: qariah-incident
description: Production incident response for Qariah v2 — an ACTIVE crash spike / outage / broken acquisition path, not backlog triage. Wraps engineering:incident-response with Qariah's observability surface (Sentry, PostHog, Play vitals, App Store Connect) and the triage-state ledger, including the attribution checks that have repeatedly turned false alarms into non-incidents. Use when the user says "we have an incident", "prod is crashing", "crash spike", "users can't open the app", or a Play-vitals / Sentry alert needs severity assessment + comms + postmortem. NOT for working the filed-issue backlog — that is qariah-triage-remediate.
---

# Qariah v2 Incident Response

> **Standing rules to load first:** read `docs/operations/standing-rules/observability.md`, `docs/operations/standing-rules/versioning-publishing.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

For an **active** production problem where the job is triage → mitigate → communicate → postmortem, fast. Distinct from `qariah-triage-remediate` (which works the already-filed diagnostics backlog at leisure) and from `qariah-hygiene-sweep` (docs hygiene).

It runs the generic **`engineering:incident-response`** workflow with Qariah's signal sources and guardrails wired in — most importantly the attribution checks, because Qariah's history is full of "incidents" that were measurement artifacts.

## Step 0 — Cold-start context

- Read CLAUDE.md (hard rules + latest sprint) and the observability docs: `docs/operations/diagnostics-and-release-health.md`, `docs/operations/triage-state.md`.
- Run the **attribution checklist below BEFORE declaring severity.** Half of past "spikes" evaporated here.

## Step 1 — Run `engineering:incident-response`

Invoke `engineering:incident-response` for the workflow spine (severity classification, incident log, status-update cadence, mitigation, resolution, blameless postmortem). Feed it Qariah's signal sources:

- **Sentry** — but filter on `environment` + `device.model_id` tags (see attribution).
- **PostHog** — HogQL per-user funnels + the un-suppressed OS/manufacturer split (the `qariah-posthog-os.mjs` probe pattern).
- **Play vitals + Play Developer Reporting API** (`scripts/play-vitals.mjs`) — rate-aware, split by `versionCode × apiLevel`.
- **App Store Connect** (iOS crash + review signals).

## Attribution checklist — do this FIRST

These are the recurring false-alarm classes from the sprint log. Clear them before escalating:

- **Sentry env + device:** drop `environment === 'development'` and `device.model_id: simulator`. A "3-users" SIGABRT was 3 simulator instances, not 3 prod humans (2026-05-26). Prod events only.
- **Play vitals composition:** is the crash-rate rise actually **v1** (the 2022 Flutter app on the shared `com.qariah.app` package) rebounding, or v2? Split by `versionCode` with `scripts/play-vitals.mjs` before theorizing — a halted prod release silently re-serves v1 to new installs (2026-06-11).
- **PostHog ratios:** per-page-turn events + fresh-install waves distort `X/app_opened`; use per-user funnels with a cohort-maturity window (#149 was a measurement artifact).
- **Issue-ID stability:** unstable upstream IDs re-file already-fixed crashes — cross-check `docs/operations/triage-state.md` (Pinned-open / Fixed-in / Resolved-do-not-reopen) before treating a "new" crash as new.

## Qariah-specific mitigation levers

- **Bad prod release:** the durable fix is usually **promoting the soaked beta** (a halted prod re-serves v1). That is a PROD action — get **explicit user approval**. (The autonomous publish ceiling is about unattended sprints; a human-directed incident can promote, but prod is still the user's call.)
- **Remote PostHog flags** (e.g. `diagnostics_mode`) dial telemetry/behavior without a release.
- **Triage-bot lifecycle** (`diagnostics-watch.yml`): record the fix in `triage-state.md` so the lifecycle pass doesn't auto-reopen it.

## Postmortem

- Blameless (the generic skill produces the structure).
- Capture any new standing rule into CLAUDE.md + a TECH_DEBT row for follow-up.
- If the incident revealed a missing test, add the Bucket-A/B regression (`docs/operations/verification-tiers.md`) so it can't silently recur — an incident without a new guard invites the repeat.

## When NOT to use

- Backlog diagnostics issues with no active spike → `qariah-triage-remediate`.
- A single user bug report with no telemetry → get the diagnostic build running on their device (2026-06-11 rule), not an incident.
