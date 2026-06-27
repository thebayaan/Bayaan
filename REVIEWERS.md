# Qariah — reviewer build

This is a **private, reviewer-shareable** build of the Qariah mobile app (a women-reciter
Qur'an app; AGPL-3.0 fork of [thebayaan/Bayaan](https://github.com/thebayaan/Bayaan)). It is
meant to be **cloned, built, and actually used** by a small set of reviewers — with **no
dependency on any private Qariah backend** beyond a public read-only audio CDN.

> Not the public release. The eventual fully-public OSS tree is a separate mirror that ships a
> placeholder catalog. This reviewer build ships the **real bundled catalog** so the app works
> out of the box, and is therefore distributed **privately**.

## What works without any account

The core experience runs **fully anonymously** — no Qariah account, no Quran Foundation
account, no API keys:

- **Reciter catalog** — bundled in the app (`assets/data/catalog.json`). With
  `EXPO_PUBLIC_CATALOG_URL` left unset (the default in `.env.example`), the app reads this
  **local cached catalog** instead of fetching one from an external endpoint. No catalog
  server needed.
- **Audio** — streams from a **public read-only CDN** (the `server` URLs in the catalog).
  No account, no secret. (See "Self-hosting the audio" below to point it elsewhere.)
- **Qur'an text, translations, mushaf** — bundled (DigitalKhatt) + the public Quran content
  API. No account.

## What needs your own Quran Foundation client (optional)

**Sign-in and favorites-sync** are the only gated features. They use Quran Foundation OAuth,
which needs an OAuth **client id** (and today a client secret). This reviewer build ships **no
secret**, so sign-in is inert unless you register your own client. The app is designed to run
without ever signing in — skip it and everything else works.

To enable sign-in: request a client from `developers@quran.com` and set
`EXPO_PUBLIC_QF_CLIENT_ID` (+ secret, if a confidential client) in `.env.local`. See
`services/auth/config.ts`.

## Quick start

```bash
cp .env.example .env.local          # defaults are fine for anonymous use — no QF account needed
npm install                          # postinstall writes android/local.properties
npm run ios                          # or: npm run android
```

First iOS build runs `pod install` (~5 min cold). For an Android emulator + Metro, run
`adb reverse tcp:8081 tcp:8081` after install (the emulator's NAT can't reach the LAN host).

## Self-hosting the audio (optional)

The catalog's `server` / `image_url` fields point at Qariah's public CDN. To run entirely off
your own infrastructure: mirror the audio to your host and rewrite those fields in
`assets/data/catalog.json` (one find/replace of the CDN host), or set
`EXPO_PUBLIC_CATALOG_URL` to a catalog you host. No code change is required — the catalog is
plain data and the app reads whatever host it points at.

## What is NOT in this build

To keep the reviewer mirror clean, the following are stripped and live only in the private
workspace: internal strategy/planning docs, the divergence + tech-debt ledgers, and all ops
tooling that touches storage credentials, the CDN admin API, or the user database. You get the
full app source + the bundled catalog — everything needed to build and use it, nothing that
carries a secret.

## License

AGPL-3.0 (see `LICENSE`). Built on Bayaan; see `THIRD_PARTY_LICENSES.md` and `TRADEMARKS.md`.
