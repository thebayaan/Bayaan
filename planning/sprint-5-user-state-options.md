# Qariah v2 user-state backend — options + decision

**Status:** Decided 2026-05-05.
**Decision:** **Option A (local-only) for v2.0.** Hide auth UI; ship without QF sign-in. Full hybrid sync (Option C — QF auth + api-v2 user state + QF-proxied reflections, mirroring v1's prod architecture) deferred to a future sprint.
**Author:** Sprint 5 mid-sprint deep-dive.

This doc has been revised twice. The first revision missed api-v2 entirely. The second flipped the recommendation to Option C after the user clarified the actual prod architecture. This third revision records the user's final call: **defer the sync work — ship v2.0 local-only with no sign-in UI.**

---

## Decision summary

**For v2.0 (now):**
- Strip the QF sign-in step from the onboarding flow. Users go: welcome → done → home tabs.
- All user state stays in local zustand-persist + AsyncStorage. Same shape as inherited from upstream Bayaan.
- Listing copy drops "sync across devices" / "sign in with Quran Foundation" / "data linked to user" claims.
- Privacy story becomes the cleaner version: "we don't ask you to sign in. The only network calls are to fetch audio and report anonymous crashes."
- `services/userState/` and `services/auth/` stay committed (Sprint 4-5 work) but unreferenced from the user flow. They become deferred infrastructure for the future-sprint Option-C work.

**For a future sprint (Option C, when prioritized):**
- Reintroduce the QF sign-in screen (`app/onboarding/sign-in.tsx` already in place; one-line change in `app/onboarding/index.tsx` to route through it again).
- Refactor `services/userState/qfApiClient.ts` → `qariahApiClient.ts` to talk to api-v2 instead of QF user-data API. Keep cache + queue + bus + schema versioning.
- Add the server-side QF code-exchange + Qariah JWT minting to api-v2 if it doesn't already have it (v1 has this; verify when scoping).
- Wire the AsyncStorage → api-v2 migration shim for users who built up state in v2.0's local-only era.
- See "Future-sprint plan sketch" below.

---

## Why we landed on Option A for now (despite the prod architecture supporting Option C)

The ideal answer is Option C — preserve the v1 hybrid model so v2 users keep cross-device sync. But three constraints tip the call to Option A for v2.0:

1. **Sprint 5 is dragging.** Closing it requires bounded scope. Adding "audit api-v2; refactor `services/userState/`; build the auth bridge if missing" is at minimum a full Sprint 6, possibly two. Deferring lets v2.0 ship.
2. **Validation before commitment.** v2.0 is a re-platform (Flutter → React Native + Bayaan-fork). The audio-only experience itself is a substantial change to validate with users. Layering account migration + sync on top adds churn risk. Prove the recital-app-for-women pitch first; wire sync after.
3. **Reversibility is cheap.** Hiding the sign-in step is one line of routing code. The Sprint 4-5 plumbing stays in tree. The future sprint flips the switch + does the api-v2 wire-format adaption.

**What we explicitly accept by deferring:** v1 users on v2.0 first-launch see all their favorites (currently synced to api-v2 in v1) gone. They'd rebuild the favorites list locally on v2. When the future sprint ships, those users would need a "import your v1 favorites" sign-in moment. That's friction we're choosing to defer rather than pay now.

---

## Production architecture (for the future sprint's reference)

v1 today runs the hybrid model:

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
       │  │ QfApi-      │ │  proxy (server-side
       │  │ Controller  │─┼──── attaches QF tokens) ► ┌──────────────────────────┐
       │  │             │ │                            │  Quran Foundation        │
       │  │ Server-side │ │                            │  - OAuth IdP (Hydra)     │
       │  │ holds QF    │ │                            │  - Reflections / Quran   │
       │  │ refresh     │ │                            │    Reflect community     │
       │  │ token       │ │                            │  - User-data API         │
       │  └─────────────┘ │                            └──────────────────────────┘
       └──────────────────┘
```

**Where each piece of state lives in prod (v1 today):**

- **api-v2 (MongoDB):** Favorites (surahs + reciters), user profile, refresh tokens, Qariah-specific settings.
- **QF backend (proxied via api-v2):** Reflections, posts, comments, community.
- **Local on device:** Audio download cache, player ephemeral state (queue, current position), legacy SharedPreferences favorites for users who haven't migrated to the api-v2-synced format yet.

**Auth model:** QF Hydra is the source of truth for identity. v1's app sends the QF auth code to api-v2's OAuth callback endpoint, which exchanges it server-side using Qariah's confidential `client_secret_basic` credentials. api-v2 returns a Qariah-app-issued JWT and stores the QF refresh token server-side. Future api-v2 calls are authenticated by the Qariah JWT; future QF API calls (e.g. for reflections) are proxied through api-v2's `QfApiController` which attaches the QF access token.

---

## Future-sprint plan sketch (when Option C is prioritized)

Estimated 1–2 weeks once it's actually scheduled.

| Story | Estimate |
|---|---|
| Audit api-v2 source code; document its user-state endpoint surface in `~/.claude/projects/.../memory/reference_qariah_api_v2.md` | 1 day |
| Server-side QF auth bridge: confirm api-v2's existing OAuth callback endpoint works for v2 (it does for v1); test it; mint Qariah JWT | 1 day (mostly verification) |
| Refactor `services/userState/qfApiClient.ts` → `qariahApiClient.ts` (api-v2 base URL, Qariah JWT auth header, response shape adaption) | 0.5 day |
| Re-implement preferences / favorites / readingSessions / collections / bookmarks wrappers against api-v2 schemas | 1-2 days |
| Update `migrationShim.ts`: from "api-v2 → QF" (Sprint 4's mistake) to "AsyncStorage → api-v2" | 0.5 day |
| Re-enable sign-in step in `app/onboarding/index.tsx` (one-line: change `/onboarding/done` → `/onboarding/sign-in`) | 5 minutes |
| End-to-end QA on iOS + Android sims against prelive QF + api-v2 prelive | 1 day |
| Boot-gate + retro | 0.5 day |
| **Total** | **~5–7 work-days** |

Open questions to answer before scheduling:
1. Where is the api-v2 source code? (Already asked; awaiting answer.)
2. Does api-v2 today have endpoints for theme / default reciter / default rewayah / last-played? (Audit answers this in 1 day.)
3. v1 user count → drives whether the legacy SharedPreferences → api-v2 bridge is worth building separately.
4. Once v2.0 has shipped and PostHog is collecting analytics, do we have evidence cross-device sync is actually a need? If <5% of users install on multiple devices, the priority drops.

---

## What changed in code for v2.0 (this commit)

| File | Change |
|---|---|
| `app/onboarding/index.tsx` | Welcome screen "Get started" button routes to `/onboarding/done` instead of `/onboarding/sign-in`. Comment block updated to call out the deferred work + how to re-enable. |
| `app/onboarding/sign-in.tsx` | UNCHANGED — file stays in place; route is just unreachable from the main flow. Re-enabling = one line in `index.tsx`. |
| `app/onboarding/done.tsx` | UNCHANGED — already supports both sign-in-success and skip paths (it just writes the `@qariah:onboarded` flag and replaces the stack). |
| `services/auth/`, `services/userState/` | UNCHANGED — committed Sprint 4-5 plumbing stays for the future sprint. AuthProvider + UserStateProvider in `app/_layout.tsx` stay (idle when no UI calls signIn). |
| `android/app/src/main/play/listings/en-US/full-description.txt` | Drop "sign in with Quran Foundation account to sync across devices" + "sync your sign-in state" privacy line. Privacy line becomes "we don't ask you to sign in." |
| `android/app/src/main/play/release-notes/en-US/default.txt` | Drop the sign-in bullet from the release notes. |
| `planning/app-store-listing.md` | Same Description + Privacy edits. App Privacy answers reduced to "no data linked to user" + "anonymized crash reports + product analytics." Reviewer note simplified — no sign-in, no IAP, no ads. |
| `planning/sprint-5-user-state-options.md` | THIS doc, decision recorded. |

---

## Migration path for v1 users (with this Option-A v2.0)

1. **First v2.0 launch on a v1-installed device:** v2 has no access to v1's iOS NSUserDefaults / Android SharedPreferences (different stores). The legacy local-favorites bridge is also deferred. Net effect: user sees a fresh-looking app, no favorites carried over.
2. **api-v2-stored v1 state is not lost.** It's still in MongoDB on api-v2's servers under the user's QF identity. When the future sprint re-introduces sign-in, that data is recoverable as long as api-v2 retains it.
3. **One-time pain on the future sprint:** the user signs in (first time ever in v2), api-v2 returns their favorites list, app re-populates the local store. Some risk of user confusion ("why are my favorites suddenly different?"), but it's a recoverable moment.
4. **Pure v2.0-only users (post-launch sign-ups):** their favorites build up locally during v2.0 era. When sign-in re-appears, the migration shim ships their local state TO api-v2 the first time they sign in. No data loss.

This deferred-migration story is the one cost we're choosing to pay. If user feedback after v2.0 ship is "I lost all my favorites!", that prioritizes Option C above other v2.x backlog items.

---

## Why not just keep the sign-in screen reachable but optional?

Sprint 4 already shipped this — sign-in screen with a Skip link. We're going further: hide the screen entirely.

Reasoning: a visible sign-in screen that doesn't actually sync anything (because Sprint 5 found QF user-data API doesn't fit Qariah's schema) is worse than no sign-in screen. Users sign in expecting sync; sync silently fails. With the screen hidden, expectations match reality.

When Option C ships in a future sprint, the screen becomes meaningful again (sync against api-v2 actually works) and we re-enable it.
