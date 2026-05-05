# Qariah v2 user-state backend — options + recommendation

**Date:** 2026-05-05
**Author:** Sprint 5 mid-sprint deep-dive (commissioned after S5.1 found that QF user-data API can't serve as a Qariah KV store).
**Supersedes (in part):** `planning/adr-qariah-0003-user-state-backend.md` § "Open questions" — those questions are now answered.
**Decision needed before:** Sprint 6 kickoff.

---

## What "user state" actually means in Qariah v2

Five concrete pieces of state the app needs to persist (and ideally sync across devices):

| State | Used for | Currently in v2 code |
|---|---|---|
| **Favorite reciters** | "Favorites" tab | `useFavoriteRecitersStore` (zustand persist + AsyncStorage `player-favorite-reciters-storage`) |
| **Recently played / last-played track** | "Continue listening" hero | `useRecentlyPlayedStore` (zustand persist + AsyncStorage `player-recently-played-storage`) |
| **Theme** | Light/dark/auto | `themeStore` (zustand) |
| **Default reciter** | First-launch + sign-in seeding | not implemented; planned as a Settings option |
| **Default rewayah** | Same as default reciter | not implemented; planned |

Two additional pieces inherited from Bayaan upstream that we'd lose if we drop the QF integration entirely:
- Bookmarks (Quran-position bookmarks; ayah/juz/page/surah)
- Reading position (chapter+verse)

---

## What the **existing production implementation** actually does (investigated 2026-05-05)

### v1 Flutter app (currently shipping, `~/gemini/qariah/Qariah-mobile-app`)

- **All user state is local-only**, persisted to Flutter `SharedPreferences`.
  - Favorites: single `PreferenceUtils.favorites` key holds a JSON array of typed objects (`{type: "UsersEntity"|"SurahEntity"|"RecitationsEntity", data: {...}}`). `lib/utils/preference_utils.dart`, `lib/repositories/favorites_repository.dart`.
  - Player settings (bgVideo, repeat, textMode): `PreferenceUtils.playerSettings`.
  - Auth tokens: `PreferenceUtils.JWTToken`, `PreferenceUtils.UserToken`.
- **No QF OAuth**. v1 has its own social-login flow (`/auth/local/social-*` against api-v3) — Google/Apple/email register+login, no Quran Foundation involvement.
- **api-v3 calls are read-only catalog**: `GET /reciters`, `GET /recitations`, `GET /suwar`. Plus a single write: `POST /recitation-statistics` for play-count tracking. No favorites/preferences sync.
- **No theme persistence** — the app is hardcoded to `CustomTheme.lightTheme`. No dark mode, no user choice.
- **No "default reciter" or "default rewayah"** — users select per-session.
- **Cross-device sync: zero.** Reinstalling loses everything.

**Key insight:** The shipping app today doesn't do server-side user-state sync at all. The user-facing pitch for "sync across devices" is brand-new in v2.

### api-v3 backend (`https://api.v3.qariah.app/api`)

Live probes against the public `Api-Access-Token: Qariah-APP` header confirm:

- **It is a read-only catalog API.** All probed user-state paths return 404:
  - `/api/preferences` → 404
  - `/api/user/preferences` → 404
  - `/api/user`, `/api/me` → 404
  - `/api/favorites`, `/api/user/favorites` → 404
  - `/api/reading-sessions`, `/api/user/reading-sessions` → 404
  - `/api/docs`, `/api/swagger`, `/api/openapi.json` → 404
- Documented working endpoints: `/api/reciters`, `/api/reciters/{id}/recitations`, `/api/recitations`, `/api/suwar`. All read-only catalog data.
- Single write endpoint: `/api/recitation-statistics` (anonymous play-count tracking; no user-binding).
- `Qariah-APP` is a static, public, shared token — not per-user. Every Qariah install presents the same token. Suitable only for catalog reads.

**Key insight:** api-v3 is not "the Qariah backend" in any meaningful sense for user state. It's a catalog server. To use it for user state, we'd be **building a new backend service** that happens to share the api-v3 hostname.

### quran-core RN attempt (archived `~/claude/quran-core-archived-sprint-10/apps/qariah/src`)

This was the previous (now-archived) RN rewrite. It planned a hybrid model:

- **QF OAuth for auth**, with Qariah's backend exchanging the QF code for an app-issued JWT (the QF refresh token never reaches the client). `apps/qariah/src/auth/qfOAuth.ts`, `apps/qariah/src/stores/authStore.ts:12-15` — explicit note: "The Qariah backend manages the Quran Foundation refresh token server-side."
- **Favorites via `/api/favourites` on api-v3** — `apps/qariah/src/stores/favoritesStore.ts:84` references `GET /api/favourites`, with `POST /api/favourites` and `DELETE /api/favourites/{targetId}`.

But the live API returns 404 for `/api/favourites` (with or without trailing slash) when probed today. Two possible explanations:

1. The endpoint was never deployed — quran-core's RN code is a planning artifact that never ran end-to-end against prod.
2. The endpoint was deployed during sprint 0-10 development but later torn down when quran-core was archived.

Either way, **this code did not exercise a live `/api/favourites` endpoint at any sustained scale**. We can't treat it as evidence of a working production system.

quran-core also planned but did NOT build:
- User preferences endpoint (theme, default reciter, default rewayah, last-played position).
- Reading-session tracking.
- Player state sync (queue, current position).

What it DID build and exercise end-to-end:
- QF OAuth login flow (code exchange via Qariah's backend → app-issued JWT).
- Mushaf reading position (local-only, AsyncStorage).
- The `/api/favourites` calls *probably* worked at some point (the code is too detailed to be pure speculation), but no live evidence today.

**Key insight:** "Use the existing api-v3 backend for user state" is what quran-core's archived plan said. The investigation reveals that's a fiction — api-v3 today does not expose user-state endpoints, and the quran-core code referencing `/api/favourites` cannot be verified as having ever worked. **There is no existing production user-state backend to reuse.**

---

## The four options, evaluated against this reality

For each: what it does, what user state it covers, what the migration path looks like for current v1 users, and the honest cost.

### Option A — Local-only, no server sync

**What it does:** Same model as v1 today. Zustand persist + AsyncStorage on device. No backend involvement at all. QF auth still works for sign-in identity (and analytics user-id), but tokens are unused for state.

**Coverage:**
- ✅ All five state types (favorites, last-played, theme, default reciter, default rewayah) just stay in zustand persist.
- ❌ Cross-device sync: none.
- ❌ Reinstall recovery: none. User loses state on any device wipe / fresh install.

**Migration path for v1 users:**
- v1 → v2 first launch reads SharedPreferences (Flutter) or AsyncStorage if v1 happened to use it. Flutter SharedPreferences is platform-native (iOS NSUserDefaults / Android SharedPreferences) and is **not** accessible from RN AsyncStorage by default.
- Honest answer: v1 favorites are likely lost in the v1→v2 transition unless we write a one-time native bridge to read iOS NSUserDefaults / Android SharedPreferences and seed v2's zustand store.
- That bridge is ~1-2 days of work but feasible (`expo-modules` can write a native module that reads platform prefs).

**Engineering cost:**
- Sprint 4's `services/userState/` becomes dead code — delete or refactor as Sprint 6 cleanup. ~1 day to delete cleanly.
- Native-bridge migration shim (if we want v1 users to keep their state): ~1-2 days.
- Total: ~2-3 days.

**Pros:**
- Cheapest by far. Ships immediately.
- Zero new backend ops surface.
- Privacy story: "we don't sync your data to any server." Real, defensible.

**Cons:**
- Loses the "restore on reinstall" pitch entirely. Major v2 differentiator gone.
- For multi-device users (iPhone + iPad + Android), each device starts blank.

### Option B — QF user-data API

**What it does:** What Sprint 4 attempted. Auth via QF OAuth, all user state via QF's `/preferences`, `/reading-sessions`, `/collections`, `/bookmarks`, `/notes` endpoints.

**Coverage (per S5.1 investigation):**
- ✅ Theme (`theme.type ∈ {auto, light, sepia, dark}`).
- ⚠️ Last-played: only chapter+verse via `reading_session`. Loses reciter context. Singleton (not per-reciter history).
- ❌ Favorite reciters: no QF resource models a reciter-favorite. Bookmarks are Quran positions; collections are named buckets for Quran-position bookmarks.
- ❌ Default reciter: `audio.reciter` exists but expects QF's integer reciter ID. Qariah's 4 female reciters aren't in QF's catalog → no integer ID exists.
- ❌ Default rewayah: no QF concept (closest is `mushafId 1-19` which is mushaf rendering, not qira'at).

**Migration path for v1 users:**
- No path. v1 users have local-only state. v2 with QF requires sign-in. First launch would offer a one-time "import local state into QF" flow — but only theme has a clean QF home; the other 80% of state has nowhere to go.
- v1 favorites + last-played would be silently dropped during sign-in.

**Engineering cost:**
- Sprint 4's plumbing already exists. The remaining work is figuring out which 20% of Qariah state actually fits QF's schemas + writing the explicit "we lose these on sign-in" UI.
- ~3-5 days, with significant product-side scope reduction.

**Pros:**
- Reuses QF auth for everything. No new backend ops.
- "Sync across devices" works for the parts we can map.

**Cons:**
- 80% of Qariah state has no QF home. The pitch "sync your favorites across devices" is a lie unless we lie about what favorites means (or only sync theme).
- Hard product compromise: either redefine "favorites" as "Quran-position bookmarks" (changes the v2 product), or ship cross-device sync that only covers theme.
- Permanent dependence on QF's roadmap. If QF deprecates or changes a resource, Qariah breaks.

### Option C — Hybrid: QF auth + Qariah-owned backend for state

**What it does:** Use QF OAuth for sign-in (free, working today). Build out api-v3 (or a new microservice) with Qariah-shaped user-state endpoints. Optionally use QF's `reading_session` for chapter+verse continue-reading (since that maps cleanly).

**Coverage:**
- ✅ All five state types — Qariah-owned endpoints can match Qariah's data model exactly.
- ✅ Cross-device sync via the Qariah backend.
- ✅ QF identity ties Qariah accounts to a real verified user.

**Migration path for v1 users:**
- v1 users are not on QF (v1 uses social login). v1 → v2 means: open v2, see "Sign in with Quran Foundation" prompt, optionally sign in.
- Local-state migration shim runs on first sign-in: read v1 SharedPreferences → POST v2 favorites/last-played to the Qariah backend. Same native-bridge work as Option A's migration.
- Users who skip sign-in get Option A behavior (local-only).

**Engineering cost:**
- Backend build-out is the big cost. Endpoints needed:
  - `GET /v2/me` (returns user object linked to QF subject claim)
  - `POST /v2/me/favorites/reciters` `{reciter_id}` + `DELETE /v2/me/favorites/reciters/{reciter_id}` + `GET /v2/me/favorites/reciters`
  - `POST /v2/me/last-played` `{reciter_id, surah_number, ayah_number, timestamp}` + `GET /v2/me/last-played`
  - `GET/PUT /v2/me/preferences` (theme, default reciter id, default rewayah)
  - `POST /v2/auth/qf/exchange` `{code, code_verifier, redirect_uri}` → `{token, user}` (server-side QF code exchange + JWT issuance, mirroring quran-core's approach)
- ~2-3 weeks for a minimum-viable backend (NodeJS + Postgres + the QF auth bridge), assuming we own the api-v3 deployment.
- Sprint 4's `services/userState/` plumbing (cache, queue, bus, schema versioning) is reusable — only the wire format changes.

**Pros:**
- Schema is ours; no impedance mismatch with Qariah's product concepts.
- QF identity is verified, real users.
- Sprint 4's investment isn't wasted — most of `services/userState/` is reused.
- Future-proof: any new Qariah concept (notes, playlists, follow-other-users) is a backend feature, not a constraint negotiation with QF.

**Cons:**
- Multi-week new-build with operational responsibility (uptime, scaling, security, GDPR).
- Cost of running a backend (~$20-100/mo for early scale, more later).
- Two services to monitor (api-v3 catalog reads + new user-state writes), unless we deploy them together.

### Option D — Custom new microservice

**What it does:** Same as C, but built from scratch as a fresh v2-only service rather than extending api-v3.

**Coverage / migration path / engineering cost:** Same as C. The only difference is the deployment surface (fresh repo + fresh CI vs. extending an existing service). For practical purposes it's a sub-variant of C.

**Why I'm not treating this as a separate option:** the answer to "extend api-v3 or build new" is operational, not architectural. If api-v3's existing codebase is healthy, extend it. If it's a 5-year-old NestJS app no one has touched in 18 months, build new. We don't have visibility into that today — would need a code audit of api-v3's repo.

---

## Recommendation

**Option C (hybrid: QF auth + Qariah-owned backend) is the right long-term answer, BUT only if we accept a 2-3 week backend build before Qariah v2 ships with cross-device sync. Sprint 5 should not block on that.**

**Concrete recommendation:**

1. **For Sprint 5 close + first TestFlight + initial v2 launch: ship Option A (local-only).** Explicitly remove the cross-device sync language from listing copy. The pitch becomes "the only Qur'an app curated entirely from women reciters" — that alone is the v2 differentiator. Cross-device sync is a v2.x feature.
2. **For Sprint 6: delete `services/userState/` cleanly.** Sprint 4's investment is sunk cost. Recovering it would mean shipping Option B half-heartedly (theme-only sync) which is worse than no sync at all.
3. **For v2.x (post-launch):** start Option C. The 2-3 week backend build is real but deferrable. By then we'll have analytics (PostHog) to prove cross-device sync is actually a need vs. an assumption — many users may install on one device and never re-install.
4. **Native-bridge v1 → v2 favorites migration: build it once, share between Option A and Option C.** It's the same code: read iOS NSUserDefaults / Android SharedPreferences → seed v2 local state. Whether v2 then syncs that local state to a backend or not is independent.
5. **QF auth: keep it.** Even with Option A, sign-in is useful for analytics user-id (cleaner cohorting than device-id) and as the identity primitive for Option C when we get there. The Sprint 5 S5.1 auth fixes (confidential client, scopes, tokenStore) all stand.

---

## What this means for Sprint 5 close

**Code changes implied by accepting this recommendation (if you do):**

- `app/onboarding/sign-in.tsx` copy: change "Sign in with your Quran Foundation account to keep your favorites, last-played, and bookmarks across devices" → "Sign in with your Quran Foundation account to personalize your experience" (or similar — drop the cross-device claim).
- `android/app/src/main/play/listings/en-US/full-description.txt` and `planning/app-store-listing.md`: drop the "Bookmark favorite reciters and surahs across devices when you sign in" line. Keep the listing focused on the female-reciter pitch.
- `services/userState/` (Sprint 4 work): mark as deprecated; deletion deferred to Sprint 6 to avoid scope creep here. Add a top-level deprecation comment in `services/userState/index.ts`.
- ADR-0003: update Status from "Proposed" to "Decided — Option A for v2.0; Option C for v2.x", with this doc as the supporting investigation.

**Open questions / things to validate before locking the recommendation:**

1. Is api-v3's repo healthy enough to extend, or should the v2.x backend be a fresh service? Needs a code-base audit (can't tell from outside).
2. Does the user (Omar) actually own api-v3 operationally, or is it owned by an unrelated party? Determines whether Option C extends api-v3 or builds new.
3. What's the v1 Qariah user count? If <1000 users, the v1→v2 native-bridge migration is overkill; just take the loss. If >1000, build the bridge.
4. Does Qariah's launch marketing already promise cross-device sync? If yes, that's a marketing-vs-engineering conversation. If no, dropping the language is friction-free.

---

## What this means for Sprint 4's `services/userState/` (concrete inventory)

11 modules built in Sprint 4. Disposition under each option:

| Module | Option A | Option B (QF) | Option C (Qariah backend) |
|---|---|---|---|
| `qfApiClient.ts` | delete | keep | keep (rebrand to `qariahApiClient.ts`) |
| `collections.ts` | delete | keep, but only for Quran-position bookmarks | repurpose for Qariah's collection concept if any |
| `bookmarks.ts` | delete | keep, but only for Quran-position bookmarks | repurpose |
| `readingSessions.ts` | delete | keep | repurpose |
| `preferences.ts` | delete | keep but rewrite per QF schema | repurpose (Qariah-owned `/me/preferences`) |
| `db.ts` | keep (still useful as offline cache backbone) | keep | keep |
| `syncQueue.ts` | delete | keep | keep |
| `syncBus.ts` | delete (player stores call zustand persist directly) | keep | keep |
| `UserStateContext.tsx` | delete | keep | keep |
| `migrationShim.ts` | delete (no v2-internal migration needed) | replace with QF-shaped shim | replace with Qariah-backend-shaped shim |
| `index.ts` (barrel) | delete | keep | keep |

**Reusable across A/B/C:** `db.ts` (the SQLite cache + schema-versioning pattern). Everything else is wire-format-specific.

---

## Summary table

| Option | Coverage | v1→v2 migration | Engineering cost | Cross-device sync | Long-term lock-in |
|---|---|---|---|---|---|
| **A. Local-only** | ✅ all 5 states | local-bridge (~2 days) | ~2-3 days | ❌ none | none |
| **B. QF user-data API** | ❌ only theme + chapter/verse | none (drop on sign-in) | ~3-5 days | ⚠️ partial | high (QF roadmap) |
| **C. Hybrid (QF auth + Qariah backend)** | ✅ all 5 states | local-bridge (~2 days) | ~2-3 weeks new build | ✅ full | low (own backend) |
| **D. Greenfield microservice** | (same as C) | (same as C) | (same as C) | ✅ full | low |

**Recommendation:** A for v2.0 launch, C for v2.x. Drop B as not viable.
