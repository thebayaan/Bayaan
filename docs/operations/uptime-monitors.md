# Uptime monitors (UptimeRobot)

Set up 2026-09-27. Each monitor watches one thing the app needs at run time. Checked live
on that date: every URL below answered 200 (the audio file with a `HEAD` request).

`<STORAGE_HOST>` is the host of `EXPO_PUBLIC_CATALOG_URL` in `.env.local` (the R2 custom
domain). Real hosts stay out of the repository (`scripts/check-url-leaks.sh`).

## Critical — alert at once

1. Catalog pointer — `https://<STORAGE_HOST>/catalog/catalog-version.json` —
   keyword `"version"`. Every app start reads it; it is uncached.
2. Catalog — `https://<STORAGE_HOST>/catalog/catalog-v1.json` — keyword `reciters`.
3. Audio — `https://<STORAGE_HOST>/reciters/maryam-amir/hafs/018.mp3` — method `HEAD`.
4. Sign-in (Quran Foundation) — `https://oauth2.quran.foundation/.well-known/openid-configuration`.
5. v1 restore bucket — `https://<R2_MIGRATION_PUBLIC_HOST>/health.txt` — keyword `ok`. The
   host is `R2_MIGRATION_PUBLIC_HOST` in `.env.local`. `health.txt` is a canary object; the
   restore blobs are keyed by an email hash, so no real key can be watched.

## Important

6. Content API — `https://api.quran.com/api/v4/chapters/1`
7. Top reciters — `https://<STORAGE_HOST>/stats/top-reciters.json` (only production 3.2.1 reads it; `qariah-main` dropped the Trending row on 2026-10-25)
8. Reciter photo — `https://<STORAGE_HOST>/reciters/maryam-amir/photo.jpg`
9. Privacy policy — `https://qariah.org/privacy` (both stores require it)
10. Support — `https://qariah.org/support`
11. Old share links — `https://app.qariah.app/reciter/maryam-amir` — add only after the
    redirect works (owner-actions item `share-redirect`). Expect a 301 to qariah.org.

Monitors 1, 2, 3, 7 and 8 share one R2 custom domain. If they fail together, suspect the
domain or R2, not the files.

Not monitored on purpose: PostHog, Sentry, App Store Connect, Play (they have status pages,
and the cloud triage card shows their failures), the root of `apis.quran.foundation` (it
answers 404 when healthy), and timestamps (only some reciters have them).
