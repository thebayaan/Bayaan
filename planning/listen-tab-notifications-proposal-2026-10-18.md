# Listen tab changes and notifications — proposal for Sprint 47 (owner request 2026-10-18)

The owner asked to tee up three items for the next sprint. This file gives the facts, the options and the
scope for GATE 1. Nothing here is built yet.

## 1. Remove "Trending This Week"

- **Where:** `config/branding.js` → `homeRowConfig`, row `{id: 'trending', enabled: true}`. The rows are a config
  seam (Sprint 15 RFC), so the change is one value: `enabled: false`. No upstream code changes (hard rule #2).
- **Also:** `.github/workflows/publish-trending.yml` runs `scripts/publish-trending-reciters.mjs` (PostHog query →
  R2 JSON). With the row off, the job does work that nobody sees. Disable its schedule (keep the file) and update
  `docs/operations/automation-inventory.md`.
- **Tests:** the curated-row test that pins the row order; the Listen-tab cases in
  `docs/operations/regression-test-plan.md` (QP-03 lists "Trending This Week" in the row order; update it).
- **Size:** small (part of a sprint, about one task).

## 2. "Newly Added" shows recitations, one item for each new recitation

- **Today:** `getNewlyAddedReciters(30)` (`data/reciterCollections.ts`) lists **reciters** whose `Reciter.date` is
  in the last 30 days; `components/RecitersView.tsx` renders them as reciter cards. The newest reciter date in the
  bundled catalog is 2026-05-15, so the row is empty and hides itself today.
- **The data gap:** the catalog has no date for each recitation (a surah by a reciter in a rewayah). It has:
  - `Reciter.date` (when the reciter was added);
  - `rewayat[].created_at` (when the reciter's rewayah collection was created; it does not change when surahs are
    added later);
  - `rewayat[].surah_metadata[]` = `{surah, is_full, from?, to?}` with **no date**.
  So the app cannot tell which surah recordings are new.
- **Proposed design:**
  1. **Catalog schema:** add `added_at` (ISO date) to each `surah_metadata` entry. Bayaan-schema compatible (an
     extra optional field).
  2. **Writer:** the ops console (`qariah-ops-console`, separate repo) stamps `added_at` on every upload (single
     and bulk), through the `mutateCatalog` chokepoint.
  3. **Backfill:** a one-time script walks the immutable R2 history `catalog/history/v{N}.json` and stamps each
     recitation with the date of the first version that had it; recitations older than the history get the
     rewayah `created_at`. This is an R2 catalog write: four keys, hard-rule #14, `DATA_VERSION` bump, the bundled
     `assets/data/catalog.json` too.
  4. **App:** `getNewlyAddedRecitations(windowDays, count)` returns `{reciter, rewayah, surah, addedAt}` items,
     newest first; the row renders recitation cards (surah name + reciter name + photo, a tap plays it — reuse
     the recitation row/card that the surah-filtered list uses). Keep the reciter version for upstream; the
     Qariah row reads the new function through the row config.
  5. **Window:** 30 days, or "the last N recitations" so the row is never empty. **Owner decision.**
- **Size:** medium (app + ops-console + a catalog migration). Device checks: LST cases, a tap plays the right
  surah at the right range (partial recitations).

## 3. Notifications to drive engagement — what exists today

- **In the app already:** `expo-notifications` (~56.0.14) with its config plugin and the Qariah notification icon;
  the iOS `aps-environment` entitlement (push capability on the App ID); the Android 13+ notification permission
  (requested today for background playback); `utils/notificationUtils.ts` (upstream) can register for an Expo
  push token, but nothing calls it.
- **Missing for push (server-sent) notifications:**
  1. Push credentials: an APNs key and an FCM (Firebase) project for Android, uploaded to Expo's push service (or
     to whichever sender we use). No `google-services.json` is in the repo. **Owner:** create or approve these.
  2. A token store and a sender: Qariah has no backend of its own. Options: a Cloudflare Worker + D1 next to the
     ops console (fits the current stack), or a vendor (OneSignal and similar).
  3. A send UI for staff (an ops-console page), audience rules, and a frequency cap.
  4. Privacy policy and store disclosure updates; an opt-in screen with the timing chosen so it does not hurt
     onboarding.
  5. Measurement: PostHog events for "notification received/opened" and a retention comparison.
- **What can ship with no backend: local (on-device) notifications.** The app schedules them itself:
  - a weekly Friday reminder for Surah Al-Kahf;
  - a daily "Ayah of the day" (the widget data already exists);
  - "a new recitation from a reciter you follow" — the app compares the refreshed catalog with the last one it saw
    (this needs item 2's `added_at`);
  - a "continue where you left off" nudge after N days without a play.
  Each one is opt-in, can be turned off in Settings, and is measured in PostHog.
- **Recommendation:** Phase 1 = local notifications (one sprint, no infra, no owner credentials), measured against
  D1/D7 retention. Phase 2 = server push, only if Phase 1 moves retention, after the owner sets up APNs/FCM and
  picks the sender.
- **Owner decisions for GATE 1:** which notification types; when to ask for permission (first launch, after the
  first play, or in Settings); the default (on or off) and the frequency limit.
- **Upstream:** check Bayaan for notification work before building (multi-tenant first, hard rule #1); the local
  scheduler and the opt-in screen are upstream candidates.

## Owner decisions (2026-10-18)

- **Phase 1 = local notifications.** Types:
  1. **A new recitation from a reciter you follow** ("follow" = the existing favorite reciters).
  2. **A new recitation** (any reciter). A separate toggle, so it does not depend on follows.
  3. The Friday Al-Kahf reminder and the "continue where you left off" nudge stay proposed; confirm at GATE 1.
  - **Out for now:** the daily ayah.
- **A Notifications settings page** with one toggle per type (and a link to the system permission when it is off).
- **Upstream first (hard rule #1):** the scheduler, the "new recitation" detection and the settings page are
  local and generic, so they go to Bayaan as an RFC (`qariah-rfc-author` skill) with a seam for the source of
  "what is new" (Qariah: the catalog `added_at` from item 2). Nothing is posted upstream without the owner's review.
- **Measurement:** D1, D7 and D28 retention, plus the opt-in rate and the open rate per type. Recommendation: a
  PostHog flag holdout (for example 10–20% of users get no notifications) so the retention lift can be attributed
  to notifications and not to other changes in the same build.

## Technical caveat for the "new recitation" types

A local notification can fire only when the app learns that the catalog changed. When the app is closed, it learns
this through a background task (`expo-background-task`: BGTaskScheduler on iOS, WorkManager on Android) that polls
the catalog-version endpoint and compares the new catalog with the last one it saw. iOS decides when that task
runs, and it runs less often for users who open the app less, which are the users we want to bring back. On
Android, OEM battery limits (the BGA area) can delay it too. So a "new recitation" alert can arrive hours after the
upload. If that delay is not good enough, the same types move to server push in Phase 2 (one send from the ops
console reaches everyone at once). Phase 1 measures how much it matters. **Owner (2026-10-18): the delay is acceptable for Phase 1.**

## Sequencing with Pass C

Pass C (TECH_DEBT #242, SDK 57 + Arabic UI) touches the same Listen-tab strings (i18n). Two options for GATE 1:
- Sprint 47 = Pass C + item 1 (one line) + the link/reader fixes #281–#283; Sprint 48 = items 2 and 3.
- Or Sprint 47 = items 1–3 (Phase 1) + #281–#283, Pass C in Sprint 48. Item 2's new strings then go straight into
  the Pass C i18n work.
