# Sprint 11 — Concierge restore list (non-QF social-auth users)

**Generated:** 2026-05-13
**Source:** prod MongoDB read-only query (see `scripts/sprint11-concierge-query.ts`)
**Decision:** OQ-6 (a) — pure concierge for the 7 non-QF social-auth users. No Apple/Google/FB SDKs in Sprint 11. Manual import via Settings → Your Data is the path.

## Why these users can't auto-restore

The 99.6% of active v1 users (1,566 of 1,573) signed in via QF (Quran Foundation OAuth at quran.com). When they sign in to v2 via QF OAuth, QF returns the same email they used to sign up. The migration extractor used `sha256(normalize(email))` as the R2 primary key — so the match is automatic.

The 7 users below signed in via Apple / Google / Facebook directly (NOT through QF). Sprint 11 does not integrate any of those provider SDKs (would cost 3–5 days for users representing 0.4% of the active set). Result: these users cannot match their R2 record via sign-in.

They CAN still recover their data via:
1. Reaching out to support (proactive outreach below)
2. Settings → Your Data → Import (we send them their pre-extracted JSON)

## The 7 users

| Provider | Favs | Email | Name | Legacy ID | R2 key (truncated hash) |
|---|---|---|---|---|---|
| Apple | 1 | `n2pz86jspk@privaterelay.appleid.com` | Maryam Amir | `640f45d2467df8b35ac59cb0` | `8836f873e0798955...` |
| Apple | 1 | `th8nstyjzr@privaterelay.appleid.com` | Amer Abbas | `64106597467df8b35ac6fe4b` | `bf5b987b20b273fc...` |
| Google | 2 | `onesanah@gmail.com` | Sanah Khan | `641e14a8467df8b35adb3e26` | `918422e9dddaa1ff...` |
| Google | 1 | `marylinprince.59198@gmail.com` | Marylin Prince | `65f87c656e9e7730665b8837` | `a17d0e328548cfc8...` |
| FB | 4 | `yayaibrahim13@yahoo.com` | Yahia Ibrahim | `671399a8230a144d1a30b00f` | `22dbbece5957f886...` |
| Apple | 3 | `yahiaibrahim31@gmail.com` | Yahia Ibrahim | `67139a2e230a144d1a30b04a` | `872a22890afc5dec...` |
| Google | 3 | `shady.m.sherif88@gmail.com` | Shady Sherif | `67e1603067b6e3a0fe360a43` | `eb93483719046fe8...` |

**Status (2026-05-13, owner-confirmed):**
- 6 of the 7 are **internal test accounts** — no outreach needed:
  - Yahia Ibrahim (both FB + Apple entries)
  - Shady Sherif
  - Sanah Khan
  - Maryam Amir (founder's account, sharing the namesake reciter's name)
  - Amer Abbas
- **1 real user: Marylin Prince** (`marylinprince.59198@gmail.com`, 1 favorite, Google sign-in) — defer outreach until the team is ready. Use the template below when outreach is initiated. Her R2 by-legacy-id key is `https://pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev/migrations/v1/by-legacy-id/65f87c656e9e7730665b8837.json`.

**General notes:**
- Apple privaterelay emails forward to the user's real inbox — reaching out works.
- The two `Yahia Ibrahim` entries are the same user — created two accounts on different providers. Both are test accounts so the merge concern is moot for now.

## Outreach template

> Subject: Your Qariah favorites — moving with you to the new app
>
> Salaam {first_name},
>
> We migrated your Qariah favorites to the new Qariah v2 app. Because you signed in to the original app with {Apple / Google / Facebook}, automatic restore isn't supported in this release. Your data is safe and we can restore it for you in a few seconds:
>
> 1. Install the new Qariah from TestFlight: {link}
> 2. Reply to this email and we'll send you a backup file.
> 3. In the new app, go to Settings → Your Data → Import, and pick the file.
>
> The file contains your {N} favorites from the original app. Once imported they'll sync to your new account.
>
> If you have any trouble, hit reply and we'll handle it.
>
> — Qariah team

## Concierge fulfillment

For each user, the backup file is:

```
https://pub-df67a0b98f1544aa8e8ba5530478dbd4.r2.dev/migrations/v1/by-legacy-id/{legacyId}.json
```

Or download via S3-compatible client by-legacy-id key (private credentials via `.env.db`).

Once the user replies "yes please," forward the JSON as an attachment or share-link. The Import flow in Sprint 11's Settings → Your Data validates against `QariahUserStateV1Schema` before merging.

## When this list expires

This list is a Sprint 11 snapshot. If new non-QF users register before Sprint 11 launches (unlikely — Apple/Google/FB sign-in is currently broken/disabled in the inherited Bayaan code), re-run `scripts/sprint11-concierge-query.ts` before outreach.
