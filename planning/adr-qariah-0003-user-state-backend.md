# ADR-Qariah-0003: User state backend — QF user-data API does not fit; choose alternative

**Date:** 2026-05-04
**Status:** Decided 2026-05-05 — **Option A (local-only) for v2.0; Option C (hybrid, mirroring v1's prod architecture) deferred to a future sprint.** See `planning/sprint-5-user-state-options.md` for the decision rationale and the future-sprint plan sketch. This ADR's body below is preserved as the original proposal; the recommendation it made (Option 2 — re-target to api.v3.qariah.app) was based on incomplete research and is superseded by the options doc.
**Supersedes (in part):** [ADR-0002 § "User state: QF user-data API as sync backend"](./adr-qariah-0002-auth-and-user-state.md). Auth-via-QF (the OAuth half of ADR-0002) stands; user-state-sync (the user-data API half) is invalidated by this ADR.

## Context

Sprint 5 S5.1 (end-to-end QA on iOS sim against prelive) was the first time the Sprint 4 `services/userState/` plumbing was exercised against live QF endpoints with a real signed-in user. The QF user-data API responded with `403 Forbidden` to every Qariah-keyed request — `GET /preferences/qariah:favoriteReciterIds`, `GET /preferences/qariah:defaultReciter`, `GET /preferences/qariah:theme`, `GET /preferences/qariah:defaultRewayah`, `GET /reading-sessions`, and the `POST /reading-sessions` from the player-store hook.

Investigation against the actual QF API docs revealed: **the QF user-data API is NOT a generic key-value backend.** Every resource is Quran-content-typed and schema-strict, purpose-built for Quran.com's UI. Sprint 4's design — which assumed `qariah:foo` keys could ride on `POST /preferences` — was based on incomplete API research.

### The QF user-data API as documented (verified 2026-05-04 against `api-docs.quran.foundation`)

| Resource | Wire format | What it actually stores |
|---|---|---|
| `POST /preferences` (single + bulk variants; `mushafId` query param required) | Fixed schema: groups ∈ `{tafsirs, translations, audio, theme, quranReaderStyles, reading, language, userHasCustomised}`; each group has fixed allowed keys with strict value types. e.g. `audio.reciter: integer`, `theme.type: 'auto'\|'light'\|'sepia'\|'dark'`, `quranReaderStyles.tafsirFontScale: int 1–10`. | Quran.com's app preferences. Cannot store arbitrary keys; cannot store strings keyed by Qariah-specific names. Returns 403 (not 404) for unrecognized keys. |
| `POST /reading-session` | `{chapterNumber: int, verseNumber: int}`. Singleton per user; auto-merges within 20-min window. | Continue-reading position (chapter + verse only). No reciter context, no playback metadata. |
| `POST /collections` | `{name: string}`. | Named buckets for bookmarks. The only free-form field is `name`. |
| `POST /collections/{id}/bookmarks` | `{key: int, type: 'ayah'\|'juz'\|'page'\|'surah', verseNumber?: int, mushafId?: int, isReading?: bool}`. | Quran-position bookmarks scoped by collection. `key` is a Quran position (surah/juz/page number); `verseNumber` for ayah type. Cannot smuggle non-Quran-position data. |
| `POST /notes` | `{body: string (6–10000 chars), ranges: ["S:V-S:V", ...] (required), attachedEntities?, source?}`. | Free-text notes — but every note must be bound to a Quran verse range. Cannot use as a generic JSON store. |

### Mapping Qariah concepts onto these resources

| Qariah concept | Best QF fit | Verdict |
|---|---|---|
| Default reciter (slug `zaynab-talha`, etc.) | `audio.reciter: integer` | ❌ QF expects QF's integer reciter IDs (Quran.com's male reciter catalog 1–~12). Qariah's 4 female reciters are not in QF's catalog → no integer ID exists. |
| Theme | `theme.type ∈ {auto, light, sepia, dark}` | ✅ Direct fit if Qariah uses these four. |
| Default rewayah/qira'at (Hafs / Warsh / Qaloon / Susi) | `mushafId ∈ {1,2,3,4,5,6,7,11,19}` (mushaf rendering format, not qira'at) | ❌ Different concept. Mushaf format ≠ rewayah. |
| Favorite reciters (Qariah-curated set) | (none) | ❌ Bookmarks are Quran positions; collections only have a name. No way to pin a reciter as a favorite. |
| Last-played track | `reading_session: {chapter, verse}` | ⚠️ Partial — drops reciter and rewayah context entirely. |
| Reciter-specific listening progress (per-reciter "last surah") | (none) | ❌ No QF resource models reciter+surah. |

**Bottom line:** QF user-data API serves Quran.com — a reading + bookmarking app for the Quranic text. Qariah is a female-reciter audio-listening app. The two apps have fundamentally different state shapes, and QF's schemas don't accommodate the divergence.

### Auth still works — this is purely about the backend for state sync

Sprint 5 S5.1 did fully verify:
- ✅ OAuth2 PKCE + confidential-client (`client_secret_basic`) sign-in end-to-end on iOS prelive
- ✅ Token storage (`qariah.auth.v2.*` SecureStore keys)
- ✅ `x-auth-token` + `x-client-id` headers accepted (no 401)
- ✅ Scope handling (bare resource names, not dotted permissions)

QF auth remains the right choice for sign-in. This ADR scopes only the user-state-sync question.

## Options

### Option 1 — Drop user-state sync entirely; keep state local-only

- All Qariah user state (favorites, last-played, theme, etc.) stays in zustand-persist + AsyncStorage, which is what the Bayaan-inherited code already does.
- `services/userState/` (11 modules from Sprint 4) becomes dead code → either delete or refactor for option 2/3.
- QF retained only for auth/sign-in (gives us a stable user identity for analytics + future use).
- Pro: minimum scope. Sprint 5 ships clean. No new backend.
- Con: loses the "restore on reinstall" value prop. Users who reinstall lose their state.
- Con: dead-code maintenance until refactored.

### Option 2 — Use Qariah-owned `api.v3.qariah.app` as the user-state backend

- Existing infrastructure: `api.v3.qariah.app` is the prod Qariah backend (the same one quran-core's archived app talked to via `QARIAH_API_BASE_URL`). It has user data — that's what the api-v2 → QF migration shim was originally migrating *from*.
- Sprint 4's cache + sync-queue + side-effect bus + day-one schema versioning all stay. Only the HTTP wire format in `services/userState/qfApiClient.ts` and the resource wrappers (`preferences.ts`, `readingSessions.ts`, etc.) change to point at the Qariah API.
- QF retained for auth (the access token can also authenticate calls to api-v3 if we proxy verification, OR the Qariah backend keeps its own session — needs verification).
- Pro: the schema is ours; favorites + reciter + rewayah + theme all fit naturally.
- Pro: rolls back Sprint 4 → api-v2 migration shim from "incomplete" to "no longer needed" (the shim was migrating local zustand state to QF; instead we keep the existing api-v3-style persistence).
- Pro: Bayaan inheritance unaffected; the divergence is at the wrappers layer where it was already.
- Con: requires verifying api-v3's user-state schema + endpoints (might need updates for v2 concepts like default rewayah).
- Con: api-v3 is currently a Sprint-0-era reference; needs SLO/scaling review for prod.

### Option 3 — Hybrid: QF for what fits + Qariah backend for the rest

- QF: `theme` (writes to `theme.type`), `reading_session` (chapter + verse only — for "Continue reading" UX).
- api-v3: favorites, default reciter, default rewayah, reciter-specific state.
- Two backends, two sync queues, two failure modes.
- Pro: maximizes use of QF where it fits.
- Con: doubles the surface area. Two backends to monitor, two sets of failure modes, two rate-limit budgets, two auth paths to verify. The complexity tax is high for negligible value over option 2.

### Option 4 — Build a new minimal Qariah-v2 backend

- Greenfield service with a schema designed for v2.
- Pro: clean. No legacy concepts.
- Con: significant scope (multi-sprint). Out of v2.0 scope; this is a v2.x decision.

## Decision (proposed)

**Option 2 — `api.v3.qariah.app` as the user-state backend.** Rationale:

- Reuses Sprint 4's investment (cache, queue, bus, schema versioning).
- The Qariah API already exists in production with the correct domain semantics.
- Auth can still flow through QF; the api-v3 token endpoint can validate the QF access token OR Qariah maintains its own session.
- Smallest blast radius for Sprint 5 — change only the wire format of `services/userState/*Client*` modules.

Subject to maintainer alignment (Osman) on whether Bayaan also wants this seam (probably not — Bayaan has no user-state-sync ambition).

## Consequences

### What changes

- `services/userState/qfApiClient.ts` → `services/userState/qariahApiClient.ts` (or just rebase the existing client onto api-v3 endpoints).
- `services/userState/preferences.ts`, `readingSessions.ts`, `bookmarks.ts`, `collections.ts` → re-targeted to api-v3's actual schemas (whatever they are).
- The api-v2 → QF migration shim becomes the api-v2 → api-v3 migration shim (likely a no-op since both are Qariah-owned; verify).
- Sprint 4's offline write queue + cache + bus stay 100% unchanged.

### What doesn't change

- Auth (QF OAuth confidential-client path that landed in this commit series).
- Local SQLite cache + sync queue + schema versioning + offline write queue (all Qariah-only, all Sprint 4).
- Player-store auth-gated side-effects (the seam is correct; only the destination changes).

### Sprint 5 implication

- **S5.1 is partially complete:** auth + token + scope handling all proven end-to-end. Concept-mapping QA is **deferred** to Sprint 6 once this ADR is accepted and api-v3 endpoints are documented.
- The Sprint 4 retro item #1 ("end-to-end QA") fired exactly as intended — surfaced an architectural mismatch before TestFlight.
- Sprint 5 scope continues with S5.2 (R2 custom domain), S5.3 (PostHog/Sentry), S5.5 (listing metadata), S5.6 (TestFlight) — none depend on user-state sync.

### Sprint 6 implication

A new story replaces the original S5.1 + S5.4: "**Re-target `services/userState/` from QF user-data API to api-v3.qariah.app, end-to-end QA on prelive + prod.**" Capacity ~1 week. Includes:
- Audit api-v3's user-state schema; document in `~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qariah_api.md`.
- Refactor `services/userState/` resource wrappers.
- Update `migrationShim.ts` (now api-v2 → api-v3, may be no-op).
- Sign in test against prelive QF + read/write against api-v3.

### Documentation

This ADR supersedes ADR-0002's Section "User state: QF user-data API as sync backend" only. Auth-via-QF (Sections "Auth: QF OAuth2 PKCE" and the Token / Refresh / Scopes blocks) remains current.

`~/.claude/projects/-Users-omarzarka-claude-qariah-v2/memory/reference_qf_api.md` will be marked "auth + sign-in only — user-data API not used."

## Open questions

1. Does api-v3 already model favorites + default reciter + default rewayah, or do we need to add fields? (Quran-core's archived sprint-10 plan suggests it does — but that schema may be stale.)
2. Does api-v3 accept the QF access token directly (via a token-validation flow), or does it require its own session token (`QARIAH_API_ACCESS_TOKEN` from quran-core archive looked like a static API key, not a per-user session)?
3. SLO + observability: is api-v3 prod-ready for a launch app? If not, what's the gap?
4. Is the existing `QARIAH_API_TOKEN` from quran-core's `.env.local` still valid for prelive? If yes, scope its use carefully (it's an app-level static key, not a per-user session).

## References

- ADR-0002 (the design this ADR partially supersedes)
- Sprint 5 plan: `planning/sprint-5-plan.md`
- Sprint 4 retro (item #1, blockers carried to Sprint 5): `planning/retro-sprint-4.md`
- QF API docs: `https://api-docs.quran.foundation/docs/user_related_apis_versioned/1.0.0/`
- QF user APIs quickstart: `https://api-docs.quran.foundation/docs/tutorials/oidc/user-apis-quickstart/`
- Quran-core archive `apps/qariah/.env*` for historical context on api-v3 + QF dev creds
