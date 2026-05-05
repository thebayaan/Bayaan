# Sprint 5 — Credential gathering checklist

**For:** S5.3 (PostHog + Sentry) and S5.4 (QF prod creds).
**Status (2026-05-04, end of session):** code is wired; awaiting credentials.

This document is a one-stop checklist for the external/credential work that
unblocks the rest of Sprint 5. None of these require code changes — the app
already reads each env var correctly and gracefully degrades when one is
missing (Sentry/PostHog disabled silently; QF auth falls back to prelive
public dev client). Once each cred lands in `.env.local`, the next build
picks it up automatically.

---

## S5.3 — PostHog + Sentry production setup

### PostHog

| Step | Where | Output |
|---|---|---|
| Create / locate Qariah PostHog project (US cloud) | https://app.posthog.com → Project → Settings | Project API key starting with `phc_…` |
| Add to `.env.local` | `EXPO_PUBLIC_POSTHOG_API_KEY=phc_…` | Reads in `app/_layout.tsx:461` |
| (Optional) Add to EAS env for CI/TestFlight builds | `eas env:create production EXPO_PUBLIC_POSTHOG_API_KEY` | Same value, scoped to prod |

The PostHog endpoint is hardcoded to `https://app.posthog.com` (US cloud) in `app/_layout.tsx:464`. If your project is on EU cloud, that line needs to change too.

When the env var is unset, `app/_layout.tsx` uses `phc_disabled_placeholder` and disables capture entirely — clean fallback for forks / build-without-analytics.

### Sentry

| Step | Where | Output |
|---|---|---|
| Create / locate Qariah Sentry project | https://sentry.io | Project DSN, org slug, project slug |
| Generate auth token (Sentry → Settings → Account → API → Auth Tokens) with scope `project:releases` + `project:write` | Sentry settings page | `sntrys_…` token |
| Add four vars to `.env.local` | (see below) | Crash capture + source-map upload |

```
EXPO_PUBLIC_SENTRY_DSN=https://<...>@<...>.ingest.sentry.io/<project-id>
SENTRY_ORG=<org-slug>
SENTRY_PROJECT=<project-slug>
SENTRY_AUTH_TOKEN=sntrys_<token>
```

**Note:** `sentry.properties` is **NOT** needed with the modern `@sentry/react-native/expo` plugin path used by Qariah v2 (since Sprint 0). The plugin reads everything from env vars at build time. The Sprint 0 ledger row "Drop … `**/sentry.properties` … to be re-introduced for Qariah in Sprint 5" is outdated — `sentry.properties` is a legacy file format from older Sentry SDKs (≤ v6 of `@sentry/react-native`). The ledger should be updated to drop the "to be re-introduced" half — it's no longer the right plumbing.

#### Verifying source-map upload

After credentials are set:

```bash
cd ~/claude/qariah-v2-sprint-5
set -a; source .env.local; set +a
npm run ios   # or android
```

Watch the build log for:

```
[Sentry] Uploading source maps for release com.qariah.app@<version>
```

Then check the Sentry dash → Releases → confirm the new release appears with source-maps attached.

---

## S5.4 — Production QF credentials

The current dev client `184475da-…` (committed in `services/auth/config.ts`) is a confidential client at QF's prelive Hydra. It works for prelive testing — Sprint 5 S5.1 verified end-to-end on iOS sim — but is not appropriate for store-distributed builds:

- It points at `apis-prelive.quran.foundation` (test-tier data, may be reset).
- Its registered redirect URI is `com.qariah.app:/quranoauth2redirect` (Qariah-app-specific but the client is QF-public).
- Anyone with the public client_id (committed in source) can issue tokens against it.

**Action:** email `developers@quran.com` requesting a production OAuth client.

### Email draft (ready to send from omarzarka@gmail.com)

> **Subject:** Production OAuth2 client for Qariah app v2
>
> Hi Quran Foundation team,
>
> I'm Omar Zarka, the developer of the Qariah app — a female-reciter Quran audio app already on the App Store and Play Store. We've been using your prelive Hydra OAuth2 client (`184475da-e69c-460b-97f1-843c2fc86d26`) for development, and we're now ~2 weeks from shipping a v2 rebuild that uses your user-related APIs for sign-in.
>
> Could you provision a production OAuth2 client for us with:
>
> - `client_id` and `client_secret` (we use `client_secret_basic` token-endpoint auth — confirmed working against prelive)
> - Redirect URI: `qariah:/quranoauth2redirect`
> - Scopes: `openid offline_access user preference reading_session collection bookmark goal streak`
> - Auth endpoint: `https://oauth2.quran.foundation/oauth2/auth` (default)
> - Token endpoint: `https://oauth2.quran.foundation/oauth2/token` (default)
> - Production user-data API base: `https://apis.quran.foundation`
>
> Bundle id: `com.qariah.app` (iOS + Android).
>
> Happy to share more about the app or our integration if helpful. Reply to this email is fine, or feel free to suggest a quick sync.
>
> Thanks!
> Omar

### What changes in code once creds arrive

`.env.local`:

```
EXPO_PUBLIC_QF_ENV=production
EXPO_PUBLIC_QF_CLIENT_ID=<new-prod-uuid>
EXPO_PUBLIC_QF_CLIENT_SECRET=<new-prod-secret>
EXPO_PUBLIC_QF_REDIRECT_URI=qariah:/quranoauth2redirect
```

`app.config.ts`:

```diff
- scheme: [branding.scheme, OAUTH_CALLBACK_SCHEME],
+ scheme: branding.scheme,
```

(Drop the secondary `com.qariah.app` URL scheme — the prod client registers `qariah://` directly.)

`services/auth/config.ts`:

Optionally update `DEFAULT_REDIRECT_URI` to `qariah:/quranoauth2redirect` so the app's behavior without `EXPO_PUBLIC_QF_REDIRECT_URI` set matches prod.

DIVERGENCE_LEDGER.md: retire the "secondary `com.qariah.app` scheme" row.

---

## Critical-path latency model

| Item | Time-to-acquire | Blocks |
|---|---|---|
| PostHog API key | 5 min in dash | S5.3 close |
| Sentry DSN + auth token | 10 min in dash | S5.3 close + S5.6 first-TestFlight (source-map debug experience) |
| QF prod creds | **2-5 business days** for response from developers@quran.com | S5.4 close + S5.6 prod-creds TestFlight |

Sprint 5 capacity allows for this. If QF response takes >5 days, ship Sprint 5 close on prelive and carry S5.4 + the prod-creds TestFlight build into Sprint 6 (per `planning/sprint-5-plan.md` capacity table).
