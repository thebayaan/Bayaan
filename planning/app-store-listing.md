# App Store Connect — listing metadata for Qariah v2

App Store Connect doesn't have a single canonical "listing on disk" format the way Google Play's `android/app/src/main/play/` directory does. This file is the source-of-truth copy for what Omar pastes into the App Store Connect web UI when submitting v2. Treat it as the iOS counterpart to `android/app/src/main/play/listings/en-US/`.

## Identifiers

- **Bundle ID:** `com.qariah.app`
- **Apple SKU:** TBD (must match the legacy Qariah v1 app's SKU if v2 replaces it in the same App Store record; new SKU if v2 ships as a fresh listing)
- **Primary category:** Reference
- **Secondary category:** Education
- **Content rating:** 4+
- **Age range:** 4+ (no objectionable content; no in-app purchases for v2.0)

## Localized strings (en-US)

### Name (max 30 chars)

```
Qariah — Female Reciters
```
(27 chars)

### Subtitle (max 30 chars)

```
The Qur'an, in her voice
```
(24 chars)

### Promotional Text (max 170 chars; can be edited without re-review)

```
A quiet, ad-free space to listen to the Qur'an in the voices of trained women reciters across multiple riwāyāt. Built for women, families, and learners.
```
(150 chars)

### Description (max 4000 chars)

```
Qariah is the first dedicated Qur'an audio app curated entirely from women reciters — a quiet, ad-free space for Muslim women, families, and learners who want to hear the Qur'an in voices like their own.

WHY QARIAH

• A library only of women reciters. Every recording in Qariah is by a trained female qariah, and the catalogue grows release after release.

• Multiple riwāyāt. Listen across Hafs an Asim, Warsh an Nafi', Qālūn an Nafi', and Sūsī an Abī ʿAmr — note the differences, feel each tradition.

• Truly ad-free. No banners, no interstitials, ever.

• Designed for women. Soft, modest, calm. No imagery of public performance, no marketing-driven UI — just the Qur'an.

WHAT'S INCLUDED

• A growing roster of women reciters, with full surahs in their primary riwāyah.

• Crisp audio streamed from a private CDN — works on slow connections.

• Background playback, lock-screen controls, and continue-where-you-left-off.

• Bookmark favorite reciters and surahs across devices when you sign in with your Quran.com / Quran Foundation account.

WHO IT'S FOR

• Muslim women looking to listen to recitation in voices that feel familiar.

• Mothers and teachers introducing daughters to recitation and tajwīd.

• Anyone who wants to broaden their listening beyond the male reciters who dominate every other Qur'an app.

PRIVACY

We don't show ads. We don't sell data. The only network calls Qariah makes are to fetch audio, sync your sign-in state with Quran Foundation (only if you choose to sign in), and report anonymous crash reports so we can fix bugs.

CONTACT

Questions, feedback, or a recording you'd like us to consider? Email support@qariah.app.

Qariah is a sister project of Bayaan (an open-source Qur'an app for male reciters) and inherits the same audio engine and design discipline.
```

### Keywords (max 100 chars; comma-separated)

```
quran,qur'an,recitation,women,female,reciter,qariah,islam,muslim,arabic,riwayah,hafs,warsh,qalun
```
(98 chars)

## URLs

| Field | Value |
|---|---|
| Marketing URL | https://qariah.app |
| Support URL | https://qariah.app/support |
| Privacy Policy URL | https://qariah.app/privacy |

## What's New (release notes; max 4000 chars)

```
Welcome to Qariah v2 — fully rebuilt.

• Four launch reciters: Zaynab Talha (Hafs), Muna Abdifatar Abdifarah (Hafs), Hajar Boussaq (Warsh), Safa Ghoulem (Qālūn + Sūsī).

• Sign in with your Quran Foundation account to keep favorites and last-played in sync across devices.

• Cleaner playback: lock-screen controls, background play, gapless surah-to-surah.

• Faster startup, much less battery drain than v1.

Thank you for listening.
```

## Screenshots

Same set as the Play Store `phone-screenshots/`, plus the iOS-specific sizes App Store requires:

| Device | Spec |
|---|---|
| iPhone 6.9" (16 Pro Max) | 1290 × 2796 px |
| iPhone 6.5" (14 Plus) | 1242 × 2688 px |
| iPad Pro 13" (M4) | 2064 × 2752 px |
| iPad Pro 12.9" (6th gen) | 2048 × 2732 px |

Two screenshots for each device size are required for the listing. Tablet sizes are optional but recommended for v2.x review parity.

## In-App Purchase / Subscription

None for v2.0. Qariah ships free, ad-free, no IAP.

## App Privacy (Apple's data-collection questionnaire)

- **Data linked to user (with sign-in):** identifier (Quran Foundation account ID), usage data (which reciter/surah they last played).
- **Data NOT linked to user:** crash reports (Sentry; anonymized).
- **Data NOT collected:** location, contacts, financial info, health, browsing history, payment info, photos, audio.

## Review notes (for Apple's reviewer)

> Qariah is a Qur'an audio app focused exclusively on women reciters — a feature gap in the existing App Store catalogue. Audio is streamed from our own CDN (`new.qariah-storage.xyz`); recitations are licensed directly from the reciters. Sign-in is optional and uses OAuth2 PKCE against Quran Foundation's standard auth server (oauth2.quran.foundation). No IAP. No ads.
>
> Tester credentials for the QF prelive auth flow are not required because the same app build can be tested without signing in (every feature works for unauthenticated users; sign-in is purely for cross-device sync of favorites/last-played).

## Pre-flight before submission

- [ ] Privacy Policy live at https://qariah.app/privacy
- [ ] Support page live at https://qariah.app/support
- [ ] Marketing site has at minimum a landing page at https://qariah.app
- [ ] Production QF credentials acquired (S5.4) — listing references real prod auth, not prelive
- [ ] App icon polished + matches the icon embedded in the build
- [ ] At least 2 screenshots per required device size, in the relevant Apple "device frame" if Apple still allows it
- [ ] Build uploaded via TestFlight (S5.6) and tested on at least one external device
