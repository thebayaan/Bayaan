---
name: upstream-first-refactor-check
description: Pre-flight check before adding any divergent change to Qariah v2 (the rebranded fork of thebayaan/Bayaan). Use this skill whenever you're about to hardcode a Qariah-specific value in upstream Bayaan source, or whenever the user asks "should I upstream this?", "is this a multi-tenant refactor?", or similar. Forces a "can this be a multi-tenant config in Bayaan?" check before code lands.
---

# Upstream-First Refactor Check

> **Standing rules to load first:** read `docs/operations/standing-rules/fork-upstream.md` before you start (CLAUDE.md, "Standing rules", says when each file applies).

Qariah v2 is a long-lived fork of `thebayaan/Bayaan`. Every divergence is tech debt — every upstream merge is a chance to introduce conflicts. This skill enforces the discipline: **before adding a divergent change, ask if it can be a multi-tenant config in Bayaan instead.**

Run this skill whenever you're about to:
- Hardcode a Qariah-specific brand string, URL, or asset path.
- Hardcode a Qariah-specific feature flag value.
- Add a Qariah-only behavior change to a file that exists in upstream Bayaan.
- Change the shape of a data structure shared with Bayaan.

## Steps

### Step 1 — Classify the change

Place the proposed change in one of three categories:

1. **Multi-tenant config candidate** — the change is "Qariah uses value X, Bayaan uses value Y" for the same conceptual thing (a brand string, a feature gate, a config knob, an asset path). → upstream the refactor.
2. **Qariah-only divergence** — the change implements a feature Bayaan doesn't have and shouldn't have to know about (auth flow, QF user-store sync, QF-specific catalog format). → keep Qariah-only; minimize touch on Bayaan source.
3. **Permanently-dropped feature** — Qariah hides an upstream feature via `config/featureFlags.ts`. → no upstream PR; just set the flag.

If you can't decide between (1) and (2), default to (1) — being multi-tenant is almost always cleaner long-term.

### Step 2 — If category 1, design the multi-tenant refactor

Sketch the upstream PR:

- Where does the hardcoded value live in Bayaan today? (file path + line number)
- What's the cleanest config layer to read from? Bayaan's existing `constants/`, a new `config/branding.js` + sibling `.d.ts` (Qariah's pattern — CJS so Expo CLI can `require()` it from `app.config.js`), or a build-time env var?
- Will the refactor break any existing Bayaan callers? If yes, can we provide a default that preserves Bayaan's current behavior?
- Is there an opportunity to fold multiple related divergences into one refactor?

Write a brief PR description for the Bayaan side that explains:
- The user-facing behavior is unchanged for Bayaan.
- The new config layer is multi-tenant by design, and Qariah is the first external consumer.
- Links: only shared `docs/rfcs/` files and shared code paths. Never link a fork planning doc, an ADR or the private qariah-v2 repo — the maintainer cannot open them.

**If the refactor adds a new or contested *shape* (a new config seam or a behavior contract), send it upstream as an RFC PR before the code PR. Use the `qariah-rfc-author` skill to write it.**

### Step 3 — If category 2, minimize the upstream-source diff

Even Qariah-only divergences have a soft preference for upstream awareness:

- Can the new file live entirely outside Bayaan's existing directories (e.g., `services/auth/` doesn't exist in Bayaan)? If yes, no upstream conflict possible.
- If the new behavior must hook into Bayaan code (e.g., wrapping a service), add the smallest possible seam — e.g., an optional callback or a config flag that defaults to `false` (preserving Bayaan's behavior) and `true` (enabling Qariah's behavior).
- Optional: PR the seam upstream as an opt-in. Low priority; only if it's clean.

### Step 4 — Update the divergence ledger

Whatever the category, add a row to `~/claude/qariah-v2/DIVERGENCE_LEDGER.md`:

| Area | Divergence | Reason | Upstream-able? | Status | Sprint |

For category 1: status starts at "Planned" or "Upstream PR drafted."
For category 2: status starts at "Local-only."
For category 3: usually a single ledger entry per feature flag.

### Step 5 — Decide and report

Report to the user:
- The category.
- For category 1: the upstream refactor sketch + a recommendation to PR upstream first, then merge into Qariah.
- For category 2: confirmation of Qariah-only and a brief note on what file(s) will be touched in the qariah-v2 source.
- For category 3: which feature flag is being toggled.

If the user proceeds with implementation, ensure:
- The branding-conformance CI lint will pass (no hardcoded "Bayaan" / "thebayaan.com" in non-allowlisted files).
- The divergence-ledger row is added in the same PR.

## When NOT to use this skill

- Pure Qariah-only file changes (e.g., updating `config/branding.js`, `services/userState/`). Just edit; the divergence is already accounted for.
- Changes to planning docs, ADRs, the divergence ledger itself.
- Routine work on an upstream branch (a branch off `upstream/develop` in a qariah-v2 worktree). That branch is Bayaan code, not the fork.
