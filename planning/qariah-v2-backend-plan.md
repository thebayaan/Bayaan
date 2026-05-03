# Qariah v2 — Backend Plan

## Headline

**No backend.** Or close to it. Qariah v2's runtime depends on three external systems plus a static asset:

1. **Static `catalog.json`** in Qariah-owned object storage (Wasabi/S3/R2) — replaces api-v2's `/reciters`, `/recitations`, `/suwar` endpoints.
2. **QF Content API** (https://apis.quran.foundation/) — Quran text, translations, optionally tafsir. **Comes free with the Bayaan fork** — Bayaan already integrates this.
3. **QF OAuth + user-data API** — auth, plus per-user state sync (favorites, bookmarks, last-played, preferences).
4. **Audio CDN** — existing Qariah Wasabi bucket, unchanged.

**Decommissioned:** the existing api-v2 Nest backend (catalog endpoints, JWT issuance, social-login proxy, recitation-statistics). Sunset once v2 is in TestFlight and Flutter prod is past EOL.

## Catalog model

### Schema
**Adopt Bayaan's `data/reciters-fallback.json` shape directly.** No mapping layer. Qariah's catalog is structurally identical, just with female reciters and Qariah's audio URLs.

### Hosting
- **Live URL:** Qariah's existing Wasabi bucket. New file: `catalog.json` (versioned).
- **Bundled fallback:** `assets/data/catalog.json` in the app binary, refreshed on every release.
- **Cache invalidation:** version the URL (`catalog-v{version}.json`) or use ETag / cache-control headers.

### Authoring workflow (v2)
Hand-edit the JSON; commit + `aws s3 cp` to publish. Build a tiny CMS (Vite + JSON editor + publish button) as a fast-follow post-launch.

### Scalability
Static JSON is appropriate for Qariah's scale (~100 reciters). Breaking points are at ~10x size or when A/B testing / regional featuring becomes necessary — both v2.x+ problems. Mitigations available: split shell vs. detail JSON, lazy-load heavy metadata, gzip, range requests.

### Security
**v2 ships unprotected** — public CDN URLs, anyone can download. Matches Bayaan's stance. If scraping becomes a documented problem, v2.1 can add QF-OAuth-gated signed-URL issuance via a Cloudflare Worker (~200 lines, ~$5/mo).

## QF Content API integration

**No new work.** Bayaan already wires:
- `services/tafseer/TafseerApiService.ts` — Quran.com API (free, no auth).
- Bundled QPC Hafs JSON for the mushaf.
- `services/timestamps/TimestampFetchService.ts` — mp3quran.net (likely won't work for Qariah's reciters; see ayah timing section below).

Qariah inherits all of this. Only divergence: Qariah will set its own translation defaults and may add QF Content API calls if Bayaan doesn't already cover something we need.

## QF OAuth + user-state API integration

**Verdict (from research):** QF's user-data API surface is rich and typed. Map Qariah's domain onto QF's resources:

| Qariah concept | QF mapping |
|---|---|
| Favorites (the one default list) | `collection.__default__` + `bookmark.create` |
| Named bookmark lists | User-created `collections` + bookmarks |
| Last-played track | `reading_session` create/update |
| Playback preferences (default reciter, theme, etc.) | `preferences` add/update |
| Reciter-level state (non-verse-anchored, e.g., "favorite reciter") | `preferences` with JSON-string value |
| Notes (deferred to v2.x) | Native `notes` (10k-char body anchored to verse range) |
| Colored highlights (deferred to v2.x) | Bookmarks in dedicated collection (loses color metadata; acceptable for v2.x) |

### OAuth flow
- OAuth2 PKCE
- 1-hour access tokens, refresh via `offline_access`
- Scopes: `openid offline_access user collection content post.read comment.read` (matches existing api-v2 scopes; tune as needed for the user-data writes Qariah needs)

### Credentials
- **v2 development:** reuse the existing dev `client_id`/`client_secret` from api-v2's `qf.config.ts`. No new request needed.
- **Before v2 ships to App Store:** request fresh prod credentials by emailing `developers@quran.com`. Reference Qariah's existing relationship. This is the long-pole — start the email thread early in Sprint 5 at the latest.

### Implementation pattern
- `services/auth/` — token store, login flow, refresh, callback handler
- `services/userState/` — typed wrapper with offline write queue and last-write-wins conflict handling
- Local SQLite write-through cache so the app works offline and syncs opportunistically

## Ayah timing

mp3quran.net's timing data is reciter-specific and Qariah's female-reciter catalog likely has zero overlap with mp3quran.net's reciters.

**v2 launch:** ship with timing data for the one reciter who already has it. Validates the follow-along codepath. All other reciters gracefully degrade to "no follow-along highlight" — Bayaan's UI handles this.

**v2.x:** stand up a forced-alignment pipeline (aeneas or similar + manual review) to backfill timing reciter-by-reciter. Real feature investment, but deferrable.

## Analytics

PostHog client-side, separate Qariah project (own DSN, own dashboards). Schema-consistent with Bayaan's events where features overlap (e.g., `playback_started`, `surah_completed`). Free tier covers v2 launch volumes.

## Migration from Flutter prod

- Same QF identity (Flutter prod app already uses QF OAuth via api-v2)
- v2 first-launch sign-in flow seeds local DB from QF user-store
- One-time export from api-v2 for any user-state that lives there (favorites that pre-date the QF sync)
- Half-day implementation
- Don't shut down api-v2 until Flutter prod is past EOL

## Decommission timeline

| Milestone | api-v2 status |
|---|---|
| Sprint 0–4 development | Active (still serving Flutter prod) |
| Sprint 5 (TestFlight) | Marked deprecated in planning docs |
| v2 GA (App Store) | Read-only mode (write paths removed) |
| Flutter prod past EOL | Decommissioned (stop the deployment) |
