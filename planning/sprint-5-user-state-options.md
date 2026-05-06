# Qariah v2 user-state backend — options + recommendation

**Date:** 2026-05-05
**Author:** Sprint 5 mid-sprint deep-dive (commissioned after S5.1 found that QF user-data API can't serve as a Qariah KV store).
**Revision 2 (2026-05-05):** Original investigation looked at the wrong source tree and missed api-v2 entirely. User supplied the actual production architecture; this rewrite is based on those facts.
**Supersedes:** `planning/adr-qariah-0003-user-state-backend.md` § "Open questions". Many open questions are now answered.
**Decision needed before:** Sprint 6 kickoff.

---

## What "user state" actually means in Qariah v2

| State | Used for | Currently in v2 code |
|---|---|---|
| **Favorite reciters** | "Favorites" tab | `useFavoriteRecitersStore` (zustand persist + AsyncStorage `player-favorite-reciters-storage`) |
| **Favorite surahs** | (planned) | not yet implemented in v2 |
| **Recently played / last-played track** | "Continue listening" hero | `useRecentlyPlayedStore` (zustand persist + AsyncStorage `player-recently-played-storage`) |
| **Theme** | Light/dark/auto | `themeStore` (zustand) |
| **Default reciter / default rewayah** | First-launch + sign-in seeding | not implemented |
| **User profile** (name, bio, settings) | Settings → Account | not yet implemented in v2 |
| **Reflections / community posts** (Quran Reflect) | (planned for v2.x; not in v2.0 scope) | not in v2 |
| **Bookmarks** | (Bayaan-inherited; ayah-position) | inherited from upstream Bayaan, local-only there |

---

## What the **existing production implementation** actually does

### Production architecture (per user, 2026-05-05)

There are **TWO Qariah backends** plus the QF backend:

```
┌─────────────────────────────────────────────────────────────────────┐
│                       Qariah mobile app                             │
└─────────────────┬───────────────────┬───────────────┬───────────────┘
                  │                   │               │
                  ▼                   ▼               ▼
       ┌──────────────────┐  ┌─────────────────┐  ┌──────────┐
       │  api-v2          │  │  api-v3         │  │  Local   │
       │  api.qariah.app  │  │  api.v3.        │  │  storage │
       │                  │  │  qariah.app     │  │          │
       │  MongoDB-backed  │  │                 │  │          │
       │  user state      │  │  Read-only      │  │  Audio   │
       │                  │  │  catalog        │  │  cache,  │
       │  ┌─────────────┐ │  │                 │  │  player  │
       │  │ Favorites   │ │  │  - reciters     │  │  state   │
       │  │ User profile│ │  │  - surahs       │  │          │
       │  │ Qariah-     │ │  │  - recitations  │  └──────────┘
       │  │ specific    │ │  │  - play counts  │
       │  │ settings    │ │  │                 │
       │  └─────────────┘ │  └─────────────────┘
       │                  │
       │  ┌─────────────┐ │
       │  │ QfApi-      │ │  proxy
       │  │ Controller  │─┼─────────►  ┌──────────────────────────┐
       │  │ (proxies QF │ │            │  Quran Foundation         │
       │  │  with user's│ │            │  - OAuth IdP (Hydra)      │
       │  │  refresh    │ │            │  - Reflections / Quran    │
       │  │  token)     │ │            │    Reflect community      │
       │  └─────────────┘ │            │  - User-data API          │
       └──────────────────┘            └──────────────────────────┘
```

### Where each piece of state actually lives

**Qariah's own backend (api-v2 → MongoDB):**
- Favorites (surahs + reciters) — Qariah-shaped, uses Qariah's reciter IDs that match api-v3's catalog.
- User profile (name, bio, Qariah-specific settings).
- Refresh tokens (so the app can keep the QF session alive without re-prompting).

**Quran Foundation backend (proxied through api-v2's `QfApiController`):**
- Reflections, posts, comments (Quran Reflect community features).
- The proxy attaches the user's QF OAuth tokens server-side, so the QF backend sees a real QF identity.
- Cross-platform sync: a reflection written in Qariah is visible in Quran.com / other QF-integrated apps using the same QF account, and vice versa.
- Authentication identity: QF Hydra is source of truth.

**Local-only on device:**
- Audio download cache (`expo-file-system`).
- Player ephemeral state (queue, current position).
- Legacy favorites for users who haven't migrated to the api-v2-synced format yet (transition still in progress per user's note).

### What this means for v2

**The hybrid model is already built and shipping in v1.** The v2 rebuild's design question isn't "should we sync user state?" — that question was answered in v1 with "yes, hybrid: Qariah backend for Qariah-shaped state, QF backend for community state." The v2 question is narrower: **how does v2 plug into the existing backends?**

This invalidates the prior recommendation (Option A, local-only) entirely. Local-only would be a regression from working production behavior.

---

## The four options, re-evaluated

### Option A — Local-only

**Verdict: regression from prod. Reject.**

v1 already syncs favorites + profile to api-v2. Telling v2 users their favorites won't sync across devices is feature loss compared to what they have today. Ship-blocker.

### Option B — QF user-data API only

**Verdict: still wrong. Reject.**

S5.1 found QF's user-data API is schema-strict and Quran-content-typed. Qariah's reciters aren't in QF's catalog (no integer ID). 80% of Qariah-shaped state has no QF home. Independent of v1's behavior, this option doesn't work.

### Option C — Hybrid (QF auth + Qariah-owned backend)

**Verdict: this IS the production architecture. Adopt directly.**

Map v2 to existing prod infrastructure:

| State type | Backend | Endpoint surface (existing in v1) |
|---|---|---|
| Favorite reciters | api-v2 MongoDB | likely `/favorites` or `/favourites` (need to inspect actual api-v2 code/schema) |
| Favorite surahs | api-v2 MongoDB | same |
| User profile | api-v2 MongoDB | likely `/users/me` or `/profile` |
| Last-played track | api-v2 MongoDB (extend if not present) | likely a new `/reading-sessions` or extension to user profile |
| Theme | api-v2 MongoDB (extend if not present) | likely settings sub-object on user profile |
| Default reciter / rewayah | api-v2 MongoDB (extend if not present) | settings sub-object |
| Reflections (v2.x) | QF via api-v2's QfApiController | already proxied in v1 |
| Audio cache + player ephemeral state | Local | unchanged |

The work for v2 is:
1. **Audit api-v2's actual user-state schema.** Read the api-v2 codebase. Understand which endpoints exist, which fields each entity has, what's authenticated vs. anonymous, error semantics.
2. **Refactor `services/userState/` to point at api-v2 instead of QF.** Sprint 4's machinery (cache, queue, bus, schema versioning, side-effect injection in player stores) all stays. Only the resource wrappers (`preferences.ts`, `readingSessions.ts`, `bookmarks.ts`, `collections.ts`, `qfApiClient.ts`) change.
3. **Add any missing endpoints to api-v2** for state v1 didn't sync (likely: theme, default-reciter, default-rewayah, last-played-track). User says these are "Qariah-specific settings" stored in MongoDB already — needs verification.
4. **Auth bridging:** the v2 sign-in flow uses QF OAuth (Sprint 5 S5.1 fixes are correct), but the access token is for talking to QF directly. To talk to api-v2, the app needs an api-v2 session. v1 has a server-side QF code exchange that mints a Qariah-app-issued JWT — replicate this. Sprint 5's `services/auth/qfOAuth.ts` does PKCE directly client-side; need to swap to "client opens auth URL → callback hits api-v2's OAuth callback endpoint → api-v2 exchanges code with QF using its own client_secret → api-v2 issues Qariah JWT → app stores Qariah JWT for future api-v2 calls."

This is Sprint 6 scope. Estimate: 1.5–2 weeks (most of the time is verifying api-v2 endpoints + adapting `services/userState/` + the auth bridge change). The endpoints already exist for the core data; only "fill the gaps" endpoints are net-new.

### Option D — Greenfield microservice

**Verdict: reject. Don't build a third backend when api-v2 already has what we need.**

api-v2's MongoDB schema is the right model — it speaks Qariah-shaped data, already proxies QF, already shipping. Replacing it with a fresh service is throwaway work.

---

## Recommendation

**Option C, with concrete v2 implementation plan.**

**For Sprint 5 close (no architectural change):**

1. Reverse the S5.1 `services/userState/` deprecation that the prior version of this doc proposed. The plumbing is good; only its destination changes.
2. Update the S5.5 listing copy to NOT drop the "sync across devices" promise — it's real, not aspirational.
3. ADR-0003: status = "Decided — Option C (hybrid). Re-target `services/userState/` to api-v2 in Sprint 6."

**Sprint 6 plan (a sketch):**

| Story | Estimate |
|---|---|
| S6.1 — Read api-v2 source code; produce `~/.claude/projects/.../memory/reference_qariah_api_v2.md` documenting every endpoint v2 needs | 1 day |
| S6.2 — Server-side QF auth bridge: api-v2 OAuth callback endpoint, Qariah JWT issuance. v2 app's `services/auth/qfOAuth.ts` flips from direct PKCE to "redirect to api-v2 → callback returns Qariah JWT" | 1-2 days (most work might be on api-v2 side if the endpoint isn't already there) |
| S6.3 — Refactor `services/userState/qfApiClient.ts` → `qariahApiClient.ts` (api-v2 base URL, Qariah JWT auth header, response shape adaption) | 0.5 day |
| S6.4 — Re-implement preferences / favorites / readingSessions / collections / bookmarks wrappers against api-v2 schemas | 1-2 days |
| S6.5 — Update `migrationShim.ts`: from "api-v2 → QF" (Sprint 4's mistake) to "AsyncStorage → api-v2" (the actual user-state migration that needs to happen for users upgrading from v1 to v2) | 0.5 day |
| S6.6 — End-to-end QA on iOS + Android sims against prelive QF auth + api-v2 prelive | 1 day |
| S6.7 — Boot-gate + retro | 0.5 day |
| **Total** | **~5–7 work-days** |

Capacity is 1 sprint (~1 week), with risk margin if api-v2 needs new endpoints added (theme, default reciter, etc. — TBD by S6.1's audit).

---

## Migration paths re-evaluated

For each user-state state, what happens to v1 users when they install v2:

| State type | v1 storage | v2 with Option C | Migration |
|---|---|---|---|
| Favorites (modern) | api-v2 | api-v2 (same) | **None needed.** v2 sign-in → fetches existing api-v2 favorites. Cross-device, working. |
| Favorites (legacy SharedPreferences) | Local on device | api-v2 | Native bridge reads iOS NSUserDefaults / Android SharedPreferences on first v2 sign-in, POSTs to api-v2's favorites endpoint. ~1-2 days of work; same scope as before. |
| User profile | api-v2 | api-v2 (same) | None needed. |
| Reflections | QF (proxied) | QF (proxied) | None needed — Qariah JWT keeps the QF refresh-token chain alive on api-v2's side. |
| Theme | not persisted in v1 | api-v2 (new endpoint) | None — state didn't exist before. Default to "auto" on first launch. |
| Default reciter / rewayah | not in v1 | api-v2 (new endpoint) | Same — state didn't exist; pick a default. |
| Last-played track | not synced in v1 | api-v2 (new endpoint) | Same — start tracking on v2. |

**The "v1 has data v2 doesn't preserve" risk is small.** Modern v1 favorites are already in api-v2 (v2 reads them with the same user identity). Legacy SharedPreferences favorites need a bridge — same scope as in any option. Other state types didn't exist in v1.

---

## Why this changes the recommendation completely

The original recommendation (Option A: ship local-only for v2.0; build Option C in v2.x) was based on the false premise that **there was no existing production user-state backend to reuse**. With api-v2 in the picture:

- "2-3 week new build" → "1 week refactor of existing v2 code to point at existing prod backend"
- "Ship-blocker" risk for cross-device sync → small risk; mostly an audit + adapt task
- "Privacy story 'we don't sync data'" → no longer compelling because v1 already syncs and users expect it
- Sunk cost on Sprint 4's `services/userState/` → not sunk; >80% reused in Option C

**The shift from rec'd Option A → rec'd Option C means:** v2.0 ships with cross-device sync working; the listing copy promise is real; Sprint 6 absorbs the work. Sprint 5 close and TestFlight are unaffected (both can proceed with the prelive QF auth that Sprint 5 S5.1 wired up — the api-v2 piece comes online in Sprint 6).

---

## Open questions (smaller after this revision)

1. Where is the api-v2 source code? Need read access for S6.1 (endpoint audit). Same question as "where is the latest Qariah codebase" the user asked about earlier.
2. Does api-v2 today have endpoints for theme / default reciter / default rewayah / last-played, or do those need to be added? Determines S6 scope.
3. Does api-v2's QF code-exchange endpoint already exist (the server-side OAuth callback that mints Qariah JWTs), or does Sprint 6 need to add it? If it's a v1 feature, it exists.
4. v1 user count → drives whether the legacy-SharedPreferences → api-v2 bridge is worth building. If small, take the loss.
5. Does v1's marketing already promise cross-device sync? If yes, v2 must preserve. If no, drop the language and we have flexibility. (Likely yes given the architecture.)

---

## What this means for the immediate next steps

**Sprint 5 close (S5.7) doesn't change.** Boot-gate + retro proceed as planned. ADR-0003 status flips from "Proposed" to "Decided — Option C." Mid-sprint pivot doc gets updated to reflect this revised investigation.

**Sprint 6 scope reshapes.** The original Sprint 6 was "decide between A/B/C/D and start the chosen path." It becomes "execute Option C: re-target `services/userState/` to api-v2."

**Listing copy (`android/.../full-description.txt`, `planning/app-store-listing.md`)** doesn't need rewriting — the cross-device sync language stands.

**ADR-0003** needs a status update + reference to this doc as the supporting investigation for the decision.
