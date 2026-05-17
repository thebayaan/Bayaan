# Sprint 17 — Pickup Brief

**Author:** Session 2026-05-16 (no sprint run)
**Status:** Context-retention only — Sprint 16 closed normally; this brief captures an off-sprint research/analysis session whose artifacts are inputs for Sprint 17 planning.
**Companion:** [handoff-sprint-16.md](handoff-sprint-16.md) is still the authoritative Sprint 17 carry-over list. This brief **adds** to that list; it does not supersede it.

---

## Numbering note — RFC renumber already applied

The off-sprint session opened upstream PR [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262) — *External content provider seams (translations + tafsir)* — at the RFC-009 slot in Bayaan's `docs/rfcs/`. Sprint 16's own planned upstream RFC (catalog-version-endpoint) had also targeted RFC-009.

**Resolution (applied in the same commit as this brief):**
- Local Qariah file `git mv`'d: `planning/rfc-009-catalog-version-endpoint.md` → `planning/rfc-010-catalog-version-endpoint.md`
- Title and references inside that file updated to RFC-010
- References in `CLAUDE.md`, `DIVERGENCE_LEDGER.md`, `planning/adr-qariah-0004-ops-console.md`, `planning/retro-sprint-16.md`, `planning/handoffs/handoff-sprint-16.md`, and `planning/staged/catalogVersionPoll.ts` updated to RFC-010
- Forward-looking action items now read "Open RFC-010 PR upstream" (was "Open RFC-009 PR upstream")

**No remaining action required for Sprint 17 on the renumber.** When the catalog-version-endpoint work is upstreamed, use RFC-010 in `~/claude/bayaan/docs/rfcs/010-catalog-version-endpoint.md`.

---

## Off-sprint work landed this session

### 1. Cross-tenant content audit (Bayaan/Qariah vs Quran Foundation)

Substantive findings worth retaining:

- **`api.quran.com/api/v4` IS QF.** It's the legacy Quran.com Developer API / QF Content API — same data as the modern `apis.quran.foundation`, just older unauthenticated HTTP surface. Bayaan/Qariah's tafsir wire (`services/tafseer/TafseerApiService.ts`) has always pointed at it. No third-party dependency there.
- **Translations are the only true third-party content dep.** `services/translation/TranslationApiService.ts` calls `api.alquran.cloud/v1` — a third-party aggregator with mixed-provenance editions and no SLA. **Only real QF-migration candidate.**
- **Mushaf glyphs / page layout / surah metadata / WBW / tajweed:** bundled, canonical, do not migrate to QF (would be a feature regression — DigitalKhatt provides per-character tajweed alignment QF doesn't expose).
- **Reciter catalog:** Qariah's product. QF's canonical roster is male-dominated; near-zero overlap with Qariah's 67-reciter female-first catalog. Do not migrate.
- **Audio timestamps:** the MP3Quran + QDC fallback paths in `services/timestamps/TimestampFetchService.ts` are **dead code for Qariah** — verified `0` reciters in `assets/data/catalog.json` have `mp3quran_read_id` or `qdc_reciter_id`; those fields don't even exist on Qariah's schema. The Sprint 8 bundled-timings path is the only one that ever executes. No action needed; do not "drop MP3Quran fallback" — it never fires.

**Memo for future sessions:** when someone asks "should we move X to QF?" the answer for everything except translations is *no, we're already on QF or QF doesn't offer X structurally.*

### 2. Upstream Bayaan PR #262 — translation + tafsir provider seams (RFC-009 at Bayaan)

- **Where:** [thebayaan/Bayaan#262](https://github.com/thebayaan/Bayaan/pull/262)
- **State:** OPEN, doc-only, awaiting Osman review
- **Branch:** `omar-zarka/Bayaan@docs/rfc-009-translation-provider`
- **File at upstream:** `~/claude/bayaan/docs/rfcs/009-content-provider-seams.md`
- **Shape:** Adds `Branding.translationProvider?` + `Branding.tafsirProvider?` slots (parallel interfaces, not generic). Default behavior unchanged. Same XF-NNN pattern as RFC-007.
- **Why bundled:** translation and tafsir services are structurally identical (both `fetchAvailableEditions` + `fetchFull{X}` pair, both same consumer lifecycle in stores). Two seams in one RFC = less reviewer burden, no risk of half-migrated state.
- **Critical correction surfaced during drafting:** tafsir's existing Bayaan default is `api.quran.com/api/v4` (QF), NOT alQuran.cloud. The RFC's motivation correctly distinguishes the two services' different existing defaults.
- **Sprint 17 action:** monitor PR for Osman's response. Likely either (a) merges as-is, (b) requests Option A generic interface over Option B parallel (RFC Alt 2 covers this), or (c) splits into two RFCs (less likely; RFC argues against this).

### 3. ADR-0005 — Content API auth model

- **File:** [planning/adr-qariah-0005-content-api-auth.md](../adr-qariah-0005-content-api-auth.md)
- **Status:** Proposed, awaiting ratification
- **Recommendation:** Use legacy `api.quran.com/api/v4` (QDC) for the Qariah-side provider impl. Defer modern `apis.quran.foundation` Content surface until a runtime content-proxy Worker is built (gated on D2 user-state-sync work, QDC deprecation, or rate-limit pressure — none of which fire now).
- **Why this matters:** the modern surface requires `client_credentials` which needs `client_secret` which an RN app cannot safely hold. The Sprint 16 ops-console snapshot Worker doesn't help — it's not a runtime proxy. Legacy QDC sidesteps the whole problem.
- **Sprint 17 action:** ratify (or counter-propose). The decision blocks the Qariah-side implementation of Bayaan PR #262's seams.

### 4. POC verdict — `@quranjs/api/public` SDK is RN-viable (for User APIs only)

Headline findings:

- **Bundles in Metro cleanly.** No Node-only deps; pure JS; `globalThis.fetch`; only `humps` as a runtime dep.
- **`/public` covers User APIs:** `auth.bookmarks.*`, `auth.collections.*`, `auth.preferences.*`, `auth.readingSessions.*`, `auth.notes.*`, `auth.goals.*` — all 1:1 with current `services/userState/qfApiClient.ts` calls.
- **`/public` does NOT cover Content APIs.** Those methods are runtime stubs that throw *"This API requires @quranjs/api/server or a backend."* Confirms ADR-0005's "no SDK shortcut to the modern Content surface for RN" framing.
- **PKCE flow is half-covered.** SDK provides authorize-URL builder + token exchange + refresh. Does NOT provide: browser launch, code-verifier generation, redirect capture, secure storage. `expo-auth-session` + `expo-crypto` + `expo-secure-store` all stay.
- **Delete-vs-keep math:**
  - `services/userState/qfApiClient.ts` (168 LOC) — **deletable** (1:1 SDK replacement)
  - `services/auth/qfOAuth.ts` (254 LOC) — **~30% shrinkable** (post-redirect exchange + refresh routes through SDK)
  - `services/auth/config.ts` — **keep** (env-keyed clientId, redirect URIs, scopes)
  - `services/auth/tokenStore.ts` — **becomes** a thin `TokenStorage` adapter over expo-secure-store
- **Gaps SDK doesn't cover:** auto-refresh-on-401 (current code does this manually), `UserSession`+`TokenStorage` types not re-exported from `/public` (minor papercut, upstream issue candidate), offline write queue (not in scope of SDK).
- **Maturity risk:** v3.2.0 published 1 week ago. No production RN track record. Pin version (`"@quranjs/api": "3.2.0"`, no caret) until v3.3.0 has been out for a month.
- **Estimated integration effort:** 1.5–2 days.

**Sprint 17 action — RECOMMENDED PICKUP:** schedule the SDK migration as a small slice during the upstream-PR-review wait window. Pure Qariah-side, no upstream coordination, zero merge-conflict risk (auth files are Qariah-only; Bayaan upstream has no auth). Net ~200 LOC reduction. Prelive sign-in + favorites round-trip as the acceptance gate.

---

## Suggested Sprint 17 candidate priorities

Combining this session's outputs with [handoff-sprint-16.md](handoff-sprint-16.md)'s carry-over list:

### Tier 1 — high-leverage, low-risk

1. **`@quranjs/api/public` SDK migration for User APIs** (~1.5–2d) — net code reduction, idle-window friendly, prelive-gateable. POC complete; ratification not needed (tech-debt-style cleanup).
2. **Ratify ADR-0005** (15 min decision) — unblocks Qariah-side impl of Bayaan PR #262's provider seams whenever upstream merges.

### Tier 2 — pending external review

3. **Ping Osman on the 6 OPEN upstream PRs.** Sprint 15/16 backlog of #245, #251, #255, #260, #261 + this session's #262. Grouped-comment ping at kickoff.
4. **Qariah-side implementation of Bayaan PR #262 provider seams** — fires when upstream PR #262 merges. ADR-0005 ratification is the gate. Estimated ~1 sprint.

### Tier 3 — Sprint 16 ops-console operational

5. Connect ops console to CF Pages + Cloudflare Access (10 min dashboard work, see Sprint 16 handoff section "Still pending").
6. **Open RFC-010 PR upstream against `thebayaan/Bayaan`** (combined doc+code) — branding.catalogVersionEndpoint. File ready at `planning/rfc-010-catalog-version-endpoint.md`.
7. Merge app-side polling from `planning/staged/catalogVersionPoll.ts` into `services/` (Qariah-only first; refactor to upstream seam once RFC-010 lands).
8. First real e2e test of ops console (15 min, see Sprint 16 handoff).

### Tier 4 — slow-burn debt (carry forward from Sprint 16)

9. TECH_DEBT #65 — 10 dead `qariah*Row` flag cleanup (~30 min).
10. TECH_DEBT #64 — Elizaveta surah 114 ffmpeg transcode (~½ hr).
11. TECH_DEBT #60 — SVG country silhouettes (~1–2 hr).
12. TECH_DEBT #53 — QF public OAuth client (external coordination, **dovetails with ADR-0005's Option 3 — file together as one QF ask**).

---

## Suggested kickoff prompt for the next Claude Code session

Use this verbatim when starting Sprint 17 (replaces the previous version that pre-dated this brief):

> Read these in order before doing anything:
>
> 1. `CLAUDE.md` (project operating doc — Sprint 16 entry at top, Sprint 15 below)
> 2. `HANDOFF.md` (latest-handoff pointer → Sprint 16)
> 3. **`planning/handoffs/sprint-17-pickup.md`** ← off-sprint research brief, **leading with the RFC numbering note** and the ADR-0005 decision request
> 4. `planning/handoffs/handoff-sprint-16.md` (most recent closed sprint — ops console)
> 5. `planning/handoffs/handoff-sprint-15.md` (Sprint 15 — RFCs + reciter polish + R2 audio)
> 6. `planning/retro-sprint-16.md` + `planning/retro-sprint-15.md`
> 7. **`planning/adr-qariah-0005-content-api-auth.md`** ← Proposed, decision needed before any Qariah-side translation/tafsir provider impl
> 8. `TECH_DEBT.md` (debt register — note rows tagged Sprint 16/17)
> 9. `DIVERGENCE_LEDGER.md` (note open "Planned" / "Upstream PR drafted" rows; RFC-010 row was renumbered from RFC-009)
>
> Pre-flight checks before scoping Sprint 17:
>
> a) `git fetch upstream && git fetch origin`
>    `git log qariah-main..upstream/develop --oneline | head -20`
>    → if upstream is ahead, surface and run the upstream-sync cron PR first.
>
> b) `gh pr list --state open --repo omar-zarka/qariah-v2`
>    → should be empty (Sprint 15 PR #20 merged 2026-05-17 after a rebase to clear a conflict caused by Sprint 16's docs-only PR landing ahead of it).
>
> c) `gh pr list --state open --author '@me' --repo thebayaan/Bayaan`
>    → 6 Qariah-authored upstream PRs awaiting Osman review (#245, #251, #255, #260, #261, **#262** — the new one from the 2026-05-16 off-sprint session, RFC-009 at Bayaan = translation + tafsir provider seams). Sprint 17 candidate: single grouped ping comment touching all 6.
>
> Sprint 17 candidate scope (combine handoff-sprint-16.md + sprint-17-pickup.md):
>
> **TIER 1 — high-leverage, low-risk (do first while upstream review is pending):**
> - Ratify or counter-propose ADR-0005 (content-API auth model). Decision blocks Qariah-side translation/tafsir impl. ~15 min.
> - `@quranjs/api/public` SDK migration for User APIs only (~1.5–2d). POC complete. Net ~200 LOC reduction. Prelive sign-in + favorites round-trip as gate.
>
> **TIER 2 — pending external review:**
> - Grouped Osman ping on 6 OPEN upstream PRs (#245, #251, #255, #260, #261, #262).
> - Qariah-side implementation of Bayaan PR #262 provider seams (fires when #262 merges; ~1 sprint).
> - RFC-008 code-PR fires once #261 maintainer approves shape (Sprint 15 carry-over).
>
> **TIER 3 — ops-console productionization (Sprint 16 deferrals):**
> - Wire `qariah-ops-console` to Cloudflare Pages at `ops.qariah.app`.
> - Configure CF Access policy (Google SSO at edge) + R2 CORS per the ops-console README.
> - Open RFC-010 PR upstream (`branding.catalogVersionEndpoint`, combined doc+code). **Renumbered from RFC-009 on 2026-05-16 — see numbering note in sprint-17-pickup.md.** File ready at `planning/rfc-010-catalog-version-endpoint.md`.
> - Merge `planning/staged/catalogVersionPoll.ts` into `services/` (Qariah-only first, refactor to upstream seam once RFC-010 lands).
> - First real e2e: add a test reciter via the console → cold-start app → verify it appears.
>
> **TIER 4 — fork-hygiene (Sprint 15 deferrals):**
> - Clean up 10 dead `qariah*Row` flags — TECH_DEBT #65 (one-sprint observation window per fork-discipline rule #2; due now that S15.1 homeRowConfig is in).
> - TECH_DEBT #64 — Elizaveta surah 114 ffmpeg transcode (~30 min).
> - TECH_DEBT #60 — SVG country silhouettes (currently 2-letter monograms; ~1–2 hr).
> - TECH_DEBT #53 — coordinate with QF for public OAuth client (BEFORE-PUBLIC-LAUNCH blocker; user tracking externally). **Dovetails with ADR-0005 Option 3 (ask QF for public-client carve-out for app-token Content reads) — file together as one QF ask.**
>
> **USER-TEST TRACK (optional):**
> - New TestFlight + sideload-APK refresh with Sprint 15 changes for user-test signal (last TestFlight: 3.1.2 952 from Sprint 14; Sprint 15 has signed APK at `/tmp/qariah-3.1.2-966-s15.apk` if still present).
>
> **REPO HOUSEKEEPING (carried from Sprint 15 cleanup):**
> - `~/claude/qariah-v2-feedback-s14r5` worktree on `qariah/s14r5-user-feedback` is left in place per user direction ("someone else cleans up"). Don't touch unless asked.
>
> Discuss scope with the user, then run `/qariah-sprint-kickoff` with the agreed Sprint 17 descriptor. Worktree will be set up at `~/claude/qariah-v2-sprint-17` from `qariah-main`.
