# Sentry — alerts + source-map setup

**Goal:** capture crashes and meaningful errors from internal + external testers, with symbolicated stack frames pointing at app source code (not minified bundle offsets).

**Project:** Qariah on Sentry EU (`o4511337452142592` in DSN host).
**DSN:** in `.env.local` as `EXPO_PUBLIC_SENTRY_DSN`.

---

## Two halves of Sentry wiring

| Half | What it does | Status (Sprint 7) |
|---|---|---|
| **Runtime SDK** (`@sentry/react-native`) | Captures crashes + uncaught errors + manual `Sentry.captureException()` calls. Sends to Sentry over the DSN. | ✅ Wired in `app/_layout.tsx:80–84` (`Sentry.init({ dsn, tracesSampleRate: 0.2 })`); DSN now in env. |
| **Build-time source-map upload** (`@sentry/react-native/expo` plugin + `sentry-cli`) | Uploads JS bundle + source maps to Sentry per release, so stack frames map back to TypeScript files. Without this, crashes show raw minified bundle offsets like `main.jsbundle:19322:37`. | ⚠️ Plugin wired (Sprint 5 S5.3) but `SENTRY_AUTH_TOKEN` + `SENTRY_ORG` + `SENTRY_PROJECT` are missing from `.env.local`, so source-map upload is no-op. |

For TestFlight build 812 (Sprint 7): runtime works, source maps don't. Crashes will land in Sentry but stack frames will be obscure. Acceptable for the first cohort; fix before scaling tester count.

---

## Step 1 — Get the build-time secrets (one-time, ~5 min)

1. Log into https://qariah.sentry.io (or wherever the org lives — derive from DSN).
2. **Settings → Auth Tokens → Create new token.** Scopes needed:
   - `project:releases`
   - `project:write`
   - `org:read`
3. Copy the token (shown once).
4. **Settings → Organization Settings → Slug.** Note the slug (likely `qariah` but verify).
5. **Projects → [project name] → Settings → General → Project ID + Slug.** Note both.
6. Add to `.env.local` (uncomment the placeholders that S7-A added):
   ```
   SENTRY_AUTH_TOKEN=sntrys_...
   SENTRY_ORG=qariah   # or your actual slug
   SENTRY_PROJECT=qariah-mobile   # or your actual slug
   ```
7. Install `sentry-cli` once (`brew install getsentry/tools/sentry-cli`) so the plugin's release-create + symbol-upload step can shell out to it during build.
8. Verify with:
   ```bash
   set -a && source .env.local && set +a
   sentry-cli info
   ```
   Should report `Auth token is valid` + the org/project info.
9. **Re-archive iOS** to get a build with source maps uploaded. Sprint 7's first archive (build 812) was created without these; subsequent builds include them.

## Step 2 — Alert rules to create

Sentry's UI: **Alerts → Create Alert Rule.**

### Alert 1: Critical crash spike

- **Trigger:** New issue with level `fatal` or `error` AND ≥3 events in 1 minute
- **Action:** Email omarzarka@gmail.com + Slack (if wired) + create Sentry issue tag `auto:critical`
- **Why:** any crash that affects multiple testers within a minute is a regression worth interrupting your day for

### Alert 2: New error in release

- **Trigger:** New issue first seen in release `3.1.0+812` (or wildcard `3.*`)
- **Action:** Email (low-pri inbox is fine — daily digest)
- **Why:** any new failure mode that didn't exist in build 788

### Alert 3: Error rate threshold

- **Trigger:** Error rate > 5% over 1-hour window
- **Action:** Email + Slack
- **Why:** more sensitive than alert 1; catches widespread but non-fatal errors (audio playback failures, network errors, etc.)

### Alert 4: Performance regression (after S7 + tracesSampleRate=0.2 collects baseline)

- **Trigger:** P95 transaction duration > 2× baseline for `playback_started` transaction
- **Action:** Email
- **Why:** catches slow-loading regressions in the audio-loading flow. Defer 1–2 weeks until the sample is meaningful.

## Step 3 — Synthetic crash test (after Step 1 done)

Confirm the source-map pipeline works end-to-end:

1. In a dev build, add a temporary "Crash" button:
   ```tsx
   onPress={() => { Sentry.nativeCrash(); }}
   ```
2. Build + run on a real device (TestFlight or `npm run ios:device`).
3. Tap the crash button → app crashes.
4. Reopen the app → Sentry SDK uploads the crash report on next launch.
5. In Sentry → Issues, find the crash within 1–2 minutes.
6. Click into the stack frame. **Expected:** the top frame says something like `app/(tabs)/(d.settings)/index.tsx:312` (real source path). **Failure mode:** says `main.jsbundle:19322:37` (raw bundle offset = source maps not uploaded).
7. Remove the test button before next merge.

## Step 4 — Issue triage hygiene

When testers start reporting crashes:

- **Sentry → Issues:** assign each new issue a state (`unresolved`, `resolved`, `ignored`)
- **Group similar errors via fingerprinting.** Sentry auto-groups but for tricky cases, set a custom fingerprint via `Sentry.captureException(err, { fingerprint: ['audio', 'load-failed'] })`
- **Mark issues `resolved` per release.** When you ship a fix, mark the issue `Resolved in 3.1.0+820` (or whatever build). Sentry reopens automatically if the same error recurs in a later release.
- **Inbox routine:** weekly review of new issues, delete noise (e.g., user-cancelled requests), promote real bugs to GitHub issues for tracking.

---

## TODO when SENTRY_AUTH_TOKEN is added

1. Re-run `expo prebuild` so the plugin re-evaluates with the new env
2. Re-archive (next TestFlight upload picks up source-map upload)
3. Verify in Sentry → Settings → Releases that `qariah-mobile@3.1.0+813` (or whatever the next build is) appears with source-map files attached
4. Create the 3 alert rules above
5. Run the synthetic crash test
