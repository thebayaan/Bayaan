# Qariah — Privacy Policy (recommended rewrite)

> **TEMPLATE / RECOMMENDATION — NOT LEGAL ADVICE.** This is a drafting starting
> point written to match Qariah v2's **actual** data practices as verified in the
> codebase (see the "Why this rewrite" section at the bottom). Have qualified counsel
> review before publishing.
> **Published** at the URL the in-app link points to (`branding.privacyUrl` →
> **`https://qariah.org/privacy`**) since 2026-06-08. The site's source is the private repo
> `Qariah/qariah-landingpage` (`client/src/pages/privacy.tsx`; the "Last updated" line is in
> `client/src/locales/{en,ar,fr,id}.ts`). Keep this file, `privacy-policy-PUBLISH.md` and the site
> the same: a change here needs a PR there (2026-10-21: Qariah/qariah-landingpage#5).
>
> **Aligned with the live Terms of Service** (qariah.org/terms): same operator name
> ("Qariah"), the same 13+ age framing, and the same contact (info@qariah.org). The
> app-side items the old draft flagged are now implemented (analytics opt-out toggle,
> removed unused microphone/photo permissions, corrected in-build privacy URL) — see the
> status list at the bottom.

**Effective date:** April 1, 2022
**Last updated:** November 7, 2026

## 1. Overview

Qariah ("Qariah", "we", "us") is a free mobile app for listening to and reading the
Holy Qur'an, with a focus on women reciters. This policy explains what information the
app collects, how we use it, who we share it with, and the choices you have. By using
Qariah you agree to this policy.

The app is operated by Qariah. Questions:
**info@qariah.org**.

## 2. The short version

- You can use most of Qariah **without an account**.
- We collect **anonymous usage analytics** and **crash/performance diagnostics** to keep
  the app working. These are tied to a random device ID, **not** to your name or email.
- If you **sign in** (with your Quran Foundation account), we sync your favorites,
  reading position, bookmarks, collections, and private notes so they follow you across
  devices.
- If you choose to **publish a reflection**, it is posted **publicly** to QuranReflect
  under your name.
- We **do not sell your data**, **do not use advertising IDs**, and **do not show ads**.
- Most of your data lives **only on your device** unless you sign in or publish.
- **Notifications are optional.** You choose which ones you get, and the app creates them
  on your device.

## 3. Information you provide

**Account information (only if you sign in).** Sign-in is optional and handled by the
**Quran Foundation** using a secure OAuth flow — we never see or store your password.
When you sign in, we receive from Quran Foundation your **email address, first and last
name, and a stable account identifier**. These are used to identify your account, sync
your data, and (one time) help restore your favorites from the original Qariah app.

**Content you create.** Notes, favorites, bookmarks, collections, and reflections you
create in the app (see Sections 6–7).

## 4. Information collected automatically

**Usage analytics (PostHog).** To understand how the app is used and what to improve,
we collect anonymous product-usage events — for example, that a recitation was played,
a mushaf page was opened, a search was run, or a download started — along with content
identifiers (such as surah, reciter, and narration), aggregate session metrics, and
basic device characteristics (such as the device model, OS version, and memory size).
These events are associated with a **random, app-generated device identifier**, not with
your name, email, or account. We do **not** attach personally identifying information to
analytics events. Analytics are processed by PostHog (US region, `us.i.posthog.com`).

**Crash and performance diagnostics (Sentry).** To detect and fix crashes, freezes, and
slow startups, we collect crash reports and performance diagnostics, which may include:
error stack traces, the app version, basic device characteristics (model, OS version,
available memory and storage, CPU architecture), and app-startup timing breadcrumbs.
Diagnostics events that occur during development are discarded. If you are signed in, a
**pseudonymous account identifier** (not your email or name) may be attached to crash
reports to help us correlate an issue to an affected account.

**On-error session replay (masked).** In some builds we capture a short, **fully masked**
replay of the moments leading up to a crash (all text, images, and graphics are masked
out, so the content of what you were viewing is not captured) to help us reproduce the
problem. Replays are only kept when an error occurs.

**Diagnostics mode.** From time to time we may remotely enable an enhanced diagnostics
mode for a sample of sessions to investigate a specific problem (for example, app hangs).
When active, it adds extra technical breadcrumbs — JavaScript-thread stall timing,
network request timing (with query strings stripped to remove any tokens), screen-name
navigation events, and device hardware characteristics. It does not collect the contents
of your screens or your personal data.

**Notification and feature-test events.** If the app shows you notifications, we record
anonymous events about them: whether you allowed notifications, which types are turned on,
and when a notification is scheduled or opened. We sometimes test a feature with part of
our users before everyone gets it. For example, for a period a small, randomly chosen share
of users does not get the new notifications, so that we can measure whether they help. Your
group is chosen at random, kept on your device, and tied only to the random device
identifier above, not to your name or account. With analytics turned off, these events are
not sent, and a new install is not placed in a test group.

## 5. How we use information

We use the information above to: provide and operate the app; remember your preferences
and where you left off; sync your data across devices when you sign in; detect, diagnose,
and fix crashes and performance problems; understand aggregate usage to prioritize
improvements; and protect the security and integrity of the service. We do not use your
information for advertising and we do not sell it.

## 6. Data we sync when you are signed in

When you are signed in, the following are stored in your **Quran Foundation** account so
they're available across your devices:

- **Preferences** — e.g. your favorite reciters, default reciter, default narration, and
  theme.
- **Reading position / sessions** — the reciter, surah, and ayah you last read or played,
  so you can resume.
- **Bookmarks** — the verses you bookmark and the collections they belong to.
- **Collections** — collection names you create.
- **Private notes** — the text of notes you write and the verses they're attached to.
  Notes are private to your account unless you choose to publish them (Section 7).

When you are **not** signed in, this information stays only on your device (Section 8).

## 7. Community reflections (QuranReflect)

Qariah can show community reflections on a verse, sourced from **QuranReflect**, a Quran
Foundation community platform. Reading reflections does **not** require an account and
does not reveal your identity.

If you choose to **publish** one of your notes as a reflection, its **text and the verse
it refers to are posted publicly** to QuranReflect, attributed to your account name. You
can unpublish (delete) a reflection you posted. Likes and comments you make on reflections
are also sent to QuranReflect under your account. Content on QuranReflect is also governed
by Quran Foundation's terms and privacy policy.

## 8. Data stored only on your device

Much of your data is **local-first** and never leaves your device unless you sign in or
publish. This includes (depending on use) your playback state and queue, recently played
items, downloaded recitations (stored in the app's storage and removed when you uninstall),
playlists, on-device verse annotations and adhkar history, and local app settings. Your
notification choices, the list of recitations the app has already told you about, and the
information that Home Screen widgets show (such as what you last listened to or read) also
stay on your device. Sign-in tokens are kept in the device's secure storage (iOS Keychain / Android encrypted
storage).

## 9. Restoring from the original Qariah app

If you used the original Qariah app and sign in, we offer a one-time restore of your
favorites. To find your prior data we compute a one-way hash of your email address and use
it to look up a stored file of your previous favorites (favorite reciters and surahs). The
restore is optional — you confirm it in the app — and runs once per device. The lookup
file contains only non-sensitive favorites data.

## 10. Service providers and third parties

We share information only with the service providers needed to run the app:

| Provider | Purpose | What is shared |
|---|---|---|
| **Quran Foundation** | Sign-in and account data sync | Your account info (email, name, identifier) and the synced data in Section 6 |
| **QuranReflect** (Quran Foundation) | Community reflections | Reflections you publish, plus likes/comments; reads are anonymous |
| **PostHog** (US) | Product usage analytics | Anonymous device ID + usage events + basic device characteristics (no name/email) |
| **Sentry** | Crash & performance diagnostics | Crash/diagnostic data, device characteristics, masked on-error replay, pseudonymous account ID |
| **Cloudflare** | Hosting/CDN for the reciter catalog, photos, and audio | Standard network request data (e.g. IP address) when fetching content |

We do not sell your personal information, and we do not share it for advertising. We may
disclose information if required by law or to protect the rights, safety, and security of
our users and the service.

## 11. Data retention

We keep account and synced data for as long as your account is active. Analytics and
diagnostics data are retained for a limited period for the purposes described above and
then deleted or aggregated. Data stored only on your device remains until you delete it or
uninstall the app. You can delete your account and associated Quran Foundation data through
your Quran Foundation account; contact us at info@qariah.org if you need help.

## 12. Your choices and rights

- **Use without an account.** Most features work signed out.
- **Sign out.** You can sign out at any time in Settings, which removes your sign-in
  tokens from the device.
- **Account & synced data.** You can view, change, or delete your account data through
  Quran Foundation, or contact us at info@qariah.org.
- **Reflections.** Publishing is always your choice, and you can unpublish.
- **Analytics.** You can turn off anonymous usage analytics at any time in
  **Settings → Privacy** ("Share anonymous usage data"). Turning it off stops the app from
  sending analytics events.
- Depending on where you live, you may have additional rights (access, correction,
  deletion, portability). Contact info@qariah.org to exercise them.

## 13. Security

Sign-in tokens are stored in the device's secure storage, and network traffic uses
encrypted connections (HTTPS). No method of transmission or storage is 100% secure, but we
use commercially reasonable measures to protect your information.

## 14. Children's privacy

Consistent with our Terms of Service, the app is intended for users **at least 13 years
old**; if you are under 13 you may use it only with the involvement and consent of a parent
or legal guardian. We do not knowingly collect personal information from children under 13.
If you believe a child under 13 has provided personal information, contact us at
info@qariah.org and we will delete it. Parents and guardians are encouraged to supervise
children's use of the app.

## 15. Permissions

The app requests only the permissions it needs:

- **Notifications** — to show audio playback controls while a recitation plays in the
  background, and, if you allow them, to send the notifications you choose in Settings →
  Notifications: new recitations from reciters you follow, new recitations, a Friday
  Al-Kahf reminder, a reminder to continue listening, and news about new app features.
  These notifications are created on your device. We do not use a push-notification
  service and do not receive a device push token.
- **Background refresh** — to check for new recitations, the app may run briefly in the
  background, at most about twice a day (your phone's system decides when). It downloads
  Qariah's public recitation catalog; the request carries no account or personal
  information.
- **Audio/media access** — to play and download recitations.

The app does **not** use the camera, does **not** record from the microphone, and does
**not** collect an advertising identifier.

## 16. International users

Your information may be processed in the United States and other countries where we or our
service providers operate, which may have different data-protection laws than your country.

## 17. Changes to this policy

We may update this policy from time to time. We will update the "Last updated" date and,
for material changes, provide notice in the app or on this page. Your continued use after
changes take effect constitutes acceptance.

## 18. Contact

Questions or requests about this policy: **info@qariah.org**.

---

## Why this rewrite — change-map vs. the 2022 policy

The current policy (effective **2022-01-24**, the generic "Free app / Maryam Amir"
generator template) is **materially inaccurate for Qariah v2** (the Bayaan-based rebuild).
Specific corrections:

| Old policy says | Reality in v2 (evidence) | Fix |
|---|---|---|
| "in a case of an error in the app, data and information (through third-party products) is **not** collected" | **Sentry** crash/diagnostics reporting is active (`app/_layout.tsx` `Sentry.init`), including device characteristics, boot breadcrumbs, and masked on-error replay. | New §4 "Crash and performance diagnostics." |
| Silent on analytics | **PostHog** analytics capture usage events tied to a random device ID (`services/analytics/*`, host `us.i.posthog.com`). | New §4 "Usage analytics." |
| "personally identifiable information is not required to be provided" (implies none collected) | True for browsing, but **sign-in collects email + name + account id** from Quran Foundation (`services/userState/qfUserInfo.ts`) and syncs user data. | New §3 + §6. |
| "third parties do not have access to their Personal Information" | Signed-in data is **stored in Quran Foundation**; published reflections go **publicly to QuranReflect**; crash/analytics go to Sentry/PostHog. | New §10 provider table + §7. |
| Cookies section (browser cookies) | Not relevant to a native mobile app. | Removed; replaced with mobile-accurate sections. |
| No mention of community content | v2 publishes reflections **publicly** to QuranReflect. | New §7. |
| No mention of on-device data | v2 is local-first for much data. | New §8. |
| No mention of v1 restore | v2 looks up prior favorites via a **hash of your email** from public storage. | New §9. |
| Effective 2022-01-24 | Stale. | Update effective/last-updated dates. |

## Status of the app-side items (Sprint 32)

The app-side items the policy depends on have now been addressed in code:

1. **Analytics opt-out — ✅ implemented.** Added a **Settings → Privacy → "Share anonymous
   usage data"** toggle (persisted; default on) that calls PostHog `optIn()/optOut()` and
   gates event capture (`store/analyticsConsentStore.ts`, `services/analytics/AnalyticsService.ts`,
   Settings screen). §12 now describes it accurately. Built generically and proposed upstream
   to Bayaan.
2. **iOS microphone string + Android RECORD_AUDIO — ✅ removed.** `expo-audio` is now configured
   `microphonePermission: false`; the hardcoded `NSMicrophoneUsageDescription` and the manifest
   `RECORD_AUDIO` are gone (the app is playback-only). §15 is accurate.
3. **Photo-library iOS strings — ✅ removed.** `NSPhotoLibraryUsageDescription` /
   `NSPhotoLibraryAddUsageDescription` deleted from `Info.plist` (stale since `expo-media-library`
   was removed in Sprint 23; nothing re-adds them).
4. **In-build privacy URL — ✅ corrected.** `Info.plist` `NSPrivacyPolicyURL` was the stale
   `https://qariah.app/privacy`; fixed to `https://qariah.org/privacy` (matches `branding.privacyUrl`).
5. **v1 restore lookup (§9) — acknowledged, unchanged.** Favorites are fetched from a **public**
   bucket keyed by `sha256(email)`; the data is non-sensitive (favorite reciter/surah IDs).
   Optional future hardening: move the lookup behind an authenticated endpoint.

## 2026-10-21 update: notifications (Sprint 48, app 3.2.2)

The Sprint 48 local notifications changed what the app does, so the policy changed in four
places: the short version, §4 (notification events and the feature test: PostHog flag
`local_notifications_holdout`, 15% holdout), §8 (notification choices, the announced-recitation
list and the widget data stay on the device) and §15 (the notification types, no push token, and
the background refresh, `expo-background-task` with a 12 h minimum interval). Site PR:
Qariah/qariah-landingpage#5.
