# D2 Cloudflare Worker — formally retired

**Status:** RETIRED
**Sprint:** 15 (S15.4)
**Date:** 2026-05-15
**Decider:** Omar Zarka

## TL;DR

The D2 Cloudflare Worker — proposed Sprint 11 as the cross-device user-state sync layer for Qariah v2 — is **formally retired from the roadmap**. Export / Import + the v1 restore flow is the durable answer for user-data portability. Future re-proposal requires new evidence (user-reported sync complaints, cross-device convenience demand) that does not exist today.

## What D2 was

From Sprint 11's planning (`planning/sprint-11-plan.md` + `planning/qariah-user-state-schema.md`):

- A small Cloudflare Worker hosted on Cloudflare's edge that would have provided **server-side user-state sync** for Qariah v2 users.
- Scope: store `favorites`, `loved`, and `lastPlayed` from `QariahUserStateV1Schema` server-side; sync across the user's devices on sign-in; ETag-based optimistic concurrency control.
- Identity: JWT-keyed (Qariah-issued bearer tokens, intended to be validated via shared secret with api-v2 `JWT_SECRET`).
- "Option α": email-OTP-verified lookup endpoint for the 7 non-QF social-auth tail users from the v1 → v2 migration (uses `migrations/v1/by-legacy-id/` mirror keys written by `scripts/extract-v1-migration.ts`).
- Estimated cost: ~3-5 days of engineering. ~$5/mo Cloudflare cost.

D2 was first scoped as a Sprint 12 fast-follow, then deferred through Sprints 12, 13, 14. Sprint 15 formally retires it.

## Why retire

Evidence collected over 5 sprints of carrying D2 as "next sprint candidate":

1. **Zero user-reported sync complaints.** Sprint 11 shipped v1 restore + Export / Import to TestFlight 2026-05-13. Across the Sprint 12, 13, 14, and 15 round-5 user-feedback rounds (multiple WhatsApp/screenshot sessions with the test user), no request for "my favorites should sync across my phone and iPad" surfaced. Users either don't have multiple devices, don't care, or find Export / Import sufficient.

2. **Export / Import is durable.** Settings → Your Data → Export ships a complete `QariahUserStateV1` JSON via the system share sheet. Import via `expo-document-picker` + Zod validation. Round-trippable; no account required; no server dependency. Covers backup, transfer, and the concierge path for the 7 non-QF social-auth tail users.

3. **v1 restore covers migration.** The one-time v1 → v2 favorites restore flow (S11.3) handles the actual hard problem — porting 1,573 existing Qariah users' favorites. D2's main appeal was "ongoing" sync; v1 restore covers "one-time" migration. Ongoing sync without user demand is a feature waiting for a reason.

4. **Ops surface cost is real.** D2 would add:
   - A new Cloudflare account to manage.
   - JWT secret-rotation coordination with api-v2.
   - A new monitoring target (uptime, error rate, latency).
   - A new failure mode (server down → app shows stale state or sync errors).
   - Per-deployment review burden.

   None of these is huge in isolation. Together they're a sustained tax with no current return.

5. **The roadmap real estate cost.** D2 has occupied "Sprint N+1 candidate" status in every retro since Sprint 11. That status crowds out other items by being visible-but-not-yet-doable. Removing it frees the slot.

6. **Decision indecision is the worst option.** Sprint 14 strategic review explicitly flagged D2 as a decide-now item ("Either build it or formally retire the plan. Indecision is the worst option — it crowds out other roadmap items by occupying mental space"). Sprint 15 picks option (b) — retire — based on the evidence above.

## What changes today (S15.4)

1. **`planning/qariah-user-state-schema.md`** — top-of-doc note that D2 is retired; the `'v2-server'` source enum value is preserved for forward-compat but no current writer produces it. The "Future D2" cross-references are updated to past tense / RETIRED markers.

2. **`planning/qariah-v2-backend-plan.md`** — already only had a brief Worker mention (line 31) for unrelated DRM gating, not for user-state sync; no change needed there.

3. **`planning/handoffs/handoff-sprint-N.md`** template — future handoffs should NOT re-propose D2 as a "fast-follow candidate" without new user-reported sync evidence.

4. **DIVERGENCE_LEDGER.md / TECH_DEBT.md** — no rows directly track "D2 build the worker" today; nothing to retire there. The `migrations/v1/by-legacy-id/` mirror keys in R2 (Sprint 11 S11.1 wrote them in case D2 needed them) stay as no-op artifacts. Negligible storage cost; safe to leave.

5. **This document** — durable record of the decision so a future contributor doesn't re-propose D2 without first reading this.

## What does NOT change

- **The user-state schema (`QariahUserStateV1`) stays as-is.** No fields removed. Forward-compat preserved.
- **Export / Import stays.** It's the durable replacement for D2's ongoing-sync use case.
- **v1 restore stays.** It's the one-time migration path.
- **The R2 bucket + the 1,573 v1 migration JSONs stay.** They're the source of truth for v1 restore on new device sign-ins.
- **The `migrations/v1/by-legacy-id/` mirror keys stay.** They were written for D2's Option α and are now no-ops. Storage cost is negligible. Removing them would require a one-shot script + the risk of breaking a future re-build of D2 if we changed our minds. Leaving is the lower-risk option.

## When to re-propose

D2 can be re-proposed when **any one of** the following becomes true:

1. **User-reported sync demand emerges.** Two or more independent users (real production users, not the test user) report that they would use cross-device sync if it existed and that Export / Import is insufficient for their workflow.

2. **A different product feature needs server-side state.** Examples: shared playlists across users, social features ("see what your friends listened to"), per-device deep-linking that needs a server hop. These would be new features in their own right; D2 might be revived as part of their backend rather than a standalone sync layer.

3. **The Worker would solve a different problem.** E.g., the existing brief Worker mention in `planning/qariah-v2-backend-plan.md:31` for QF-OAuth-gated signed-URL issuance against scraping. That Worker would be a different shape and scope from D2; this retirement doesn't preclude it.

4. **An external integration forces it.** Quran Foundation api-v3 or similar adds an opt-in user-state sync hook that becomes the canonical mechanism.

In all four cases the re-proposal must:
- Cite the new evidence (which user, which feature, which integration).
- Re-scope from first principles, not resurrect the Sprint 11 design as-is.
- Include this retirement decision as context.

## How we'll know retirement was right

- **6 months from now (2026-11-15):** zero user-reported sync complaints. Export / Import usage is non-zero (signals the feature is being used, not the substitute that's missing).
- **12 months from now:** no D2-shaped roadmap re-proposals. The decision held.

If either checkpoint fails, the retirement decision is wrong and D2 is back on the table.
