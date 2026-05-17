# ADR-Qariah-0005: Content API auth model — legacy QDC now; modern surface deferred to Worker

**Date:** 2026-05-16 (Proposed) · 2026-05-16 (Accepted, Sprint 17 S17.1)
**Status:** **Accepted.** Option 1 (legacy `api.quran.com/api/v4`) is the chosen content surface for any Qariah-side impl of Bayaan PR #262 provider seams when those land. Option 2 (runtime content Worker) deferred until the documented triggers fire. Option 3 (QF public-client carve-out) held for external coordination (TECH_DEBT #53) and may dovetail with the same QF ask.

> **Numbering note.** This was drafted in an earlier session as "ADR-0004" before the author realized Sprint 16's ops-console ADR already occupies that slot. Renumbered to 0005 on commit.

## Context

[Bayaan RFC-009 (PR #262)](https://github.com/thebayaan/Bayaan/pull/262) — *External content provider seams (translations + tafsir)* — introduces pluggable `TranslationProvider` + `TafsirProvider` slots on `Branding`. Qariah's intent on accepting the seams upstream is to provide a QF-backed implementation for both. **Before writing that implementation, we have to choose which QF surface to target.**

### The two QF content surfaces

QF operates two parallel content APIs:

| Surface | Host | Auth | Notes |
|---|---|---|---|
| **Legacy QDC** | `api.quran.com/api/v4` | **None.** Endpoints are publicly callable without headers. | The "Quran.com Developer API" v4. Powers quran.com web + iOS + Android apps + most third-party Quran apps. Bayaan has been using this for tafsir since before the Qariah fork; we inherited that wire. |
| **Modern** | `apis.quran.foundation` | **Required.** `x-auth-token` (obtained via `client_credentials` flow on `oauth2.quran.foundation/oauth2/token` with `scope=content`) + `x-client-id` headers on every request. Token TTL 3600s. | The OAuth2-fronted consolidation. Same content data underneath. Modern surface also fronts the user-data APIs we already use. |

`client_credentials` requires a `client_secret`. **An RN app distributed via App Store / Play Store cannot safely hold a `client_secret`** — it ships to user devices and is extractable from the IPA/APK. Standard OAuth2 constraint, not QF-specific.

### What Qariah currently does

- **Tafsir:** `services/tafseer/TafseerApiService.ts` calls `api.quran.com/api/v4` (legacy QDC, unauth). Inherited from Bayaan upstream.
- **Translations:** `services/translation/TranslationApiService.ts` calls `api.alquran.cloud/v1` (third-party aggregator). Inherited from Bayaan upstream. **The migration goal that triggered RFC-009.**
- **User data:** `services/userState/qfApiClient.ts` calls `apis.quran.foundation` with user PKCE token. ✅ Correct, not in scope here.

### Why this needs a decision

Three options for the modern surface; only one is viable in an RN-only deployment:

| Option | Verdict |
|---|---|
| Embed `client_secret` in the RN app | ❌ Not safe — extractable from binary; OWASP fail; QF could rotate the secret unilaterally |
| Reuse the user's PKCE token for content reads | ❌ Couples lifecycles (signed-out users can't read content); QF docs explicitly warn against this — *"they solve different jobs… Content can still work even when User APIs start failing"*; Sprint 11 made auth optional so a meaningful share of users are unauthenticated |
| Tiny proxy (Cloudflare Worker) holding the secret server-side | ✅ Architecturally correct; ⚠️ requires standing up server infra Qariah does not yet have for the app side (note: the Sprint 16 `qariah-ops-console` Worker is unrelated — that's the ops snapshot Worker, not a runtime content proxy) |

But — **the legacy QDC surface is a fourth, simpler option that the modern-surface debate had obscured.** It requires no auth, exposes the same content (tafsir + translations + verses + audio metadata + segments), and is what Bayaan already uses for tafsir.

## Options

### Option 1 — Use legacy QDC (`api.quran.com/api/v4`) for both translations and tafsir

- Qariah's `TranslationProvider` impl points at `api.quran.com/api/v4/resources/translations` + `/api/v4/quran/translations/{id}`.
- Qariah's `TafsirProvider` impl keeps the existing `api.quran.com/api/v4` wire.
- No new infra. No auth flow to engineer.
- alQuran.cloud dependency is dropped (the goal). Tafsir source is unchanged.
- **Pro:** Ships now. Same source-of-truth as the modern surface (just an older HTTP shape). Same auth posture Bayaan already accepts for tafsir.
- **Pro:** Zero new failure modes. No tokens to refresh, no secrets to protect, no rate-limit policy to test.
- **Con:** Inherits the risk of QF deprecating the legacy surface. (Risk applies equally to Bayaan upstream — entire ecosystem would migrate together.)
- **Con:** No per-app analytics on QF's side; QF doesn't know it's Qariah calling. Minor.
- **Con:** Undocumented rate limits on the unauthed surface. Same as today's tafsir traffic, which has not been a problem.

### Option 2 — Stand up a runtime content-proxy Worker now; target the modern surface

- New Worker (separate from the Sprint 16 ops-console snapshot Worker) holds `client_secret`, mints app tokens via `client_credentials`, exposes a thin proxy of `apis.quran.foundation/{content,search}/...` for the RN app to call without auth.
- Aligns with the long-deferred D2 user-state-sync Worker (see ADR-0003) — could be the same Worker eventually.
- **Pro:** Architecturally correct. Matches QF's documented intent. Sets up the server-side seam we'll eventually want for D2 sync.
- **Pro:** Per-app analytics on QF's side; we can manage our own rate limits.
- **Con:** ~1 sprint of new infra work (Worker code + secret management + deploy pipeline + observability) before any RFC-009 Qariah-side impl can start.
- **Con:** New failure mode (Worker is now in the content path; Worker outage = no translations).
- **Con:** Worker cold-start latency on free tier; ~50–200 ms added to every content read. Mitigable with cache but real.

### Option 3 — Defer everything; ask QF for a public-client carve-out first

- File a request with QF (via maintainer Osman or QF dev relations) asking if a Qariah `client_id` can be provisioned that's allowed to mint app tokens without a secret (a documented but rare carve-out for trusted public apps).
- **Pro:** If granted, unblocks modern-surface use directly from RN, no Worker needed.
- **Con:** May not be on offer; gates the whole migration on a relationship turnaround time.
- **Con:** Doesn't help with the immediate "where do I point the providers" question.

## Decision

**Recommendation:** Option 1 (legacy QDC) for the RFC-009 Qariah-side implementation. Option 2 (runtime content Worker) when one of these triggers fires:

1. QF deprecates the legacy `api.quran.com/api/v4` surface (would affect Bayaan too; coordinate)
2. D2 user-state-sync work starts — bundle the content proxy into the same Worker
3. Rate limiting becomes a real problem (currently theoretical)
4. Modern surface gains content features the legacy surface lacks that we need

**In parallel:** pursue Option 3 (low-cost ask to QF) as a cheap probe. If they grant a public-client carve-out, that reshapes the Worker decision.

## Consequences

- The Qariah-side RFC-009 implementation is straightforward: two thin providers around `api.quran.com/api/v4`, dropping the alQuran.cloud dependency.
- Tafsir wire is unchanged (already on legacy QDC). Only translations changes provider.
- alQuran.cloud is fully removed from Qariah after the RFC-009 impl ships.
- The architectural ideal (separate app token for content, per QF's stated pattern) is documented as future work, paired with the D2 Worker decision rather than tackled standalone.
- The `client_secret`-handling problem is correctly identified as the gating constraint for the modern surface — not a thing we solve by being clever in the RN app.

## Open questions

1. **Worker scope when triggered.** When the runtime content Worker lands, does it proxy *both* content and user-data APIs? Or is content read directly from QF with an app token minted by the Worker on demand and cached in SecureStore for 3600s? Defer until Worker work starts; flag here.
2. **Legacy surface deprecation watch.** Does QF have a public deprecation policy for `api.quran.com/api/v4`? Worth a one-time check with QF dev relations / Osman.
3. **Caching.** RFC-009 explicitly keeps the SQLite cache outside the provider interface. Cache TTL semantics for content (edition list, per-surah text) are unchanged from today and not in scope of this ADR.

## References

- [Bayaan RFC-009 PR #262](https://github.com/thebayaan/Bayaan/pull/262) — the seam this ADR is being decided ahead of
- [ADR-0002](./adr-qariah-0002-auth-and-user-state.md) — QF OAuth for user identity (still valid)
- [ADR-0003](./adr-qariah-0003-user-state-backend.md) — user-state backend deferred to local-only; D2 Worker pending. The Worker referenced in Option 2 above is the same Worker referenced there.
- [ADR-0004](./adr-qariah-0004-ops-console.md) — Sprint 16 ops-console architecture. The Sprint 16 snapshot Worker is unrelated to this ADR's runtime content Worker.
- QF Content APIs auth docs (verified 2026-05-16): https://api-docs.quran.foundation/docs/quickstart/
- QF JS SDK token-separation rationale: https://api-docs.quran.foundation/docs/sdk/javascript/
