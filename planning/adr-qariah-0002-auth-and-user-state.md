# ADR-Qariah-0002: Auth via QF OAuth, user state via QF user-data API

**Date:** 2026-05-03
**Status:** Accepted

## Context

Qariah needs:
1. **Auth identity** for users (clean migration path from the Flutter prod app, which already uses QF OAuth via api-v2).
2. **User-state sync** (favorites, bookmarks, last-played, preferences) — primary value is **restore-on-reinstall**, not cross-device sync.

Bayaan ships with no auth and no sync (everything local). This is a Qariah-specific divergence.

## Decision

### Auth: QF OAuth2 PKCE, integrated directly into the mobile app

- No backend proxy. App talks to `oauth2.quran.foundation` directly using PKCE.
- Reuse the existing dev `client_id`/`client_secret` from api-v2 for Sprint 0–4 development.
- Request fresh production credentials before App Store submission by emailing `developers@quran.com`.
- Scopes: `openid offline_access user collection content post.read comment.read` (matches existing api-v2; tune as needed).
- Tokens persist in encrypted secure storage (Expo SecureStore or Keychain).
- Refresh handler runs proactively at 50-min mark (tokens expire at 60).

### User state: QF user-data API as sync backend

Research verdict: QF's user-data API is **constrained but well-modeled** — typed resources for collections, bookmarks, reading sessions, preferences, notes. Map Qariah's domain onto QF's resources:

| Qariah concept | QF resource | Notes |
|---|---|---|
| Favorites (single default list) | `collection.__default__` + `bookmark.create` | Clean fit |
| Named bookmark lists | User-created `collections` + bookmarks | Clean fit |
| Last-played track | `reading_session` create/update | Clean fit (QF semantically tracks listening position) |
| Playback / reciter / theme prefs | `preferences` add/update (key-value) | Clean fit |
| Reciter-level state (non-verse-anchored) | `preferences` with JSON-string value | Workable shoehorn |
| Notes (deferred to v2.x) | Native `notes` (10k-char body) | Clean fit when un-hidden |
| Colored highlights (deferred to v2.x) | Bookmarks in `qariah:highlights` collection | Loses color metadata; acceptable for v2.x |

### Implementation

- `services/auth/` — Qariah-only directory. PKCE OAuth client, token store, login screen, callback handler, refresh handler.
- `services/userState/` — Qariah-only directory. Typed wrapper over QF endpoints. Local SQLite write-through cache. Offline write queue. Last-write-wins conflict handling.
- Optional upstream PR: Bayaan build-config flag that turns on QF auth and sync (low priority — only if it's clean to PR).

## Consequences

### Positive
- **Restore-on-reinstall works** the day v2 launches.
- **Clean migration** for Flutter prod users — same QF identity, same data.
- **Zero backend.** No Nest, no Postgres, no JWT issuance.
- **Cross-device sync is free** as a secondary benefit of QF being the sync layer.

### Negative
- **Locked into QF's schema and roadmap.** If QF changes their resource model, Qariah's sync layer needs updating.
- **Rate limits are undocumented.** Will need empirical testing during Sprint 4.
- **Notes and colored highlights are deferred** — QF's resource model fits the simple cases cleanly but loses color metadata for highlights. v2.x re-evaluation when those features un-hide.
- **Credential approval is the long-pole** for prod launch — start the email thread early.

### Mitigations
- If a future feature genuinely doesn't fit QF's schema: fall back to a Cloudflare Worker + KV (~2–3 days, ~$5/mo) for that specific resource.
- If rate limits become a problem: client-side write coalescing + exponential-backoff retry already in the offline queue design.

## Related sources

- [QF OAuth2 Scopes](https://api-docs.quran.foundation/docs/user_related_apis_versioned/scopes/)
- [QF User-related APIs index](https://api-docs.quran.foundation/docs/user_related_apis_versioned/user-related-apis)
- [QF User APIs OAuth quickstart](https://api-docs.quran.foundation/docs/tutorials/oidc/user-apis-quickstart/)
- [QF PKCE tutorial](https://api-docs.quran.foundation/docs/tutorials/oidc/getting-started-with-oauth2/)
- [QF Add collection bookmark](https://api-docs.quran.foundation/docs/user_related_apis_versioned/add-collection-bookmark)
- [QF Add or update preference](https://api-docs.quran.foundation/docs/user_related_apis_versioned/1.0.0/add-or-update-preference/)
- Existing api-v2 QF integration: `~/claude/quran-core/api-v2/apps/app/src/config/qf.config.ts` (reference)
