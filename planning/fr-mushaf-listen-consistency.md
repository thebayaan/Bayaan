# FR — Mushaf ↔ Listen experience consistency (upstream Bayaan candidate)

**Status:** Captured 2026-06-30 (owner-directed). **Upstream FR candidate** for `thebayaan/Bayaan`. **Scheduled work: a future sprint** — this doc is the problem statement, not yet an RFC/design. Supersedes Qariah GH issue **#234** (the narrow "Arabic-only reading surface isn't obvious" symptom), which is dropped in favor of fixing the root.

## The problem

Bayaan (and therefore Qariah) ships **two distinct audio + reading experiences**:

1. **Listen** — the reciter-first experience. Its own audio player (`playerStore` / `PlayerSheet`), its own now-playing surface, its own queue.
2. **Mushaf** — the page/reading-first experience. A **separate** audio player (`mushafPlayerStore`) and a separate reading surface with its own settings (translation / transliteration toggles, layout mode, etc.).

The two stores are **deliberately not bridged** (confirmed in CLAUDE.md 2026-06-07, issue #56 — a name-only bridge created a name/audio mismatch). That separation is correct internally, but it leaks to the user:

> "These are two different experiences with different audio players but can look similar when the Mushaf is open in Listen." — owner, 2026-06-30

When a user opens the Mushaf **from within Listen** (e.g. tapping a recitation row, which routes to `/mushaf`), they land on a surface that *looks* like the other experience but is driven by a different player and a different settings model. Concrete confusions this produces:

- **#234** — on the reading surface a user doesn't realize they're looking at an Arabic-only view, or that the translation/transliteration toggles that would change it live in a different settings sheet than the one they expect. (S38.4a made the toggles discoverable *inside* the Mushaf settings sheet; the residual is the cross-experience mental-model gap, not the toggle's location.)
- **#56** — the now-playing/reciter name shown can mismatch the audio actually playing, because the two players hold independent state.
- General: controls, settings, and "where am I" cues differ between the two surfaces even though they render similar content.

A one-time hint banner (the dropped #234 fix) treats the symptom. The root is the **inconsistent mental model** between two look-alike surfaces with independent state.

## Why upstream (not Qariah-only)

The dual-player / dual-surface architecture is **inherited verbatim from Bayaan** — Qariah does not modify either player. Any durable fix belongs in the shared engine so both forks benefit and Qariah doesn't carry a hot-file divergence in two of the most-touched components (`PlayerSheet`, the Mushaf view). This is exactly the multi-tenant-first / upstream-first posture (hard-rule #1).

## Directions to evaluate (future-sprint RFC will pick one)

Not a decision — options to weigh when this is scoped:

1. **Unify playback state** behind a single source of truth with two *views*, so the now-playing entity can never disagree across surfaces (resolves #56 structurally). Hard part: the two stores diverged for real reasons; needs a careful seam, not a merge.
2. **Shared settings model** for the reading surface so translation/transliteration/layout behave identically whether reached from Listen or Mushaf (resolves the #234 class).
3. **Clear experience differentiation** — make it unambiguous which experience you're in (surface chrome, transitions, a persistent "reading" vs "listening" cue) so look-alike surfaces stop being mistaken for each other. Lowest-risk; doesn't require touching the players.
4. Some combination — likely (2) + (3) first (UX-level, no player surgery), with (1) as a larger follow-on if #56-class state drift persists.

## Acceptance (for the eventual RFC, not this doc)

- A user moving between Listen and Mushaf has a consistent, predictable model of: which audio is playing, what the reading surface shows, and where its settings live.
- No now-playing name/audio mismatch (#56) regardless of entry path.
- Resolved as a tenant-neutral seam in Bayaan; Qariah adopts via config, carrying no new hot-file divergence.

## Tracking

- Qariah GH **#234** → closed, pointing here.
- TECH_DEBT row added (upstream FR candidate, future sprint).
- Pairs with the long-standing #56 (cross-player name mismatch) — same root, fold into the same RFC.
