# ADR-Qariah-0001: Fork-and-rebrand of Bayaan

**Date:** 2026-05-03
**Status:** Accepted

## Context

Qariah needs a polished React Native app that surfaces a curated catalog of female Quran reciters. Three viable paths existed:

1. **Continue the existing RN Qariah rewrite** at `~/claude/quran-core` (Sprint 0–10 done) and integrate `@bayaan/*` platform packages as they're extracted from Bayaan.
2. **Fresh clean rebuild** that consumes `@bayaan/*` packages from day one.
3. **Fork the Bayaan app verbatim**, rebrand, swap audio sources and identity layer, and inherit Bayaan's full feature surface for free.

Path 3 is strictly less work and stays aligned with Bayaan permanently — every feature Bayaan ships propagates to Qariah on the next upstream merge. Paths 1 and 2 require months of UI work to reach feature parity.

## Decision

Adopt path 3: fork `thebayaan/Bayaan` to `omar-zarka/qariah-v2` (private repo, AGPL-3.0-or-later), set `upstream` remote to `thebayaan/Bayaan`, develop on a `qariah-main` branch.

Treat Qariah v2 as a **rebranded distribution of Bayaan** with three categories of intentional divergence:

1. **Multi-tenant config** — branding strings, feature gates, catalog source. Refactor in upstream Bayaan to be config-driven; Qariah's config is just different. PR upstream so Bayaan stays multi-tenant. *Preferred mode for most divergences.*
2. **Qariah-only divergence** — auth flow (Bayaan has none), QF user-state sync layer, custom catalog data. Lives in Qariah-only files; minimal touch on Bayaan source.
3. **Permanently dropped** — the legacy Flutter Qariah background-video overlay (not in Bayaan; not coming back).

## Consequences

### Positive
- Every Bayaan feature ships to Qariah for free via weekly upstream merges.
- The platform extraction (`@bayaan/*` packages) is integration-tested by Bayaan first; Qariah inherits the integration the moment Bayaan adopts each package. Zero adapter work.
- Sprint cadence: Qariah v2 ships in ~6 weeks (5 sprints) instead of months.
- Discipline of "minimize divergence, upstream when possible" keeps tech debt low long-term.

### Negative
- **Long-lived fork maintenance burden.** Mitigated by: weekly upstream-sync cron, branding-conformance CI lint, DIVERGENCE_LEDGER.md, multi-tenant-first refactor discipline.
- **AGPL implications.** Qariah v2 is a derivative work of an AGPL-3.0-or-later project; Qariah source must remain open. Acceptable given solo developer + alignment with the OSS platform direction.
- **Coupled release cadence.** If upstream Bayaan ships a breaking change at an awkward time, Qariah may need to freeze the merge until ready.
- **Loss of Sprint 0–10 work in `~/claude/quran-core`.** That codebase is preserved as reference but no longer the development target. Some screens/components may be cherry-picked by hand if useful.

### Neutral
- Qariah and Bayaan diverge primarily on data (which reciters), identity (Qariah has accounts, Bayaan doesn't), and a small set of feature flags. The codebases stay 90%+ shared.

## Alternatives considered

- **Path 1 (continue quran-core, integrate packages):** rejected — every RFC adoption requires *unwinding* old code AND adopting new shape; double the work.
- **Path 2 (clean rebuild):** rejected — months of UI work to reach feature parity; high risk of architectural divergence from Bayaan over time.

## Operating principles

1. **Multi-tenant first.** Before adding any divergent change, ask: "can this be a multi-tenant config in Bayaan?" If yes, refactor in Bayaan and PR upstream; Qariah's config differs.
2. **Feature flags, not deletions.** Hide features Qariah doesn't want via flags; never delete code. Deletions are merge-conflict nightmares.
3. **Weekly upstream sync.** Automated cron creates a PR every Monday merging `upstream/develop`. Manual review + device test before merge.
4. **DIVERGENCE_LEDGER.md** is the single source of truth for fork debt. Updated every post-sprint retro and during every upstream-sync review.
5. **Branding-conformance CI gate.** Lint fails if hardcoded "Bayaan" or "thebayaan.com" reappears in non-config files.

## Related

- `~/.claude/plans/dapper-chasing-pinwheel.md` — full context and reasoning
- `qariah-v2-rebuild-plan.md` — sprint plan and feature surface decisions
- `qariah-v2-backend-plan.md` — backend / data / auth strategy
- `adr-qariah-0002-auth-and-user-state.md` — QF OAuth + user-store mapping
- `DIVERGENCE_LEDGER.md` — divergence tracking
